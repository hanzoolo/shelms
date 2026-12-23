import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/app.dart';
import 'package:shelms/data/database.dart';
import 'package:shelms/data/providers.dart';
import 'package:shelms/data/repositories/handout_repo.dart';
import 'package:shelms/data/repositories/module_repo.dart';
import 'package:shelms/data/repositories/settings_repo.dart';
import 'package:shelms/data/repositories/subject_repo.dart';
import 'package:shelms/services/storage_service.dart';
import 'package:shelms/features/handouts/handouts_screen.dart';
import 'package:shelms/features/modules/modules_screen.dart';
import 'package:shelms/features/subjects/subjects_screen.dart';
import 'package:shelms/theme.dart';
import 'package:shelms/widgets/glass.dart';

import '../data/test_db.dart';

/// Every file "exists"; no disk access under the fake clock.
class FakeStorage extends StorageService {
  FakeStorage() : super(() async => Directory('/fake'));
  @override
  Future<File?> existingHandoutFile(String s) async => File('/fake/$s');
  @override
  Future<Directory> subjectImagesDir() async => Directory('/fake/images');
}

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

  Future<void> startApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          storageServiceProvider.overrideWithValue(FakeStorage()),
        ],
        child: const ShelmsApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> stopApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  Future<void> open(WidgetTester tester, String text) async {
    await tester.tap(find.text(text).first);
    await tester.pumpAndSettle();
  }

  Color? tintOf(WidgetTester tester, Type screen) => tester
      .widget<GlassBackground>(
        find.descendant(
          of: find.byType(screen),
          matching: find.byType(GlassBackground),
        ),
      )
      .tint;

  testWidgets('rows say what they hold: subjects and modules', (tester) async {
    final math = await subjects.create('Math', color: 'purple');
    await subjects.create('Physics');
    final m1 = await modules.create(math, 'Module 1');
    await modules.create(math, 'Module 2');
    await addHandout(handouts, m1, 'a');
    await addHandout(handouts, m1, 'b');
    await startApp(tester);

    expect(find.text('2 modules · 2 handouts'), findsOneWidget);
    expect(find.text('Empty'), findsOneWidget); // Physics

    await open(tester, 'Math');
    expect(find.text('2 handouts'), findsOneWidget); // Module 1
    expect(find.text('Empty'), findsOneWidget); // Module 2
    await stopApp(tester);
  });

  testWidgets('counts update after an import elsewhere', (tester) async {
    final math = await subjects.create('Math');
    final m1 = await modules.create(math, 'Module 1');
    await addHandout(handouts, m1, 'a');
    await startApp(tester);
    expect(find.text('1 module · 1 handout'), findsOneWidget);
    await addHandout(handouts, m1, 'b');
    await tester.pumpAndSettle();
    expect(find.text('1 module · 2 handouts'), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets('back buttons name where they lead; tapping goes up one level', (
    tester,
  ) async {
    final math = await subjects.create('Math');
    await modules.create(math, 'Module 1');
    await startApp(tester);

    await open(tester, 'Math');
    expect(find.byType(ModulesScreen), findsOneWidget);
    expect(find.text('Subjects'), findsOneWidget); // "‹ Subjects"

    await open(tester, 'Module 1');
    expect(find.byType(HandoutsScreen), findsOneWidget);
    // The back label names the subject (the large title is the module).
    final back = find.byTooltip('Back');
    expect(
      find.descendant(of: back, matching: find.text('Math')),
      findsOneWidget,
    );

    await tester.tap(back);
    await tester.pumpAndSettle();
    expect(find.byType(HandoutsScreen), findsNothing);
    expect(find.byType(ModulesScreen), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(ModulesScreen), findsNothing);
    expect(find.byType(SubjectsScreen), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets(
    'inside a subject the background takes its colour; home doesn’t',
    (tester) async {
      final math = await subjects.create('Math', color: 'orange');
      await modules.create(math, 'Module 1');
      await startApp(tester);
      expect(tintOf(tester, SubjectsScreen), isNull);

      final orange = AppColors.pick(
        AppColors.subjectColors['orange']!,
        Brightness.light,
      );
      await open(tester, 'Math');
      expect(tintOf(tester, ModulesScreen), orange);
      await open(tester, 'Module 1');
      expect(tintOf(tester, HandoutsScreen), orange);
      await stopApp(tester);
    },
  );

  testWidgets('a long subject name in the back button stays on one line at '
      'the largest text size', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await SettingsRepo(
      db,
    ).save(AppSettingsData.defaults.copyWith(textScale: 1.3));
    const long = 'Database Management Systems and Information Assurance';
    final s = await subjects.create(long);
    await modules.create(s, 'Week 2');
    await startApp(tester);
    await open(tester, long);
    await open(tester, 'Week 2');

    final label = find.descendant(
      of: find.byTooltip('Back'),
      matching: find.text(long),
    );
    final text = tester.widget<Text>(label);
    expect(text.maxLines, 1);
    expect(text.overflow, TextOverflow.ellipsis);
    // One line tall, and the button leaves most of the bar for the title.
    final week = tester.getSize(find.text('Week 2').first);
    expect(tester.getSize(label).height, lessThan(week.height));
    expect(
      tester.getSize(find.byTooltip('Back')).width,
      lessThanOrEqualTo(
        tester.view.physicalSize.width / tester.view.devicePixelRatio * 0.45 +
            0.5,
      ),
    );
    await stopApp(tester);
  });
}
