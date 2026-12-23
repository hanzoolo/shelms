import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/data/database.dart';
import 'package:shelms/data/repositories/handout_repo.dart';
import 'package:shelms/data/repositories/module_repo.dart';
import 'package:shelms/data/repositories/name_rules.dart';
import 'package:shelms/data/repositories/subject_repo.dart';

import 'test_db.dart';

void main() {
  late AppDatabase db;
  late SubjectRepo subjects;
  late ModuleRepo modules;
  late HandoutRepo handouts;

  setUp(() {
    db = openTestDb();
    subjects = SubjectRepo(db);
    modules = ModuleRepo(db);
    handouts = HandoutRepo(db);
  });
  tearDown(() => db.close());

  Future<List<String>> names() async =>
      (await subjects.watchAll().first).map((s) => s.name).toList();

  test('foreign keys are enabled', () async {
    final row = await db.customSelect('PRAGMA foreign_keys').getSingle();
    expect(row.data.values.single, 1);
  });

  group('create', () {
    test('new subjects go to the bottom', () async {
      await subjects.create('Math');
      await subjects.create('Physics');
      await subjects.create('English');
      expect(await names(), ['Math', 'Physics', 'English']);
    });

    test('trims the name', () async {
      await subjects.create('  Math  ');
      expect(await names(), ['Math']);
    });

    test('rejects empty, blank, and too-long names', () async {
      expect(() => subjects.create(''), throwsA(isA<InvalidNameException>()));
      expect(
        () => subjects.create('   '),
        throwsA(isA<InvalidNameException>()),
      );
      expect(
        () => subjects.create('a' * 101),
        throwsA(isA<InvalidNameException>()),
      );
      expect(await names(), isEmpty);
    });

    test('accepts exactly 100 characters', () async {
      await subjects.create('a' * 100);
      expect(await names(), ['a' * 100]);
    });
  });

  group('rename', () {
    test('changes the name', () async {
      final id = await subjects.create('Mth');
      await subjects.rename(id, ' Math ');
      expect(await names(), ['Math']);
    });

    test('unknown id throws', () async {
      expect(() => subjects.rename(999, 'X'), throwsStateError);
    });

    test('invalid name leaves the old one', () async {
      final id = await subjects.create('Math');
      await expectLater(
        subjects.rename(id, ''),
        throwsA(isA<InvalidNameException>()),
      );
      expect(await names(), ['Math']);
    });
  });

  test('nameExists finds exact duplicates and can exclude one id', () async {
    final id = await subjects.create('Math');
    expect(await subjects.nameExists('Math'), isTrue);
    expect(await subjects.nameExists(' Math '), isTrue);
    expect(await subjects.nameExists('Physics'), isFalse);
    // Renaming Math to Math is not a duplicate of itself.
    expect(await subjects.nameExists('Math', excludeId: id), isFalse);
  });

  group('reorder', () {
    test('saves the new order', () async {
      final a = await subjects.create('A');
      final b = await subjects.create('B');
      final c = await subjects.create('C');
      await subjects.reorder([c, a, b]);
      expect(await names(), ['C', 'A', 'B']);
    });

    test('rejects a list that is missing, repeating, or adding ids', () async {
      final a = await subjects.create('A');
      final b = await subjects.create('B');
      expect(() => subjects.reorder([a]), throwsArgumentError);
      expect(() => subjects.reorder([a, a]), throwsArgumentError);
      expect(() => subjects.reorder([a, b, 999]), throwsArgumentError);
      expect(await names(), ['A', 'B']);
    });

    test('new subject after a reorder still goes to the bottom', () async {
      final a = await subjects.create('A');
      final b = await subjects.create('B');
      await subjects.reorder([b, a]);
      await subjects.create('C');
      expect(await names(), ['B', 'A', 'C']);
    });
  });

  group('delete', () {
    test('cascades to modules and handouts and returns their files', () async {
      final math = await subjects.create('Math');
      final other = await subjects.create('Other');
      final m1 = await modules.create(math, 'Module 1');
      final m2 = await modules.create(math, 'Module 2');
      final kept = await modules.create(other, 'Kept');
      await addHandout(handouts, m1, 'h1', stored: 'f1.pdf');
      await addHandout(handouts, m2, 'h2', stored: 'f2.pdf');
      await addHandout(handouts, kept, 'h3', stored: 'f3.pdf');

      expect(await subjects.countContents(math), (modules: 2, handouts: 2));

      final files = await subjects.delete(math);

      expect(files, unorderedEquals(['f1.pdf', 'f2.pdf']));
      expect(await names(), ['Other']);
      final allModules = await db.select(db.modules).get();
      final allHandouts = await db.select(db.handouts).get();
      expect(allModules.map((m) => m.name), ['Kept']);
      expect(allHandouts.map((h) => h.storedFilename), ['f3.pdf']);
    });

    test('empty subject returns no files', () async {
      final id = await subjects.create('Empty');
      expect(await subjects.countContents(id), (modules: 0, handouts: 0));
      expect(await subjects.delete(id), isEmpty);
      expect(await names(), isEmpty);
    });
  });

  test('watchAll emits again after a change', () async {
    final stream = subjects.watchAll().map((l) => l.map((s) => s.name));
    final expectation = expectLater(
      stream,
      emitsInOrder([
        isEmpty,
        ['Math'],
      ]),
    );
    await pumpEventQueue();
    await subjects.create('Math');
    await expectation;
  });

  group('watchContentCounts (D29)', () {
    test(
      'counts modules and handouts per subject, including empty ones',
      () async {
        final math = await subjects.create('Math');
        final empty = await subjects.create('Empty one');
        final m1 = await modules.create(math, 'M1');
        await modules.create(math, 'M2'); // a module with no handouts
        await addHandout(handouts, m1, 'a');
        await addHandout(handouts, m1, 'b');

        final counts = await subjects.watchContentCounts().first;
        expect(counts[math], (modules: 2, handouts: 2));
        expect(counts[empty], (modules: 0, handouts: 0));
      },
    );

    test('updates live: import, move and delete', () async {
      final a = await subjects.create('A');
      final b = await subjects.create('B');
      final ma = await modules.create(a, 'MA');
      final mb = await modules.create(b, 'MB');
      final seen = <String>[];
      final sub = subjects.watchContentCounts().listen(
        (c) => seen.add('A${c[a]!.handouts} B${c[b]!.handouts}'),
      );
      Future<void> settle() => Future<void>.delayed(Duration.zero);

      await settle();
      final h = await addHandout(handouts, ma, 'x');
      await settle();
      await handouts.moveToModule(h, mb);
      await settle();
      await handouts.delete(h);
      await settle();
      await sub.cancel();
      expect(seen, ['A0 B0', 'A1 B0', 'A0 B1', 'A0 B0']);
    });
  });
}
