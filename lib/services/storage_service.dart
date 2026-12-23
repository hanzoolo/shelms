import 'dart:io';

import 'package:uuid/uuid.dart';

/// Knows where handout files live: `<applicationSupportDirectory>/handouts/`.
/// This is app-private storage: other apps can't see it, and it is removed
/// when SHELMS is uninstalled.
class StorageService {
  /// [baseDir] is `getApplicationSupportDirectory` in the app and a temp
  /// directory in tests.
  StorageService(this._baseDir);
  final Future<Directory> Function() _baseDir;

  static const _tmpSuffix = '.tmp';

  Future<Directory> handoutsDir() async =>
      Directory('${(await _baseDir()).path}/handouts');

  Future<File> handoutFile(String storedFilename) async {
    _checkName(storedFilename);
    return File('${(await handoutsDir()).path}/$storedFilename');
  }

  /// The handout's file if it is there, or null if it's missing (shown as
  /// "File missing", never deleted automatically — rule 6).
  Future<File?> existingHandoutFile(String storedFilename) async {
    final file = await handoutFile(storedFilename);
    return await file.exists() ? file : null;
  }

  /// Copies a picked PDF into the handouts folder under a new `<uuid>.pdf`
  /// name and returns that name (SPEC §5 step 5). The bytes are copied
  /// unchanged (rule 3).
  ///
  /// The copy is written as `<uuid>.pdf.tmp` and only renamed to `.pdf` once
  /// complete. A crash mid-copy therefore leaves a `.tmp` file (removed by
  /// [cleanupTmpFiles] at the next launch), never a half-written `.pdf`.
  /// On failure the `.tmp` is removed and the error is rethrown.
  Future<String> copyIntoStore(String sourcePath) async {
    final dir = await handoutsDir();
    await dir.create(recursive: true);
    final storedFilename = '${const Uuid().v4()}.pdf';
    final tmp = File('${dir.path}/$storedFilename$_tmpSuffix');
    try {
      // File.copy is done by the OS in chunks; the PDF is never loaded
      // into memory as a whole.
      await File(sourcePath).copy(tmp.path);
      // Renaming within one folder is atomic: the .pdf is complete or absent.
      await tmp.rename('${dir.path}/$storedFilename');
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {
        // Left for the next launch's cleanup.
      }
      rethrow;
    }
    return storedFilename;
  }

  /// Startup cleanup (SPEC §5): deletes leftover `*.tmp` files only, in the
  /// handouts and subject-photo folders. Real files are never deleted here,
  /// even with no DB row (D14). Returns how many were deleted.
  Future<int> cleanupTmpFiles() async {
    var deleted = 0;
    for (final dir in [await handoutsDir(), await subjectImagesDir()]) {
      if (!await dir.exists()) continue;
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith(_tmpSuffix)) {
          try {
            await entity.delete();
            deleted++;
          } catch (_) {
            // Try again next launch.
          }
        }
      }
    }
    return deleted;
  }

  // --- Subject photos (D27) ------------------------------------------------
  // `<applicationSupportDirectory>/subject_images/<uuid>.png`: a small copy
  // of a photo the student chose as a subject's display image.

  Future<Directory> subjectImagesDir() async =>
      Directory('${(await _baseDir()).path}/subject_images');

  Future<File> subjectImageFile(String filename) async {
    _checkName(filename);
    return File('${(await subjectImagesDir()).path}/$filename');
  }

  /// Saves an already-shrunk PNG and returns its new filename. Written as
  /// `.tmp` and renamed when complete, like handouts.
  Future<String> writeSubjectImage(List<int> pngBytes) async {
    final dir = await subjectImagesDir();
    await dir.create(recursive: true);
    final name = '${const Uuid().v4()}.png';
    final tmp = File('${dir.path}/$name$_tmpSuffix');
    try {
      await tmp.writeAsBytes(pngBytes, flush: true);
      await tmp.rename('${dir.path}/$name');
    } catch (_) {
      try {
        if (await tmp.exists()) await tmp.delete();
      } catch (_) {
        // Left for the next launch's cleanup.
      }
      rethrow;
    }
    return name;
  }

  /// Deletes subject photos no longer used. Call only after the DB change
  /// committed. Failures are skipped; returns how many failed.
  Future<int> deleteSubjectImages(Iterable<String?> filenames) async {
    var failed = 0;
    for (final name in filenames.whereType<String>()) {
      try {
        final file = await subjectImageFile(name);
        if (await file.exists()) await file.delete();
      } catch (_) {
        failed++;
      }
    }
    return failed;
  }

  static void _checkName(String filename) {
    // Stored names are our own `<uuid>.<ext>`; refuse anything that could
    // point outside our folder.
    if (filename.contains('/') || filename.contains('..')) {
      throw ArgumentError.value(filename, 'filename');
    }
  }

  /// Deletes app copies of handouts. Call only *after* the DB delete
  /// committed (SPEC §6).
  ///
  /// A file that can't be deleted is left in place and skipped, so one bad
  /// file never breaks the rest (SPEC §6). Returns how many failed. A file
  /// that is already gone counts as deleted.
  Future<int> deleteHandoutFiles(Iterable<String> storedFilenames) async {
    var failed = 0;
    for (final name in storedFilenames) {
      try {
        final file = await handoutFile(name);
        if (await file.exists()) await file.delete();
      } catch (_) {
        failed++;
      }
    }
    return failed;
  }
}
