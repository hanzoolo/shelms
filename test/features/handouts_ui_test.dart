import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/app.dart';
import 'package:shelms/data/database.dart';
import 'package:shelms/data/providers.dart';
import 'package:shelms/data/repositories/handout_repo.dart';
import 'package:shelms/data/repositories/module_repo.dart';
import 'package:shelms/data/repositories/subject_repo.dart';
import 'package:shelms/services/import_service.dart';
import 'package:shelms/services/storage_service.dart';

import '../data/test_db.dart';

/// No real disk access (it doesn't run under widget tests' fake clock):
/// files listed in [missing] are "gone", every other file "exists", and
/// deletes are only recorded.
class FakeStorage extends StorageService {
  FakeStorage() : super(() async => Directory.systemTemp);
  final missing = <String>{};
  final deleted = <String>[];

  @override
  Future<File?> existingHandoutFile(String storedFilename) async =>
      missing.contains(storedFilename) ? null : File('/fake/$storedFilename');

  @override
  Future<int> deleteHandoutFiles(Iterable<String> storedFilenames) async {
    deleted.addAll(storedFilenames);
    return 0;
  }
}

/// Records Replace requests and answers with [result]. On success it points
/// the row at a new file, like the real service, so the list refreshes.
/// (The real pipeline is tested in test/services/import_service_test.dart.)
class FakeReplaceService extends ImportService {
  FakeReplaceService(HandoutRepo handouts, StorageService storage)
    : super(
        handouts: handouts,
        storage: storage,
        countPages: (_) async => 1,
        clearPickerCache: () async {},
      );

  ReplaceResult result = const ReplaceResult(sameFileAsBefore: true);
  bool throws = false;
  final replaced = <(int, String)>[];

  @override
  Future<ReplaceResult> replaceFile(int handoutId, PickedPdf file) async {
    replaced.add((handoutId, file.name));
    if (throws) throw StateError('database unavailable');
    if (result.problem == null) {
      await handouts.replaceFile(
        handoutId,
        originalFilename: file.name,
        storedFilename: 'replacement.pdf',
        sha256: 'new',
        sizeBytes: 1,
        pageCount: 1,
      );
    }
    return result;
  }
}

