import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/app.dart';
import 'package:shelms/data/database.dart';
import 'package:shelms/data/providers.dart';
import 'package:shelms/data/repositories/handout_repo.dart';
import 'package:shelms/data/repositories/module_repo.dart';
import 'package:shelms/data/repositories/subject_repo.dart';
import 'package:shelms/services/storage_service.dart';

import '../data/test_db.dart';

/// Records which files the UI asked to delete instead of touching the disk
/// (real file IO doesn't run inside widget tests' fake clock).
class FakeStorage extends StorageService {
  FakeStorage() : super(() async => Directory.systemTemp);
  final deleted = <String>[];

  @override
  Future<int> deleteHandoutFiles(Iterable<String> storedFilenames) async {
    deleted.addAll(storedFilenames);
    return 0;
  }
}

void main() {
  late AppDatabase db;
  late FakeStorage storage;
  late SubjectRepo subjects;
  late ModuleRepo modules;
  late HandoutRepo handouts;

  setUp(() {
    db = openTestDb();
    storage = FakeStorage();
    subjects = SubjectRepo(db);
    modules = ModuleRepo(db);
    handouts = HandoutRepo(db);
  });

  Future<void> startApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          storageServiceProvider.overrideWithValue(storage),
        ],
        child: const ShelmsApp(),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Unmount the app before closing the DB so no query stream is left open.
  tearDown(() => db.close());
  Future<void> stopApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  Future<void> typeAndConfirm(
    WidgetTester tester,
    String text,
    String button,
  ) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, button));
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(
    WidgetTester tester,
    String rowText,
    String item,
  ) async {
    final row = find.ancestor(
      of: find.text(rowText),
      matching: find.byType(ListTile),
    );
    // The ⋮ button on that row (Icons.more_horiz_rounded is the Android default).
    await tester.tap(
      find.descendant(of: row, matching: find.byIcon(Icons.more_horiz_rounded)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(item));
    await tester.pumpAndSettle();
  }

  testWidgets('empty state → add first subject', (tester) async {
    await startApp(tester);
    expect(find.text('No subjects yet'), findsOneWidget);

    await tester.tap(find.text('Add your first subject'));
    await tester.pumpAndSettle();
    // Add is disabled while the field is empty.
    final add = find.widgetWithText(TextButton, 'Add');
    expect(tester.widget<TextButton>(add).onPressed, isNull);

    await typeAndConfirm(tester, '  Math  ', 'Add');
    expect(find.text('Math'), findsOneWidget);
    expect(find.text('No subjects yet'), findsNothing);
    await stopApp(tester);
  });

  testWidgets('blank name shows an error and can’t be saved', (tester) async {
    await startApp(tester);
    await tester.tap(find.text('Subject'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '   ');
    await tester.pumpAndSettle();
    expect(find.text('Name can’t be empty.'), findsOneWidget);
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Add'))
          .onPressed,
      isNull,
    );
    await stopApp(tester);
  });

  testWidgets('duplicate name warns but still saves', (tester) async {
    await subjects.create('Math');
    await startApp(tester);
    await tester.tap(find.text('Subject'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Math');
    await tester.pumpAndSettle();
    expect(
      find.textContaining('already have a subject named “Math”'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Add'));
    await tester.pumpAndSettle();
    expect(find.text('Math'), findsNWidgets(2));
    await stopApp(tester);
  });

  testWidgets('rename subject', (tester) async {
    await subjects.create('Mth');
    await startApp(tester);
    await openMenu(tester, 'Mth', 'Edit');
    await typeAndConfirm(tester, 'Math', 'Save');
    expect(find.text('Math'), findsOneWidget);
    expect(find.text('Mth'), findsNothing);
    await stopApp(tester);
  });

  testWidgets('delete subject: dialog states counts; cancel keeps it; '
      'confirm deletes rows then files', (tester) async {
    final math = await subjects.create('Math');
    final m = await modules.create(math, 'Module 1');
    await addHandout(handouts, m, 'a', stored: 'a.pdf');
    await addHandout(handouts, m, 'b', stored: 'b.pdf');
    await startApp(tester);

    await openMenu(tester, 'Math', 'Delete');
    expect(
      find.textContaining('Deletes “Math”, its 1 module and 2 handouts.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('original downloads are not affected'),
      findsOneWidget,
    );
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Math'), findsOneWidget);

    await openMenu(tester, 'Math', 'Delete');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No subjects yet'), findsOneWidget);
    expect(storage.deleted, unorderedEquals(['a.pdf', 'b.pdf']));
    expect(await db.select(db.handouts).get(), isEmpty);
    await stopApp(tester);
  });

  testWidgets('modules: add, open handouts screen, delete', (tester) async {
    await subjects.create('Math');
    await startApp(tester);
    await tester.tap(find.text('Math'));
    await tester.pumpAndSettle();
    expect(find.text('No modules yet'), findsOneWidget);

    await tester.tap(find.text('Add a module'));
    await tester.pumpAndSettle();
    await typeAndConfirm(tester, 'Limits', 'Add');
    expect(find.text('Limits'), findsOneWidget);

    await tester.tap(find.text('Limits'));
    await tester.pumpAndSettle();
    expect(find.text('No handouts yet'), findsOneWidget);
    expect(find.text('MATH'), findsOneWidget); // subject above the title
    await tester.pageBack();
    await tester.pumpAndSettle();

    await openMenu(tester, 'Limits', 'Delete');
    expect(
      find.textContaining('Deletes “Limits” and its 0 handouts.'),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No modules yet'), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets('move module to another subject', (tester) async {
    final math = await subjects.create('Math');
    final physics = await subjects.create('Physics');
    final m = await modules.create(math, 'Vectors');
    await addHandout(handouts, m, 'h');
    await startApp(tester);

    await tester.tap(find.text('Math'));
    await tester.pumpAndSettle();
    await openMenu(tester, 'Vectors', 'Move to subject…');
    // Only the other subjects are offered.
    expect(find.widgetWithText(SimpleDialogOption, 'Math'), findsNothing);
    await tester.tap(find.widgetWithText(SimpleDialogOption, 'Physics'));
    await tester.pumpAndSettle();

    expect(find.text('No modules yet'), findsOneWidget);
    expect(find.text('Moved “Vectors” to “Physics”.'), findsOneWidget);
    expect(await subjects.countContents(physics), (modules: 1, handouts: 1));
    await stopApp(tester);
  });

  testWidgets('move with no other subject explains why', (tester) async {
    final math = await subjects.create('Math');
    await modules.create(math, 'Vectors');
    await startApp(tester);
    await tester.tap(find.text('Math'));
    await tester.pumpAndSettle();
    await openMenu(tester, 'Vectors', 'Move to subject…');
    expect(find.text('Add another subject first.'), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets('drag handle reorders subjects and the order is saved', (
    tester,
  ) async {
    await subjects.create('A');
    await subjects.create('B');
    await subjects.create('C');
    await startApp(tester);

    // Drag A's handle below C.
    final handleOfA = find.descendant(
      of: find.ancestor(of: find.text('A'), matching: find.byType(ListTile)),
      matching: find.byIcon(Icons.drag_handle_rounded),
    );
    final gesture = await tester.startGesture(tester.getCenter(handleOfA));
    await tester.pump(); // the handle starts a drag immediately, no long press
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    final saved = (await subjects.getAll()).map((s) => s.name);
    expect(saved, ['B', 'C', 'A']);
    final ys = ['A', 'B', 'C'].map((t) => tester.getCenter(find.text(t)).dy);
    expect(ys.elementAt(1) < ys.elementAt(2), isTrue); // B above C
    expect(ys.elementAt(2) < ys.elementAt(0), isTrue); // C above A
    await stopApp(tester);
  });
}
