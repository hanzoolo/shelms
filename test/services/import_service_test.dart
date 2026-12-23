import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/data/database.dart';
import 'package:shelms/data/repositories/handout_repo.dart';
import 'package:shelms/data/repositories/module_repo.dart';
import 'package:shelms/data/repositories/subject_repo.dart';
import 'package:shelms/services/import_service.dart';
import 'package:shelms/services/pdf_pages.dart';
import 'package:shelms/services/storage_service.dart';

import '../data/test_db.dart';

/// Stands in for pdfrx so tests don't need the native PDFium library.
/// Decides from the file's text: "BROKEN" can't be opened, "LOCKED" needs a
/// password, anything else has 3 pages.
Future<int> fakeCountPages(String path) async {
  final text = await File(path).readAsString();
  if (text.contains('BROKEN')) throw Exception('PDFium could not open it');
  if (text.contains('LOCKED')) throw PasswordProtectedPdf();
  return 3;
}

/// Storage whose copy always fails as if the disk were full.
class FullStorage extends StorageService {
  FullStorage(super.baseDir);

  @override
  Future<String> copyIntoStore(String sourcePath) async =>
      throw FileSystemException(
        'Copy failed',
        sourcePath,
        const OSError('No space left on device', 28),
      );
}

void main() {
  late Directory tmp; // holds both "picker cache" and app storage
  late Directory pickerCache;
  late AppDatabase db;
  late HandoutRepo handouts;
  late StorageService storage;
  late ImportService service;
  late int moduleId;
  late int cacheClears;

  ImportService makeService(StorageService storage) => ImportService(
    handouts: handouts,
    storage: storage,
    countPages: fakeCountPages,
    clearPickerCache: () async => cacheClears++,
  );

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('shelms_import_test');
    pickerCache = await Directory('${tmp.path}/picker').create();
    db = openTestDb();
    handouts = HandoutRepo(db);
    final subject = await SubjectRepo(db).create('Math');
    moduleId = await ModuleRepo(db).create(subject, 'Module 1');
    storage = StorageService(() async => Directory('${tmp.path}/support'));
    cacheClears = 0;
    service = makeService(storage);
  });

  tearDown(() async {
    await db.close();
    await tmp.delete(recursive: true);
  });

  /// Writes a file into the fake picker cache and returns it as picked.
  Future<PickedPdf> pick(String name, String content) async {
    final file = await File('${pickerCache.path}/$name').writeAsString(content);
    return PickedPdf(name: name, path: file.path);
  }

  Future<List<File>> storedFiles() async {
    final dir = Directory('${tmp.path}/support/handouts');
    if (!await dir.exists()) return [];
    return dir.list().where((e) => e is File).cast<File>().toList();
  }

  ImportChoice choose(ImportCandidate c, {String? name, bool import = true}) =>
      ImportChoice(c, ownName: name ?? '', import: import);

  group('check (phase 1)', () {
    test('a valid PDF gets size, page count, and its SHA-256', () async {
      const content = '%PDF-1.7 lecture notes';
      final [c] = await service.checkAll([
        await pick('02 Handout 01.pdf', content),
      ]);
      expect(c.problem, isNull);
      expect(c.sizeBytes, content.length);
      expect(c.pageCount, 3);
      expect(c.sha256, sha256.convert(content.codeUnits).toString());
      expect(c.isDuplicate, isFalse);
    });

    test('wrong header is rejected without opening it', () async {
      // "BROKEN" would make the fake page counter throw; it must not be reached.
      final [c] = await service.checkAll([
        await pick('notes.pdf', 'hello BROKEN'),
      ]);
      expect(c.problem, ImportProblem.notPdf);
    });

    test(
      'right header but PDFium can’t open it → not a readable PDF',
      () async {
        final [c] = await service.checkAll([
          await pick('bad.pdf', '%PDF-1.4 BROKEN'),
        ]);
        expect(c.problem, ImportProblem.notPdf);
      },
    );

    test('password-protected PDFs get their own message', () async {
      final [c] = await service.checkAll([
        await pick('exam.pdf', '%PDF-1.4 LOCKED'),
      ]);
      expect(c.problem, ImportProblem.passwordProtected);
    });

    test(
      'a file shorter than the header, a missing file, and no path',
      () async {
        final results = await service.checkAll([
          await pick('tiny.pdf', '%P'),
          PickedPdf(name: 'gone.pdf', path: '${pickerCache.path}/gone.pdf'),
          const PickedPdf(name: 'nopath.pdf', path: null),
        ]);
        expect(results.map((c) => c.problem), [
          ImportProblem.notPdf,
          ImportProblem.unreadable,
          ImportProblem.unreadable,
        ]);
      },
    );

    test('already imported → says where it is', () async {
      final first = await service.checkAll([
        await pick('a.pdf', '%PDF-1 same'),
      ]);
      await service.commit(moduleId, [choose(first.single, name: 'Limits')]);

      final [again] = await service.checkAll([
        await pick('copy.pdf', '%PDF-1 same'),
      ]);
      expect(again.alreadyImportedAs, (
        displayName: 'Math – Limits', // full name (D30)
        subjectName: 'Math',
        moduleName: 'Module 1',
      ));
      expect(again.isDuplicate, isTrue);
    });

    test(
      'same file picked twice in one batch → the second is flagged',
      () async {
        final [a, b, c] = await service.checkAll([
          await pick('a.pdf', '%PDF-1 same'),
          await pick('b.pdf', '%PDF-1 same'),
          await pick('c.pdf', '%PDF-1 different'),
        ]);
        expect(a.isDuplicate, isFalse);
        expect(b.sameAsEarlierInBatch, 'a.pdf');
        expect(c.isDuplicate, isFalse);
      },
    );

    test('reports progress per file and writes nothing', () async {
      final progress = <(int, int)>[];
      await service.checkAll([
        await pick('a.pdf', '%PDF-1 a'),
        await pick('b.pdf', 'nope'),
      ], onProgress: (done, total) => progress.add((done, total)));
      expect(progress, [(1, 2), (2, 2)]);
      expect(await storedFiles(), isEmpty);
      expect(await db.select(db.handouts).get(), isEmpty);
    });
  });

  group('commit (phase 2)', () {
    test(
      'copies the bytes unchanged under a uuid name and inserts the row',
      () async {
        const content = '%PDF-1.7 é exact bytes';
        final picked = await pick('02 Handout 01.pdf', content);
        final [c] = await service.checkAll([picked]);

        final summary = await service.commit(moduleId, [
          choose(c, name: 'Limits intro'),
        ]);

        expect(summary.imported, 1);
        expect(summary.message, 'Imported 1.');
        final row = (await db.select(db.handouts).get()).single;
        expect(row.ownName, 'Limits intro');
        expect(row.originalFilename, '02 Handout 01.pdf');
        expect(row.storedFilename, matches(RegExp(r'^[0-9a-f-]{36}\.pdf$')));
        expect(row.sha256, c.sha256);
        expect(row.sizeBytes, c.sizeBytes);
        expect(row.pageCount, 3);

        final [stored] = await storedFiles();
        expect(stored.path, endsWith('/handouts/${row.storedFilename}'));
        // Rule 3: never modify a PDF's bytes.
        expect(
          await stored.readAsBytes(),
          await File(picked.path!).readAsBytes(),
        );
        // The picked file itself is only read, never moved or changed.
        expect(await File(picked.path!).readAsString(), content);
        expect(cacheClears, 1);
      },
    );

    test('summary matches the SPEC example', () async {
      await service.commit(moduleId, [
        choose(
          (await service.checkAll([await pick('x.pdf', '%PDF-1 dup')])).single,
        ),
      ]);
      final picked = [
        for (var i = 1; i <= 4; i++) await pick('new$i.pdf', '%PDF-1 new $i'),
        await pick('dup.pdf', '%PDF-1 dup'),
        await pick('notes.docx', 'PK zip'),
      ];
      final candidates = await service.checkAll(picked);

      final summary = await service.commit(moduleId, [
        for (final c in candidates) choose(c, import: !c.isDuplicate),
      ]);

      expect(
        summary.message,
        'Imported 4, skipped 1 duplicate, 1 failed (not a PDF).',
      );
      expect(summary.failed.single.$1, 'notes.docx');
      expect(await db.select(db.handouts).get(), hasLength(5));
    });

    test('“Import anyway” imports a duplicate as a second handout', () async {
      final [a, b] = await service.checkAll([
        await pick('a.pdf', '%PDF-1 same'),
        await pick('b.pdf', '%PDF-1 same'),
      ]);
      final summary = await service.commit(moduleId, [choose(a), choose(b)]);
      expect(summary.imported, 2);
      expect(await storedFiles(), hasLength(2));
    });

    test(
      'insert fails → the copy is deleted and nothing is left behind',
      () async {
        final [c] = await service.checkAll([await pick('a.pdf', '%PDF-1 a')]);
        // Module deleted while the review screen was open → FK error on insert.
        await ModuleRepo(db).delete(moduleId);

        final summary = await service.commit(moduleId, [choose(c)]);

        expect(summary.imported, 0);
        expect(summary.failed.single, ('a.pdf', ImportProblem.saveFailed));
        expect(await storedFiles(), isEmpty); // no .pdf and no .tmp
        expect(await db.select(db.handouts).get(), isEmpty);
      },
    );

    test(
      'copy fails → no row, no file, and the other files still import',
      () async {
        final [gone, ok] = await service.checkAll([
          await pick('gone.pdf', '%PDF-1 gone'),
          await pick('ok.pdf', '%PDF-1 ok'),
        ]);
        // The picker's temp copy disappears between check and import.
        await File(gone.file.path!).delete();

        final summary = await service.commit(moduleId, [
          choose(gone),
          choose(ok),
        ]);

        expect(summary.message, 'Imported 1, 1 failed (couldn’t be saved).');
        final rows = await db.select(db.handouts).get();
        expect(rows.single.originalFilename, 'ok.pdf');
        final files = await storedFiles();
        expect(files.single.path, endsWith(rows.single.storedFilename));
      },
    );

    test('storage full gets a clear message', () async {
      final full = makeService(FullStorage(() async => tmp));
      final [c] = await full.checkAll([await pick('a.pdf', '%PDF-1 a')]);
      final summary = await full.commit(moduleId, [choose(c)]);
      expect(summary.failed.single.$2, ImportProblem.storageFull);
      expect(summary.message, 'Imported 0, 1 failed (storage full).');
      expect(await db.select(db.handouts).get(), isEmpty);
    });

    test('rejected candidates are counted as failed, never imported', () async {
      final [bad] = await service.checkAll([await pick('bad.pdf', 'nope')]);
      final summary = await service.commit(moduleId, [choose(bad)]);
      expect(summary.message, 'Imported 0, 1 failed (not a PDF).');
      expect(await storedFiles(), isEmpty);
    });

    test('picker cache is cleared even if clearing throws', () async {
      final throwing = ImportService(
        handouts: handouts,
        storage: storage,
        countPages: fakeCountPages,
        clearPickerCache: () async => throw Exception('no cache'),
      );
      final [c] = await throwing.checkAll([await pick('a.pdf', '%PDF-1 a')]);
      final summary = await throwing.commit(moduleId, [choose(c)]);
      expect(summary.imported, 1);
    });
  });

  group('replaceFile (missing file, SPEC §6)', () {
    late int handoutId;
    late String oldStored;
    const original = '%PDF-1.7 limits handout';

    /// An imported handout whose stored file then disappeared.
    setUp(() async {
      final [c] = await service.checkAll([await pick('Limits.pdf', original)]);
      await service.commit(moduleId, [choose(c, name: 'Limits intro')]);
      final h = (await db.select(db.handouts).get()).single;
      handoutId = h.id;
      oldStored = h.storedFilename;
      await (await storage.handoutFile(oldStored)).delete();
      cacheClears = 0;
    });

    test('same PDF picked again: new copy, row updated, name kept', () async {
      final result = await service.replaceFile(
        handoutId,
        await pick('Limits (1).pdf', original),
      );

      expect(result.problem, isNull);
      expect(result.sameFileAsBefore, isTrue);
      final h = (await handouts.getById(handoutId))!;
      expect(h.ownName, 'Limits intro');
      expect(h.originalFilename, 'Limits (1).pdf');
      expect(h.storedFilename, isNot(oldStored));
      expect(h.pageCount, 3);
      final [file] = await storedFiles();
      expect(file.path, endsWith('/${h.storedFilename}'));
      expect(await file.readAsString(), original); // bytes unchanged (rule 3)
      expect(cacheClears, 1);
    });

    test('a different PDF works too and is reported as different', () async {
      final result = await service.replaceFile(
        handoutId,
        await pick('Other.pdf', '%PDF-1.7 something else'),
      );
      expect(result.problem, isNull);
      expect(result.sameFileAsBefore, isFalse);
      expect(
        (await handouts.getById(handoutId))!.sha256,
        sha256.convert('%PDF-1.7 something else'.codeUnits).toString(),
      );
    });

    test(
      'old file still present (unreadable) is deleted after the swap',
      () async {
        final oldFile = await storage.handoutFile(oldStored);
        await oldFile.writeAsString('garbage');
        await service.replaceFile(handoutId, await pick('L.pdf', original));
        expect(await oldFile.exists(), isFalse);
        expect(await storedFiles(), hasLength(1));
      },
    );

    test('not a PDF: rejected, handout unchanged, nothing stored', () async {
      final before = (await handouts.getById(handoutId))!;
      final result = await service.replaceFile(
        handoutId,
        await pick('fake.pdf', 'hello'),
      );
      expect(result.problem, ImportProblem.notPdf);
      expect(await handouts.getById(handoutId), before);
      expect(await storedFiles(), isEmpty);
      expect(cacheClears, 1); // picker cache cleared on failure too
    });

    test('copy fails (storage full): handout unchanged', () async {
      final before = (await handouts.getById(handoutId))!;
      final full = makeService(FullStorage(() async => tmp));
      final result = await full.replaceFile(
        handoutId,
        await pick('L.pdf', original),
      );
      expect(result.problem, ImportProblem.storageFull);
      expect(await handouts.getById(handoutId), before);
    });

    test(
      'row update fails (handout deleted meanwhile): new copy removed',
      () async {
        await handouts.delete(handoutId);
        final result = await service.replaceFile(
          handoutId,
          await pick('L.pdf', original),
        );
        expect(result.problem, ImportProblem.saveFailed);
        expect(await storedFiles(), isEmpty); // no orphaned copy
      },
    );
  });
}
