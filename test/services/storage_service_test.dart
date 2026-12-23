import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/services/storage_service.dart';

void main() {
  late Directory base;
  late StorageService storage;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('shelms_storage_test');
    storage = StorageService(() async => base);
    await Directory('${base.path}/handouts').create();
  });
  tearDown(() => base.delete(recursive: true));

  Future<File> makeFile(String name) =>
      File('${base.path}/handouts/$name').writeAsString('%PDF-1.4 test');

  group('copyIntoStore', () {
    test('creates <uuid>.pdf with identical bytes and no .tmp left', () async {
      await Directory('${base.path}/handouts').delete(); // also creates it
      final source = File('${base.path}/source.pdf');
      final bytes = List<int>.generate(300000, (i) => i % 256);
      await source.writeAsBytes(bytes);

      final name = await storage.copyIntoStore(source.path);

      expect(name, matches(RegExp(r'^[0-9a-f-]{36}\.pdf$')));
      final names = await Directory(
        '${base.path}/handouts',
      ).list().map((e) => e.uri.pathSegments.last).toList();
      expect(names, [name]);
      expect(await File('${base.path}/handouts/$name').readAsBytes(), bytes);
      expect(await source.exists(), isTrue); // source untouched
    });

    test('two copies of one file get different names', () async {
      final source = await File('${base.path}/s.pdf').writeAsString('%PDF-');
      final a = await storage.copyIntoStore(source.path);
      final b = await storage.copyIntoStore(source.path);
      expect(a, isNot(b));
    });

    test('missing source throws and leaves no .tmp', () async {
      await expectLater(
        storage.copyIntoStore('${base.path}/nope.pdf'),
        throwsA(isA<FileSystemException>()),
      );
      expect(await Directory('${base.path}/handouts').list().toList(), isEmpty);
    });
  });

  test('cleanupTmpFiles deletes only .tmp files (D14)', () async {
    await makeFile('a.pdf.tmp');
    await makeFile('b.tmp');
    final kept = [
      await makeFile('orphan.pdf'), // no DB row: still never auto-deleted
      await makeFile('tmp.pdf'),
      await makeFile('notes.tmp.pdf'),
    ];

    expect(await storage.cleanupTmpFiles(), 2);

    for (final f in kept) {
      expect(await f.exists(), isTrue, reason: f.path);
    }
    expect(await Directory('${base.path}/handouts').list().length, 3);
  });

  test('cleanupTmpFiles with no handouts folder yet does nothing', () async {
    await Directory('${base.path}/handouts').delete();
    expect(await storage.cleanupTmpFiles(), 0);
  });

  test('deletes only the listed files', () async {
    final a = await makeFile('a.pdf');
    final b = await makeFile('b.pdf');
    final keep = await makeFile('keep.pdf');

    final failed = await storage.deleteHandoutFiles(['a.pdf', 'b.pdf']);

    expect(failed, 0);
    expect(await a.exists(), isFalse);
    expect(await b.exists(), isFalse);
    expect(await keep.exists(), isTrue);
  });

  test('an already-missing file is not a failure', () async {
    expect(await storage.deleteHandoutFiles(['gone.pdf']), 0);
  });

  test('a delete the OS refuses is counted and the file is left', () async {
    final stuck = await makeFile('stuck.pdf');
    // Without write permission on the folder, files in it can't be removed.
    final dir = '${base.path}/handouts';
    await Process.run('chmod', ['a-w', dir]);
    try {
      expect(await storage.deleteHandoutFiles(['stuck.pdf']), 1);
      expect(await stuck.exists(), isTrue);
    } finally {
      await Process.run('chmod', ['u+w', dir]); // so tearDown can clean up
    }
  });

  test('one failure does not stop the other deletes', () async {
    final ok = await makeFile('ok.pdf');
    final failed = await storage.deleteHandoutFiles(['../bad.pdf', 'ok.pdf']);
    expect(failed, 1);
    expect(await ok.exists(), isFalse);
  });

  test('names that point outside the handouts folder are refused', () async {
    final outside = await File('${base.path}/outside.pdf').writeAsString('x');
    expect(await storage.deleteHandoutFiles(['../outside.pdf']), 1);
    expect(await outside.exists(), isTrue);
    expect(() => storage.handoutFile('a/b.pdf'), throwsArgumentError);
  });
}
