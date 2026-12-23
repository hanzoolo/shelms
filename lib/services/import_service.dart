import 'dart:io';

import 'package:crypto/crypto.dart';

import '../data/repositories/handout_repo.dart';
import 'pdf_pages.dart';
import 'storage_service.dart';

/// Import pipeline from docs/SPEC.md §5, in two phases with the review
/// screen in between:
///
/// 1. [checkAll] — for each picked file: validate (header + open with
///    pdfrx), hash, look for duplicates. Nothing is written.
/// 2. [commit] — for each file the student kept: copy into storage, insert
///    the row (deleting the copy if the insert fails), then clear the
///    picker's temporary files and return a summary.
///
/// One file failing never stops the others.
class ImportService {
  ImportService({
    required this.handouts,
    required this.storage,
    required this.countPages,
    required this.clearPickerCache,
  });

  final HandoutRepo handouts;
  final StorageService storage;

  /// Opens a PDF and returns its page count (`countPdfPages` in the app).
  final Future<int> Function(String path) countPages;

  /// Deletes the picker's temporary copies (`FilePicker.clearTemporaryFiles`).
  final Future<void> Function() clearPickerCache;

  /// Phase 1. [onProgress] gets (files done, total) for a progress label.
  Future<List<ImportCandidate>> checkAll(
    List<PickedPdf> files, {
    void Function(int done, int total)? onProgress,
  }) async {
    final results = <ImportCandidate>[];
    // Hash → original filename of an earlier file in this same batch, to
    // catch the same PDF picked twice.
    final seenInBatch = <String, String>{};
    for (final file in files) {
      final candidate = await _check(file, seenInBatch);
      if (candidate.sha256 != null) {
        seenInBatch.putIfAbsent(candidate.sha256!, () => file.name);
      }
      results.add(candidate);
      onProgress?.call(results.length, files.length);
    }
    return results;
  }

  Future<ImportCandidate> _check(
    PickedPdf file,
    Map<String, String> seenInBatch,
  ) async {
    ImportCandidate rejected(ImportProblem problem) =>
        ImportCandidate(file: file, problem: problem);

    final path = file.path;
    if (path == null) return rejected(ImportProblem.unreadable);
    final source = File(path);

    // Step 2a: quick header check.
    final int size;
    try {
      size = await source.length();
      if (!await _hasPdfHeader(source)) return rejected(ImportProblem.notPdf);
    } catch (_) {
      return rejected(ImportProblem.unreadable);
    }

    // Step 2b: really open it; this proves it renders and gives page count.
    final int pages;
    try {
      pages = await countPages(path);
    } on PasswordProtectedPdf {
      return rejected(ImportProblem.passwordProtected);
    } catch (_) {
      return rejected(ImportProblem.notPdf);
    }
    if (pages < 1) return rejected(ImportProblem.notPdf);

    // Step 3: streamed SHA-256 — reads the file in chunks, never all at once.
    final String hash;
    try {
      hash = (await sha256.bind(source.openRead()).first).toString();
    } catch (_) {
      return rejected(ImportProblem.unreadable);
    }

    // Step 4: duplicate check (D6).
    return ImportCandidate(
      file: file,
      sizeBytes: size,
      pageCount: pages,
      sha256: hash,
      alreadyImportedAs: await handouts.findBySha256(hash),
      sameAsEarlierInBatch: seenInBatch[hash],
    );
  }

  static const _pdfMagic = [0x25, 0x50, 0x44, 0x46, 0x2D]; // "%PDF-"

  Future<bool> _hasPdfHeader(File file) async {
    final raf = await file.open();
    try {
      final head = await raf.read(_pdfMagic.length);
      if (head.length < _pdfMagic.length) return false;
      for (var i = 0; i < _pdfMagic.length; i++) {
        if (head[i] != _pdfMagic[i]) return false;
      }
      return true;
    } finally {
      await raf.close();
    }
  }

  /// Phase 2. Imports every choice with `import == true` into [moduleId].
  /// Choices for rejected candidates are ignored (counted as failed).
  Future<ImportSummary> commit(
    int moduleId,
    List<ImportChoice> choices, {
    void Function(int done, int total)? onProgress,
  }) async {
    final summary = ImportSummary();
    try {
      final toImport = <ImportChoice>[];
      for (final choice in choices) {
        final c = choice.candidate;
        if (c.problem != null) {
          summary.failed.add((c.file.name, c.problem!));
        } else if (!choice.import) {
          // The review screen only offers "skip" for duplicates.
          summary.skippedDuplicates++;
        } else {
          toImport.add(choice);
        }
      }

      for (final (i, choice) in toImport.indexed) {
        final problem = await _importOne(moduleId, choice);
        if (problem == null) {
          summary.imported++;
        } else {
          summary.failed.add((choice.candidate.file.name, problem));
        }
        onProgress?.call(i + 1, toImport.length);
      }
    } finally {
      // Step 7, also when something above threw.
      await discardPickedFiles();
    }
    return summary;
  }

  Future<ImportProblem?> _importOne(int moduleId, ImportChoice choice) async {
    final c = choice.candidate;

    // Step 5: copy (.tmp, then rename).
    final String stored;
    try {
      stored = await storage.copyIntoStore(c.file.path!);
    } on FileSystemException catch (e) {
      return _isStorageFull(e)
          ? ImportProblem.storageFull
          : ImportProblem.saveFailed;
    } catch (_) {
      return ImportProblem.saveFailed;
    }

    // Step 6: insert; if that fails, remove the copy so no file is orphaned.
    try {
      await handouts.insert(
        moduleId: moduleId,
        ownName: choice.ownName,
        originalFilename: c.file.name,
        storedFilename: stored,
        sha256: c.sha256!,
        sizeBytes: c.sizeBytes!,
        pageCount: c.pageCount,
      );
      return null;
    } catch (_) {
      await storage.deleteHandoutFiles([stored]);
      return ImportProblem.saveFailed;
    }
  }

