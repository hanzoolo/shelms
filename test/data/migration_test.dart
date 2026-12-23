import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/data/database.dart';
import 'package:shelms/data/repositories/handout_repo.dart';
import 'package:shelms/data/repositories/settings_repo.dart';
import 'package:shelms/data/repositories/subject_repo.dart';

/// The exact v1 schema (MVP, as shipped before the v2 upgrade), copied from
/// sqlite_master of a v1 database.
const _v1Schema = [
  'CREATE TABLE "subjects" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      '"name" TEXT NOT NULL, "sort_order" INTEGER NOT NULL, '
      '"created_at" INTEGER NOT NULL)',
  'CREATE TABLE "modules" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      '"subject_id" INTEGER NOT NULL REFERENCES subjects (id) ON DELETE CASCADE, '
      '"name" TEXT NOT NULL, "sort_order" INTEGER NOT NULL, '
      '"created_at" INTEGER NOT NULL)',
  'CREATE TABLE "handouts" ("id" INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT, '
      '"module_id" INTEGER NOT NULL REFERENCES modules (id) ON DELETE CASCADE, '
      '"display_name" TEXT NOT NULL, "original_filename" TEXT NOT NULL, '
      '"stored_filename" TEXT NOT NULL UNIQUE, "sha256" TEXT NOT NULL, '
      '"size_bytes" INTEGER NOT NULL, "page_count" INTEGER NULL, '
      '"sort_order" INTEGER NOT NULL, "imported_at" INTEGER NOT NULL, '
      '"last_opened_at" INTEGER NULL, "last_page" INTEGER NULL)',
];

/// A v1 database holding a subject, a module and a handout, then opened
/// with the current code (which upgrades it).
AppDatabase openUpgradedFromV1() {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(
    NativeDatabase.memory(
      setup: (raw) {
        for (final sql in _v1Schema) {
          raw.execute(sql);
        }
        raw.execute("INSERT INTO subjects VALUES (1, 'Math', 0, 1763452800)");
        raw.execute(
          "INSERT INTO modules VALUES (1, 1, 'Module 1', 0, 1763452800)",
        );
        raw.execute(
          "INSERT INTO handouts VALUES (1, 1, 'Limits intro', "
          "'02 Handout 01.pdf', 'abc.pdf', 'hash', 1234, 3, 0, 1763452800, "
          'NULL, 2)',
        );
        // Tells drift this file is at schema version 1.
        raw.execute('PRAGMA user_version = 1');
      },
    ),
  );
}

/// The v2 schema (the v1 tables plus the subject look columns and settings
/// table), as the student's phone has it before the v3 upgrade.
const _v2Additions = [
  'ALTER TABLE "subjects" ADD COLUMN "icon" TEXT NULL',
  'ALTER TABLE "subjects" ADD COLUMN "color" TEXT NULL',
  'ALTER TABLE "subjects" ADD COLUMN "image_filename" TEXT NULL',
  'CREATE TABLE "app_settings" ("id" INTEGER NOT NULL, '
      '"theme_mode" TEXT NOT NULL DEFAULT \'system\', '
      '"accent" TEXT NOT NULL DEFAULT \'blue\', '
      '"text_scale" REAL NOT NULL DEFAULT 1.0, PRIMARY KEY ("id"))',
];

/// A v2 database with handouts whose (full) names do and don't start with
/// their subject's name, opened with the current code (upgrades to v3).
AppDatabase openUpgradedFromV2(List<(String subject, String handout)> rows) {
  driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
  return AppDatabase(
    NativeDatabase.memory(
      setup: (raw) {
        for (final sql in [..._v1Schema, ..._v2Additions]) {
          raw.execute(sql);
        }
        for (final (i, (subject, handout)) in rows.indexed) {
          final id = i + 1;
          raw.execute(
            'INSERT INTO subjects (id, name, sort_order, created_at) '
            'VALUES (?, ?, ?, 1763452800)',
            [id, subject, i],
          );
          raw.execute(
            "INSERT INTO modules VALUES (?, ?, 'Module 1', 0, 1763452800)",
            [id, id],
          );
          raw.execute(
            'INSERT INTO handouts VALUES (?, ?, ?, ?, ?, ?, 1234, 3, 0, '
            '1763452800, NULL, 5)',
            [id, id, handout, '$handout.pdf', 'stored-$id.pdf', 'hash-$id'],
          );
        }
        raw.execute('PRAGMA user_version = 2');
      },
    ),
  );
}

