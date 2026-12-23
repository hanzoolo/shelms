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
  late int math;
  late int physics;

  setUp(() async {
    db = openTestDb();
    subjects = SubjectRepo(db);
    modules = ModuleRepo(db);
    handouts = HandoutRepo(db);
    math = await subjects.create('Math');
    physics = await subjects.create('Physics');
  });
  tearDown(() => db.close());

  Future<List<String>> namesIn(int subjectId) async =>
      (await modules.watchForSubject(subjectId).first)
          .map((m) => m.name)
          .toList();

  test('create keeps each subject’s modules separate and in order', () async {
    await modules.create(math, 'M1');
    await modules.create(physics, 'P1');
    await modules.create(math, 'M2');
    expect(await namesIn(math), ['M1', 'M2']);
    expect(await namesIn(physics), ['P1']);
  });

  test('create rejects an invalid name', () async {
    expect(
      () => modules.create(math, ' '),
      throwsA(isA<InvalidNameException>()),
    );
  });

  test('create in a missing subject fails (foreign key)', () async {
    expect(() => modules.create(999, 'Orphan'), throwsA(anything));
  });

  test('rename', () async {
    final id = await modules.create(math, 'M1');
    await modules.rename(id, 'Limits');
    expect(await namesIn(math), ['Limits']);
    expect(() => modules.rename(999, 'X'), throwsStateError);
  });

  test('nameExistsInSubject only checks siblings', () async {
    final id = await modules.create(math, 'Module 1');
    expect(await modules.nameExistsInSubject(math, 'Module 1'), isTrue);
    expect(await modules.nameExistsInSubject(physics, 'Module 1'), isFalse);
    expect(
      await modules.nameExistsInSubject(math, 'Module 1', excludeId: id),
      isFalse,
    );
  });

  test(
    'reorder within a subject; ids from another subject are rejected',
    () async {
      final a = await modules.create(math, 'A');
      final b = await modules.create(math, 'B');
      final p = await modules.create(physics, 'P');
      await modules.reorder(math, [b, a]);
      expect(await namesIn(math), ['B', 'A']);
      expect(() => modules.reorder(math, [b, a, p]), throwsArgumentError);
    },
  );

  group('moveToSubject', () {
    test('moves to the bottom of the target and takes its handouts', () async {
      final m1 = await modules.create(math, 'M1');
      await modules.create(physics, 'P1');
      await addHandout(handouts, m1, 'h1');
      await addHandout(handouts, m1, 'h2');

      await modules.moveToSubject(m1, physics);

      expect(await namesIn(math), isEmpty);
      expect(await namesIn(physics), ['P1', 'M1']);
      final moved = await handouts.watchForModule(m1).first;
      expect(moved.map((h) => h.ownName), ['h1', 'h2']);
      expect(await subjects.countContents(physics), (modules: 2, handouts: 2));
      expect(await subjects.countContents(math), (modules: 0, handouts: 0));
    });

    test('to the same subject changes nothing', () async {
      final a = await modules.create(math, 'A');
      await modules.create(math, 'B');
      await modules.moveToSubject(a, math);
      expect(await namesIn(math), ['A', 'B']);
    });

    test('to a missing subject fails and leaves the module', () async {
      final a = await modules.create(math, 'A');
      await expectLater(modules.moveToSubject(a, 999), throwsA(anything));
      expect(await namesIn(math), ['A']);
    });

    test('a missing module throws', () async {
      expect(() => modules.moveToSubject(999, math), throwsStateError);
    });
  });

  test(
    'delete removes its handouts, returns their files, keeps siblings',
    () async {
      final m1 = await modules.create(math, 'M1');
      final m2 = await modules.create(math, 'M2');
      await addHandout(handouts, m1, 'a', stored: 'a.pdf');
      await addHandout(handouts, m1, 'b', stored: 'b.pdf');
      await addHandout(handouts, m2, 'c', stored: 'c.pdf');

      expect(await modules.countHandouts(m1), 2);
      expect(await modules.delete(m1), unorderedEquals(['a.pdf', 'b.pdf']));

      expect(await namesIn(math), ['M2']);
      final left = await db.select(db.handouts).get();
      expect(left.map((h) => h.storedFilename), ['c.pdf']);
    },
  );

  test(
    'getAllWithSubject lists every module in on-screen order with its subject',
    () async {
      final p1 = await modules.create(physics, 'P1');
      await modules.create(math, 'M1');
      await modules.create(math, 'M2');
      await modules.reorder(physics, [p1]);
      // Put Physics above Math.
      await subjects.reorder([physics, math]);

      final all = await modules.getAllWithSubject();
      expect(
        [for (final t in all) '${t.subjectName} › ${t.module.name}'],
        ['Physics › P1', 'Math › M1', 'Math › M2'],
      );
    },
  );

  test(
    'watchHandoutCounts: per module of one subject, 0 for empty (D29)',
    () async {
      final m1 = await modules.create(math, 'M1');
      final m2 = await modules.create(math, 'M2');
      final other = await modules.create(physics, 'P1');
      await addHandout(handouts, m1, 'a');
      await addHandout(handouts, m1, 'b');
      await addHandout(handouts, other, 'c');

      expect(await modules.watchHandoutCounts(math).first, {m1: 2, m2: 0});
    },
  );
}