  /// "Replace file" for a handout whose file is missing (SPEC §6): the
  /// picked PDF goes through the same checks and copy as an import, then
  /// becomes the handout's file. Name, module and position stay the same.
  ///
  /// Order matters for safety: the new copy is complete before the row is
  /// changed, and the old file is deleted only after the row was saved.
  /// If anything fails, the handout is left exactly as it was.
  Future<ReplaceResult> replaceFile(int handoutId, PickedPdf file) async {
    try {
      final c = await _check(file, const {});
      if (c.problem != null) return ReplaceResult(problem: c.problem);
      final previousHash = (await handouts.getById(handoutId))?.sha256;

      final String stored;
      try {
        stored = await storage.copyIntoStore(file.path!);
      } on FileSystemException catch (e) {
        return ReplaceResult(
          problem: _isStorageFull(e)
              ? ImportProblem.storageFull
              : ImportProblem.saveFailed,
        );
      } catch (_) {
        return const ReplaceResult(problem: ImportProblem.saveFailed);
      }

      final String oldStored;
      try {
        oldStored = await handouts.replaceFile(
          handoutId,
          originalFilename: file.name,
          storedFilename: stored,
          sha256: c.sha256!,
          sizeBytes: c.sizeBytes!,
          pageCount: c.pageCount!,
        );
      } catch (_) {
        await storage.deleteHandoutFiles([stored]);
        return const ReplaceResult(problem: ImportProblem.saveFailed);
      }
      // Usually already gone (that's why it was missing); if it is there
      // but unreadable, it's no longer referenced, so remove it.
      await storage.deleteHandoutFiles([oldStored]);
      return ReplaceResult(sameFileAsBefore: c.sha256 == previousHash);
    } finally {
      await discardPickedFiles();
    }
  }

  // ENOSPC ("No space left on device") is error 28 on Linux/Android.
  static bool _isStorageFull(FileSystemException e) =>
      e.osError?.errorCode == 28;

  /// Step 7: deletes the picker's cached copies of the picked files. Also
  /// called when the student cancels the review screen. Never touches the
  /// student's original download (rule 5) — only the picker's cache.
  Future<void> discardPickedFiles() async {
    try {
      await clearPickerCache();
    } catch (_) {
      // Only cache files; Android clears its cache on its own when needed.
    }
  }
}

/// A file the student picked: its original filename and the path of the
/// picker's temporary copy (null if the picker couldn't provide one).
class PickedPdf {
  const PickedPdf({required this.name, required this.path});
  final String name;
  final String? path;
}

enum ImportProblem {
  notPdf('isn’t a readable PDF', 'not a PDF'),
  passwordProtected(
    'is password-protected. SHELMS can’t open those yet',
    'password-protected',
  ),
  unreadable('couldn’t be read', 'couldn’t be read'),
  storageFull(
    'couldn’t be saved: your phone’s storage is full',
    'storage full',
  ),
  saveFailed('couldn’t be saved', 'couldn’t be saved');

  const ImportProblem(this.sentence, this.short);

  /// Completes "‹name› …", e.g. "x.pdf isn’t a readable PDF."
  final String sentence;

  /// For the summary: "1 failed (not a PDF)".
  final String short;
}

/// The result of checking one picked file (phase 1).
class ImportCandidate {
  ImportCandidate({
    required this.file,
    this.problem,
    this.sizeBytes,
    this.pageCount,
    this.sha256,
    this.alreadyImportedAs,
    this.sameAsEarlierInBatch,
  });

  final PickedPdf file;

  /// Why it can't be imported; null if it can.
  final ImportProblem? problem;

  final int? sizeBytes;
  final int? pageCount;
  final String? sha256;

  /// Set if this exact file (same SHA-256) is already in SHELMS.
  final ExistingHandout? alreadyImportedAs;

  /// Set to the earlier file's name if it was picked twice in this batch.
  final String? sameAsEarlierInBatch;

  bool get isDuplicate =>
      alreadyImportedAs != null || sameAsEarlierInBatch != null;
}

/// What the student decided on the review screen for one candidate.
class ImportChoice {
  const ImportChoice(
    this.candidate, {
    required this.ownName,
    required this.import,
  });
  final ImportCandidate candidate;

  /// The student's own part of the name, may be empty (D30).
  final String ownName;
  final bool import;
}

/// Outcome of [ImportService.replaceFile].
class ReplaceResult {
  const ReplaceResult({this.problem, this.sameFileAsBefore = false});

  /// Why the file couldn't be used; null if the replace worked.
  final ImportProblem? problem;

  /// True if the new PDF has the same content (SHA-256) as the one first
  /// imported, i.e. the student picked the same handout again.
  final bool sameFileAsBefore;
}

class ImportSummary {
  int imported = 0;
  int skippedDuplicates = 0;
  final List<(String filename, ImportProblem problem)> failed = [];

  /// "Imported 4, skipped 1 duplicate, 1 failed (not a PDF)." (SPEC §5)
  String get message {
    final parts = ['Imported $imported'];
    if (skippedDuplicates > 0) {
      parts.add(
        'skipped $skippedDuplicates duplicate${skippedDuplicates == 1 ? '' : 's'}',
      );
    }
    if (failed.isNotEmpty) {
      final reasons = {for (final f in failed) f.$2.short}.join(', ');
      parts.add('${failed.length} failed ($reasons)');
    }
    return '${parts.join(', ')}.';
  }
}