void main() {
  test('v1 → v2 keeps every subject, module and handout', () async {
    final db = openUpgradedFromV1();
    addTearDown(db.close);

    final subject = (await SubjectRepo(db).getAll()).single;
    expect(subject.name, 'Math');
    // New columns exist and start empty (default look).
    expect(subject.icon, isNull);
    expect(subject.color, isNull);
    expect(subject.imageFilename, isNull);

    final module = (await db.select(db.modules).get()).single;
    expect(module.name, 'Module 1');
    expect(module.subjectId, 1);

    final h = (await HandoutRepo(db).getById(1))!;
    expect(h.ownName, 'Limits intro');
    expect(h.storedFilename, 'abc.pdf');
    expect(h.pageCount, 3);
    expect(h.lastPage, 2);
  });

  test('v1 → v2 adds the settings table, starting at defaults', () async {
    final db = openUpgradedFromV1();
    addTearDown(db.close);
    final settings = await SettingsRepo(db).get();
    expect(settings, AppSettingsData.defaults);
    await SettingsRepo(db).save(settings.copyWith(accent: 'green'));
    expect((await SettingsRepo(db).get()).accent, 'green');
  });

  test('after the upgrade, foreign keys still cascade', () async {
    final db = openUpgradedFromV1();
    addTearDown(db.close);
    await SubjectRepo(db).delete(1);
    expect(await db.select(db.modules).get(), isEmpty);
    expect(await db.select(db.handouts).get(), isEmpty);
  });

  test('the new columns can be written after the upgrade', () async {
    final db = openUpgradedFromV1();
    addTearDown(db.close);
    await SubjectRepo(db).updateLook(
      1,
      name: 'Calculus',
      icon: 'calculate',
      color: 'orange',
      imageFilename: null,
    );
    final s = (await SubjectRepo(db).getAll()).single;
    expect((s.name, s.icon, s.color), ('Calculus', 'calculate', 'orange'));
  });

  test(
    'v2 → v3 keeps only the student\'s own part of each name (D30)',
    () async {
      final db = openUpgradedFromV2([
        ('Math', 'Math'), // D30 default, left as is
        ('Physics', 'Physics Waves'),
        ('Chem', 'chem_lab 1'),
        ('Math 2', 'Math 2 – Limits'),
        ('Art', 'Artists'), // not the subject as a word: kept
        ('Bio', '02 Handout 01'), // no subject in it: kept
      ]);
      addTearDown(db.close);

      final rows = await (db.select(
        db.handouts,
      )..orderBy([(h) => OrderingTerm(expression: h.id)])).get();
      expect(rows.map((h) => h.ownName), [
        '',
        'Waves',
        'lab 1',
        'Limits',
        'Artists',
        '02 Handout 01',
      ]);
      // Shown with the subject in front, nothing lost.
      expect(
        (await HandoutRepo(db).findBySha256('hash-6'))!.displayName,
        'Bio – 02 Handout 01',
      );
      // Every other column is kept.
      final h = rows.first;
      expect(
        (h.originalFilename, h.storedFilename, h.pageCount, h.lastPage),
        ('Math.pdf', 'stored-1.pdf', 3, 5),
      );
    },
  );

  test('v1 → v3 runs both steps', () async {
    final db = openUpgradedFromV1();
    addTearDown(db.close);
    // "Limits intro" doesn't start with "Math": kept word for word.
    expect((await HandoutRepo(db).getById(1))!.ownName, 'Limits intro');
  });
}
