import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/data/database.dart';
import 'package:shelms/data/repositories/handout_repo.dart';
import 'package:shelms/data/repositories/module_repo.dart';
import 'package:shelms/data/repositories/name_rules.dart';
import 'package:shelms/data/repositories/subject_repo.dart';

import 'test_db.dart';

void main() {
  late AppDatabase db;
  late HandoutRepo handouts;
  late int m1;
  late int m2;
  late int otherSubjectModule;

  setUp(() async {
    db = openTestDb();
    final subjects = SubjectRepo(db);
    final modules = ModuleRepo(db);
    handouts = HandoutRepo(db);
    final math = await subjects.create('Math');
    final physics = await subjects.create('Physics');
    m1 = await modules.create(math, 'M1');
    m2 = await modules.create(math, 'M2');
    otherSubjectModule = await modules.create(physics, 'P1');
  });
  tearDown(() => db.close());

  Future<List<String>> namesIn(int moduleId) async =>
      (await handouts.watchForModule(moduleId).first)
          .map((h) => h.ownName)
          .toList();

  test('insert stores every field and appends at the bottom', () async {
    final id = await handouts.insert(
      moduleId: m1,
      ownName: '  Limits intro ',
      originalFilename: '02 Handout 01.pdf',
      storedFilename: 'uuid-1.pdf',
      sha256: 'abc',
      sizeBytes: 1234,
      pageCount: 12,
    );
    await addHandout(handouts, m1, 'Second');

    final list = await handouts.watchForModule(m1).first;
    expect(list.map((h) => h.ownName), ['Limits intro', 'Second']);
    final h = list.first;
    expect(h.id, id);
    expect(h.originalFilename, '02 Handout 01.pdf');
    expect(h.storedFilename, 'uuid-1.pdf');
    expect(h.sha256, 'abc');
    expect(h.sizeBytes, 1234);
    expect(h.pageCount, 12);
    expect(h.lastPage, isNull);
    expect(h.lastOpenedAt, isNull);
  });

  test('insert: own part may be empty (D30) but not over 100', () async {
    final id = await addHandout(handouts, m1, '   ');
    expect((await handouts.getById(id))!.ownName, ''); // shown as "Math"
    expect(
      () => addHandout(handouts, m1, 'x' * (maxNameLength + 1)),
      throwsA(isA<InvalidNameException>()),
    );
  });

  test('rename: own part may be emptied, not made too long', () async {
    final id = await addHandout(handouts, m1, 'Limits');
    await handouts.rename(id, '  ');
    expect((await handouts.getById(id))!.ownName, '');
    expect(
      () => handouts.rename(id, 'x' * (maxNameLength + 1)),
      throwsA(isA<InvalidNameException>()),
    );
  });

  test('stored filename must be unique', () async {
    await addHandout(handouts, m1, 'a', stored: 'same.pdf');
    await expectLater(
      addHandout(handouts, m1, 'b', stored: 'same.pdf'),
      throwsA(anything),
    );
    expect(await namesIn(m1), ['a']);
  });

  test('insert into a missing module fails (foreign key)', () async {
    expect(() => addHandout(handouts, 999, 'x'), throwsA(anything));
  });

  test('rename changes only the display name', () async {
    final id = await addHandout(handouts, m1, 'old', stored: 'f.pdf');
    await handouts.rename(id, 'New name');
    final h = (await handouts.watchForModule(m1).first).single;
    expect(h.ownName, 'New name');
    expect(h.originalFilename, '02 Handout 01.pdf');
    expect(h.storedFilename, 'f.pdf');
    expect(() => handouts.rename(999, 'x'), throwsStateError);
  });

  test('delete returns the stored filename; unknown id returns null', () async {
    final id = await addHandout(handouts, m1, 'a', stored: 'a.pdf');
    await addHandout(handouts, m1, 'b');
    expect(await handouts.delete(id), 'a.pdf');
    expect(await namesIn(m1), ['b']);
    expect(await handouts.delete(id), isNull);
  });

  test('reorder within a module; foreign ids rejected', () async {
    final a = await addHandout(handouts, m1, 'a');
    final b = await addHandout(handouts, m1, 'b');
    final c = await addHandout(handouts, m1, 'c');
    final other = await addHandout(handouts, m2, 'x');
    await handouts.reorder(m1, [c, a, b]);
    expect(await namesIn(m1), ['c', 'a', 'b']);
    expect(() => handouts.reorder(m1, [c, a, b, other]), throwsArgumentError);
  });

  test('findBySha256 gives full name and Subject › Module, or null', () async {
    expect(await handouts.findBySha256('hash-a'), isNull);
    await addHandout(handouts, otherSubjectModule, 'a'); // sha256 'hash-a'
    expect(await handouts.findBySha256('hash-a'), (
      displayName: 'Physics – a',
      subjectName: 'Physics',
      moduleName: 'P1',
    ));
  });

  group('the subject part follows the handout (D30)', () {
    Future<String?> fullName(String sha) async =>
        (await handouts.findBySha256(sha))?.displayName;

    test('after a move to another subject', () async {
      final a = await addHandout(handouts, m1, 'a');
      expect(await fullName('hash-a'), 'Math – a');
      await handouts.moveToModule(a, otherSubjectModule);
      expect(await fullName('hash-a'), 'Physics – a');
    });

    test('after its module moves to another subject', () async {
      await addHandout(handouts, m1, 'a');
      final physics = (await SubjectRepo(db).getAll()).last.id;
      await ModuleRepo(db).moveToSubject(m1, physics);
      expect(await fullName('hash-a'), 'Physics – a');
    });

    test('after the subject is renamed', () async {
      await addHandout(handouts, m1, 'a');
      final math = (await SubjectRepo(db).getAll()).first.id;
      await SubjectRepo(db).rename(math, 'Calculus');
      expect(await fullName('hash-a'), 'Calculus – a');
    });

    test('an empty own part is just the subject', () async {
      await addHandout(handouts, m1, '');
      expect(await fullName('hash-'), 'Math');
    });
  });

  group('moveToModule', () {
    test('moves to the bottom of a module in another subject', () async {
      final a = await addHandout(handouts, m1, 'a');
      await addHandout(handouts, otherSubjectModule, 'p');
      await handouts.moveToModule(a, otherSubjectModule);
      expect(await namesIn(m1), isEmpty);
      expect(await namesIn(otherSubjectModule), ['p', 'a']);
    });

    test('to the same module changes nothing', () async {
      final a = await addHandout(handouts, m1, 'a');
      await addHandout(handouts, m1, 'b');
      await handouts.moveToModule(a, m1);
      expect(await namesIn(m1), ['a', 'b']);
    });

    test('to a missing module fails and leaves the handout', () async {
      final a = await addHandout(handouts, m1, 'a');
      await expectLater(handouts.moveToModule(a, 999), throwsA(anything));
      expect(await namesIn(m1), ['a']);
    });

    test('a missing handout throws', () async {
      expect(() => handouts.moveToModule(999, m1), throwsStateError);
    });
  });

  group('reader bookkeeping', () {
    test('getById returns the handout or null', () async {
      final id = await addHandout(handouts, m1, 'a');
      expect((await handouts.getById(id))!.ownName, 'a');
      expect(await handouts.getById(999), isNull);
    });

    test(
      'markOpened, saveLastPage, setPageCount update only that handout',
      () async {
        final a = await addHandout(handouts, m1, 'a');
        final b = await addHandout(handouts, m1, 'b');
        final before = DateTime.now().subtract(const Duration(seconds: 2));

        await handouts.markOpened(a);
        await handouts.saveLastPage(a, 7);
        await handouts.setPageCount(a, 12);

        final ha = (await handouts.getById(a))!;
        expect(ha.lastOpenedAt!.isAfter(before), isTrue);
        expect(ha.lastPage, 7);
        expect(ha.pageCount, 12);
        final hb = (await handouts.getById(b))!;
        expect(hb.lastOpenedAt, isNull);
        expect(hb.lastPage, isNull);
      },
    );

    test('updating a deleted handout does nothing and doesn’t throw', () async {
      await handouts.saveLastPage(999, 3);
      await handouts.markOpened(999);
      expect(await db.select(db.handouts).get(), isEmpty);
    });
  });

  group('M5 handout management', () {
    test('getDetails gives the row with Subject › Module, or null', () async {
      final id = await addHandout(handouts, otherSubjectModule, 'Waves');
      final d = (await handouts.getDetails(id))!;
      expect(d.handout.ownName, 'Waves');
      expect(d.handout.originalFilename, '02 Handout 01.pdf');
      expect(d.subjectName, 'Physics');
      expect(d.moduleName, 'P1');
      expect(await handouts.getDetails(999), isNull);
    });

    test(
      'replaceFile swaps the file fields, keeps name/module/order/last page, '
      'and returns the old stored filename',
      () async {
        await addHandout(handouts, m1, 'First');
        final id = await addHandout(handouts, m1, 'Limits', stored: 'old.pdf');
        await handouts.saveLastPage(id, 4);
        final before = (await handouts.getById(id))!;

        final old = await handouts.replaceFile(
          id,
          originalFilename: 'Limits (re-download).pdf',
          storedFilename: 'new.pdf',
          sha256: 'new-hash',
          sizeBytes: 2048,
          pageCount: 9,
        );

        expect(old, 'old.pdf');
        final after = (await handouts.getById(id))!;
        expect(after.storedFilename, 'new.pdf');
        expect(after.originalFilename, 'Limits (re-download).pdf');
        expect(after.sha256, 'new-hash');
        expect(after.sizeBytes, 2048);
        expect(after.pageCount, 9);
        // Kept: what the student set up.
        expect(after.ownName, 'Limits');
        expect(after.moduleId, m1);
        expect(after.sortOrder, before.sortOrder);
        expect(after.lastPage, 4);
        expect(after.importedAt, before.importedAt);
        expect(await namesIn(m1), ['First', 'Limits']);
      },
    );

    test(
      'replaceFile on a missing handout throws and changes nothing',
      () async {
        expect(
          () => handouts.replaceFile(
            999,
            originalFilename: 'x.pdf',
            storedFilename: 'x.pdf',
            sha256: 'h',
            sizeBytes: 1,
            pageCount: 1,
          ),
          throwsStateError,
        );
        expect(await db.select(db.handouts).get(), isEmpty);
      },
    );
  });

  group('watchSearch (SPEC §3, D11)', () {
    Future<List<String>> search(String q) async =>
        (await handouts.watchSearch(q).first)
            .map(
              (r) =>
                  '${r.handout.ownName} (${r.subjectName} › ${r.moduleName})',
            )
            .toList();

    Future<void> add(int module, String name, String original) =>
        handouts.insert(
          moduleId: module,
          ownName: name,
          originalFilename: original,
          storedFilename: '$name.pdf',
          sha256: 'h-$name',
          sizeBytes: 1,
        );

    setUp(() async {
      await add(m1, 'Limits intro', '02 Handout 01.pdf');
      await add(m2, 'Derivatives', '03 Handout 01.pdf');
      await add(otherSubjectModule, 'Waves 50% done', 'phys_notes.pdf');
    });

    test(
      'matches the display name, ignoring case, with Subject › Module',
      () async {
        expect(await search('LIMITS'), ['Limits intro (Math › M1)']);
      },
    );

    test('matches the original filename too', () async {
      expect(await search('03 handout'), ['Derivatives (Math › M2)']);
    });

    test('every word must match, in either field, any order', () async {
      expect(await search('handout limits'), ['Limits intro (Math › M1)']);
      expect(await search('limits derivatives'), isEmpty);
    });

    test(
      'results follow the student’s order: subject, module, handout',
      () async {
        await SubjectRepo(db).reorder([
          (await SubjectRepo(db).getAll()).last.id, // Physics first
          (await SubjectRepo(db).getAll()).first.id,
        ]);
        expect(await search('.pdf'), [
          'Waves 50% done (Physics › P1)',
          'Limits intro (Math › M1)',
          'Derivatives (Math › M2)',
        ]);
      },
    );

    test('% and _ are searched literally, not as wildcards', () async {
      expect(await search('50%'), ['Waves 50% done (Physics › P1)']);
      expect(await search('%'), ['Waves 50% done (Physics › P1)']);
      expect(await search('phys_'), ['Waves 50% done (Physics › P1)']);
      expect(await search('ph_s'), isEmpty); // "_" isn't "any character"
    });

    test(
      'matches the subject name too, since it is part of the name (D30)',
      () async {
        expect(await search('math limits'), ['Limits intro (Math › M1)']);
        expect(await search('PHYSICS'), ['Waves 50% done (Physics › P1)']);
      },
    );

    test('blank query gives nothing; no match gives nothing', () async {
      expect(await search('   '), isEmpty);
      expect(await search('chemistry'), isEmpty);
    });

    test('live: a rename shows up in the open results', () async {
      final id = (await db.select(db.handouts).get()).first.id;
      final updates = handouts.watchSearch('calculus');
      final expectation = expectLater(
        updates.map((r) => r.length),
        emitsInOrder([0, 1]),
      );
      await Future<void>.delayed(Duration.zero);
      await handouts.rename(id, 'Calculus: limits');
      await expectation;
    });
  });
}