void main() {
  late AppDatabase db;
  late FakeStorage storage;
  late HandoutRepo handouts;
  late FakeReplaceService service;
  late int math;
  late int m1;
  PickedPdf? pickedForReplace;

  setUp(() async {
    db = openTestDb();
    storage = FakeStorage();
    handouts = HandoutRepo(db);
    service = FakeReplaceService(handouts, storage);
    math = await SubjectRepo(db).create('Math');
    m1 = await ModuleRepo(db).create(math, 'Module 1');
    pickedForReplace = const PickedPdf(name: 'Limits.pdf', path: '/c/x.pdf');
  });
  tearDown(() => db.close());

  Future<void> openModule1(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          storageServiceProvider.overrideWithValue(storage),
          importServiceProvider.overrideWithValue(service),
          pickOnePdfProvider.overrideWithValue(() async => pickedForReplace),
        ],
        child: const ShelmsApp(),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Math'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Module 1'));
    await tester.pumpAndSettle();
  }

  Future<void> stopApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  Future<void> openMenu(WidgetTester tester, String row, String item) async {
    await tester.tap(
      find.descendant(
        of: find.ancestor(
          of: find.text('Math – $row'),
          matching: find.byType(ListTile),
        ),
        matching: find.byIcon(Icons.more_horiz_rounded),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text(item));
    await tester.pumpAndSettle();
  }

  // A one-shot query: drift `watch(...).first` hangs under the fake clock.
  Future<List<String>> namesIn(int moduleId) async =>
      (await (db.select(db.handouts)
                ..where((h) => h.moduleId.equals(moduleId))
                ..orderBy([(h) => OrderingTerm(expression: h.sortOrder)]))
              .get())
          .map((h) => h.ownName)
          .toList();

  testWidgets('rename changes only the own part (D30)', (tester) async {
    final id = await addHandout(handouts, m1, 'Handout 01');
    await openModule1(tester);

    await openMenu(tester, 'Handout 01', 'Rename');
    // The subject part is a locked prefix; only the own part is editable.
    expect(find.text('Math – '), findsOneWidget);
    expect(
      tester.widget<EditableText>(find.byType(EditableText)).controller.text,
      'Handout 01',
    );
    await tester.enterText(find.byType(TextField), '  Limits intro ');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Math – Limits intro'), findsOneWidget);
    final h = (await handouts.getById(id))!;
    expect(h.ownName, 'Limits intro'); // trimmed
    expect(h.originalFilename, '02 Handout 01.pdf'); // kept (D3)
    await stopApp(tester);
  });

  testWidgets('delete: SPEC wording; cancel keeps it; confirm removes row '
      'then file', (tester) async {
    await addHandout(handouts, m1, 'Limits', stored: 'limits.pdf');
    await openModule1(tester);

    await openMenu(tester, 'Limits', 'Delete');
    expect(
      find.text(
        'Removes “Math – Limits” from SHELMS. Your original download is not affected.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.widgetWithText(TextButton, 'Cancel'));
    await tester.pumpAndSettle();
    expect(await namesIn(m1), ['Limits']);
    expect(storage.deleted, isEmpty);

    await openMenu(tester, 'Limits', 'Delete');
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(await namesIn(m1), isEmpty);
    expect(storage.deleted, ['limits.pdf']);
    expect(find.text('Deleted “Math – Limits”.'), findsOneWidget);
    expect(find.text('No handouts yet'), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets('move: modules grouped by subject; lands at the bottom there', (
    tester,
  ) async {
    final physics = await SubjectRepo(db).create('Physics');
    final p1 = await ModuleRepo(db).create(physics, 'Waves');
    await ModuleRepo(db).create(math, 'Module 2');
    await addHandout(handouts, p1, 'Already there');
    await addHandout(handouts, m1, 'Limits');
    await openModule1(tester);

    await openMenu(tester, 'Limits', 'Move to module…');
    final dialog = find.byType(SimpleDialog);
    expect(find.text('Move “Math – Limits” to'), findsOneWidget);
    // Current module is not offered; other modules sit under their subject.
    for (final text in ['Math', 'Module 2', 'Physics', 'Waves']) {
      expect(
        find.descendant(of: dialog, matching: find.text(text)),
        findsOneWidget,
      );
    }
    expect(
      find.descendant(of: dialog, matching: find.text('Module 1')),
      findsNothing,
    );

    await tester.tap(find.descendant(of: dialog, matching: find.text('Waves')));
    await tester.pumpAndSettle();
    expect(await namesIn(m1), isEmpty);
    expect(await namesIn(p1), ['Already there', 'Limits']);
    expect(
      find.text('Moved “Math – Limits” to Physics › Waves.'),
      findsOneWidget,
    );
    await stopApp(tester);
  });

  testWidgets('move with no other module explains why', (tester) async {
    await addHandout(handouts, m1, 'Limits');
    await openModule1(tester);
    await openMenu(tester, 'Limits', 'Move to module…');
    expect(find.text('Add another module first.'), findsOneWidget);
    expect(find.byType(SimpleDialog), findsNothing);
    await stopApp(tester);
  });

  testWidgets('details show original filename, location and dates', (
    tester,
  ) async {
    await addHandout(handouts, m1, 'Limits');
    await openModule1(tester);

    await openMenu(tester, 'Limits', 'Details');
    expect(find.text('02 Handout 01.pdf'), findsOneWidget);
    expect(find.text('Math › Module 1'), findsOneWidget);
    expect(find.text('Not known yet'), findsOneWidget); // no page count
    expect(find.text('Never'), findsOneWidget); // never opened
    await tester.tap(find.widgetWithText(TextButton, 'Close'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    await stopApp(tester);
  });

  testWidgets('drag handle reorders handouts and the order is saved', (
    tester,
  ) async {
    for (final n in ['A', 'B', 'C']) {
      await addHandout(handouts, m1, n);
    }
    await openModule1(tester);

    final handleOfA = find.descendant(
      of: find.ancestor(
        of: find.text('Math – A'),
        matching: find.byType(ListTile),
      ),
      matching: find.byIcon(Icons.drag_handle_rounded),
    );
    final gesture = await tester.startGesture(tester.getCenter(handleOfA));
    await tester.pump();
    for (var i = 0; i < 10; i++) {
      await gesture.moveBy(const Offset(0, 20));
      await tester.pump(const Duration(milliseconds: 16));
    }
    await gesture.up();
    await tester.pumpAndSettle();

    expect(await namesIn(m1), ['B', 'C', 'A']);
    await stopApp(tester);
  });

  group('file missing (SPEC §6)', () {
    late int id;

    setUp(() async {
      await addHandout(handouts, m1, 'Fine', stored: 'fine.pdf');
      id = await addHandout(handouts, m1, 'Gone', stored: 'gone.pdf');
      storage.missing.add('gone.pdf');
    });

    Future<void> tapMissingRow(WidgetTester tester) async {
      await tester.tap(find.text('Math – Gone'));
      await tester.pumpAndSettle();
      expect(find.text('Replace file'), findsOneWidget);
      expect(find.text('Remove'), findsOneWidget);
    }

    testWidgets('only the missing row is flagged', (tester) async {
      await openModule1(tester);
      expect(find.text('File missing · tap to fix'), findsOneWidget);
      final goneRow = find.ancestor(
        of: find.text('Math – Gone'),
        matching: find.byType(ListTile),
      );
      expect(
        find.descendant(
          of: goneRow,
          matching: find.text('File missing · tap to fix'),
        ),
        findsOneWidget,
      );
      await stopApp(tester);
    });

    testWidgets('Replace file: picks a PDF, keeps the handout, label clears', (
      tester,
    ) async {
      await openModule1(tester);
      await tapMissingRow(tester);
      await tester.tap(find.text('Replace file'));
      await tester.pumpAndSettle();

      expect(service.replaced, [(id, 'Limits.pdf')]);
      expect(find.text('Replaced the file of “Math – Gone”.'), findsOneWidget);
      expect(find.text('File missing · tap to fix'), findsNothing);
      expect(await namesIn(m1), ['Fine', 'Gone']); // same name and place
      await stopApp(tester);
    });

    testWidgets('Replace file with a bad PDF: says so, nothing changes', (
      tester,
    ) async {
      service.result = const ReplaceResult(problem: ImportProblem.notPdf);
      await openModule1(tester);
      await tapMissingRow(tester);
      await tester.tap(find.text('Replace file'));
      await tester.pumpAndSettle();

      expect(
        find.text(
          'Limits.pdf isn’t a readable PDF. “Math – Gone” wasn’t changed.',
        ),
        findsOneWidget,
      );
      expect((await handouts.getById(id))!.storedFilename, 'gone.pdf');
      expect(find.text('File missing · tap to fix'), findsOneWidget);
      await stopApp(tester);
    });

    testWidgets('Replace file, unexpected error: says so, nothing changes', (
      tester,
    ) async {
      service.throws = true;
      await openModule1(tester);
      await tapMissingRow(tester);
      await tester.tap(find.text('Replace file'));
      await tester.pumpAndSettle();
      expect(
        find.text('Couldn’t replace the file of “Math – Gone”.'),
        findsOneWidget,
      );
      expect(find.text('Replacing file…'), findsNothing); // spinner closed
      expect((await handouts.getById(id))!.storedFilename, 'gone.pdf');
      await stopApp(tester);
    });

    testWidgets('Replace file, picker cancelled: nothing happens', (
      tester,
    ) async {
      pickedForReplace = null;
      await openModule1(tester);
      await tapMissingRow(tester);
      await tester.tap(find.text('Replace file'));
      await tester.pumpAndSettle();
      expect(service.replaced, isEmpty);
      await stopApp(tester);
    });

    testWidgets('Remove still asks to confirm (rule 6)', (tester) async {
      await openModule1(tester);
      await tapMissingRow(tester);
      await tester.tap(find.text('Remove'));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Removes “Math – Gone” from SHELMS. Your original download is not affected.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(TextButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(await namesIn(m1), ['Fine']);
      expect(storage.deleted, ['gone.pdf']);
      await stopApp(tester);
    });
  });

  testWidgets('a failed save says so instead of failing silently', (
    tester,
  ) async {
    final id = await addHandout(handouts, m1, 'Limits');
    await openModule1(tester);

    await openMenu(tester, 'Limits', 'Rename');
    // The handout disappears while the dialog is open, so the save fails.
    await handouts.delete(id);
    await tester.enterText(find.byType(TextField), 'New name');
    await tester.tap(find.widgetWithText(TextButton, 'Save'));
    await tester.pumpAndSettle();

    expect(find.text('Couldn’t rename “Math – Limits”.'), findsOneWidget);
    await stopApp(tester);
  });
}
