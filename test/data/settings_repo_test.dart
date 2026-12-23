import 'package:flutter/material.dart' show ThemeMode;
import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/data/database.dart';
import 'package:shelms/data/repositories/settings_repo.dart';
import 'package:shelms/data/repositories/subject_repo.dart';

import 'test_db.dart';

void main() {
  late AppDatabase db;
  late SettingsRepo repo;

  setUp(() {
    db = openTestDb();
    repo = SettingsRepo(db);
  });
  tearDown(() => db.close());

  test('a fresh database has the defaults', () async {
    expect(await repo.get(), AppSettingsData.defaults);
    expect(AppSettingsData.defaults.themeMode, ThemeMode.system);
    expect(AppSettingsData.defaults.textScale, 1.0);
  });

  test('save then get; saving again updates the one row', () async {
    const a = AppSettingsData(
      themeMode: ThemeMode.dark,
      accent: 'purple',
      textScale: 1.15,
    );
    await repo.save(a);
    expect(await repo.get(), a);
    await repo.save(a.copyWith(themeMode: ThemeMode.light));
    expect((await repo.get()).themeMode, ThemeMode.light);
    expect(await db.select(db.appSettings).get(), hasLength(1));
  });

  test('watch emits the new settings after a save', () async {
    final seen = expectLater(
      repo.watch().map((s) => s.accent),
      emitsInOrder(['blue', 'green']),
    );
    await Future<void>.delayed(Duration.zero);
    await repo.save(AppSettingsData.defaults.copyWith(accent: 'green'));
    await seen;
  });

  test('an unknown stored theme mode falls back to System', () async {
    await db.customStatement(
      "INSERT INTO app_settings (id, theme_mode, accent, text_scale) "
      "VALUES (1, 'sepia', 'blue', 1.0)",
    );
    expect((await repo.get()).themeMode, ThemeMode.system);
  });

  group('subject look (D27)', () {
    late SubjectRepo subjects;
    setUp(() => subjects = SubjectRepo(db));

    test('create stores icon, colour and photo', () async {
      final id = await subjects.create(
        'Math',
        icon: 'calculate',
        color: 'orange',
        imageFilename: 'p.png',
      );
      final s = (await subjects.getAll()).single;
      expect(s.id, id);
      expect(
        (s.icon, s.color, s.imageFilename),
        ('calculate', 'orange', 'p.png'),
      );
    });

    test('updateLook saves all and returns the previous photo', () async {
      final id = await subjects.create('Math', imageFilename: 'old.png');
      final previous = await subjects.updateLook(
        id,
        name: '  Calculus ',
        icon: 'functions',
        color: 'teal',
        imageFilename: 'new.png',
      );
      expect(previous, 'old.png');
      final s = (await subjects.getAll()).single;
      expect(
        (s.name, s.icon, s.color, s.imageFilename),
        ('Calculus', 'functions', 'teal', 'new.png'),
      );
    });

    test('updateLook validates the name and rejects a missing subject', () {
      expect(
        () => subjects.updateLook(
          999,
          name: 'X',
          icon: null,
          color: null,
          imageFilename: null,
        ),
        throwsStateError,
      );
      expect(
        () async => subjects.updateLook(
          await subjects.create('Math'),
          name: '   ',
          icon: null,
          color: null,
          imageFilename: null,
        ),
        throwsA(anything),
      );
    });
  });
}
