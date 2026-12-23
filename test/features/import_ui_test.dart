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
import 'package:shelms/services/import_service.dart';
import 'package:shelms/services/storage_service.dart';

import '../data/test_db.dart';

/// Returns canned check results and records what the screen asked to import.
/// (Real file IO doesn't run under widget tests' fake clock; the real
/// pipeline is covered in test/services/import_service_test.dart.)
class FakeImportService extends ImportService {
  FakeImportService(HandoutRepo handouts, this.candidates)
    : super(
        handouts: handouts,
        storage: StorageService(() async => Directory.systemTemp),
        countPages: (_) async => 1,
        clearPickerCache: () async {},
      );

  final List<ImportCandidate> candidates;
  List<ImportChoice>? committed;
  int discards = 0;

  @override
  Future<List<ImportCandidate>> checkAll(
    List<PickedPdf> files, {
    void Function(int done, int total)? onProgress,
  }) async => candidates;

  @override
  Future<ImportSummary> commit(
    int moduleId,
    List<ImportChoice> choices, {
    void Function(int done, int total)? onProgress,
  }) async {
    committed = choices;
    return ImportSummary()
      ..imported = choices.where((c) => c.import).length
      ..skippedDuplicates = choices
          .where((c) => !c.import && c.candidate.problem == null)
          .length
      ..failed.addAll([
        for (final c in choices)
          if (c.candidate.problem != null)
            (c.candidate.file.name, c.candidate.problem!),
      ]);
  }

  @override
  Future<void> discardPickedFiles() async => discards++;
}

ImportCandidate ok(String name, {ExistingHandout? existing}) => ImportCandidate(
  file: PickedPdf(name: name, path: '/cache/$name'),
  sizeBytes: 2 * 1024 * 1024,
  pageCount: 12,
  sha256: 'h-$name',
  alreadyImportedAs: existing,
);

void main() {
  late AppDatabase db;
  late FakeImportService service;
  late int pickerCalls;
  List<PickedPdf> pickerResult = [];

  setUp(() async {
    db = openTestDb();
    final subject = await SubjectRepo(db).create('Math');
    await ModuleRepo(db).create(subject, 'Module 1');
    pickerCalls = 0;
    pickerResult = [const PickedPdf(name: 'any.pdf', path: '/cache/any.pdf')];
  });
  tearDown(() => db.close());

  Future<void> openModule(
    WidgetTester tester,
    List<ImportCandidate> candidates,
  ) async {
    service = FakeImportService(HandoutRepo(db), candidates);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          importServiceProvider.overrideWithValue(service),
          pickPdfsProvider.overrideWithValue(() async {
            pickerCalls++;
            return pickerResult;
          }),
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

  testWidgets('cancelled picker does nothing', (tester) async {
    pickerResult = [];
    await openModule(tester, []);
    await tester.tap(find.text('Import handouts'));
    await tester.pumpAndSettle();
    expect(pickerCalls, 1);
    expect(find.text('Import handouts'), findsOneWidget); // still on list
    await stopApp(tester);
  });

  testWidgets('review: the subject part "Math – " is locked (D30); the '
      'student types the rest or leaves it blank; summary shown', (
    tester,
  ) async {
    await openModule(tester, [
      ok('02 Handout 01.pdf'),
      ok('02 Handout 02.pdf'),
    ]);
    await tester.tap(find.text('Import handouts'));
    await tester.pumpAndSettle();

    expect(find.text('Import handouts'), findsOneWidget); // app bar title
    // The subject part is shown as a prefix, not as editable text: the
    // fields themselves start empty.
    expect(find.text('Math – '), findsNWidgets(2));
    final fields = find.byType(EditableText);
    for (var i = 0; i < 2; i++) {
      expect(tester.widget<EditableText>(fields.at(i)).controller.text, '');
    }
    // Number and unit are joined by a no-break space (no wrap between them).
    expect(
      find.text('02 Handout 01.pdf · 12\u00A0pages · 2.0\u00A0MB'),
      findsOneWidget,
    );
    expect(find.widgetWithText(FilledButton, 'Import 2'), findsOneWidget);

    // First: the student types their part. Second: left blank.
    await tester.enterText(find.byType(TextField).first, ' Limits intro ');
    await tester.tap(find.widgetWithText(FilledButton, 'Import 2'));
    await tester.pumpAndSettle();

    final choices = service.committed!;
    // Only the own part is saved; shown as "Math – Limits intro" and "Math".
    expect(choices.map((c) => c.ownName), ['Limits intro', '']);
    expect(choices.every((c) => c.import), isTrue);
    expect(find.text('Imported 2.'), findsOneWidget); // back on the list
    expect(service.discards, 0); // commit clears the cache itself
    await stopApp(tester);
  });

  testWidgets('keyboard ✓ moves to the next name, skipping skipped '
      'duplicates; clear opens the keyboard', (tester) async {
    await openModule(tester, [
      ok('a.pdf'),
      ok(
        'dup.pdf',
        existing: (displayName: 'x', subjectName: 'Math', moduleName: 'M'),
      ),
      ok('c.pdf'),
    ]);
    await tester.tap(find.text('Import handouts'));
    await tester.pumpAndSettle();

    // All names start empty, so fields are found by position:
    // 0 = a.pdf, 1 = dup.pdf (skipped), 2 = c.pdf.
    EditableText field(int i) =>
        tester.widget<EditableText>(find.byType(EditableText).at(i));

    await tester.tap(find.byType(TextField).first);
    await tester.pumpAndSettle();
    expect(field(0).textInputAction, TextInputAction.next);
    expect(field(2).textInputAction, TextInputAction.done);

    await tester.testTextInput.receiveAction(TextInputAction.next);
    await tester.pumpAndSettle();
    expect(field(2).focusNode.hasFocus, isTrue); // dup.pdf was skipped

    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(field(2).focusNode.hasFocus, isFalse); // keyboard closed

    // ✕ on the first field clears the student's part (not the locked
    // subject part) and puts the cursor there. Blank is fine (D30).
    await tester.enterText(find.byType(TextField).first, 'Limits');
    await tester.tap(find.byTooltip('Clear name').first);
    await tester.pumpAndSettle();
    expect(find.text('Math – '), findsNWidgets(3));
    final cleared = tester.widget<EditableText>(
      find.byType(EditableText).first,
    );
    expect(cleared.controller.text, isEmpty);
    expect(cleared.focusNode.hasFocus, isTrue);
    await stopApp(tester);
  });

  testWidgets('a blank name can be imported: it is then just "Math" (D30)', (
    tester,
  ) async {
    await openModule(tester, [ok('a.pdf')]);
    await tester.tap(find.text('Import handouts'));
    await tester.pumpAndSettle();
    expect(find.textContaining('can’t be empty'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Import 1'));
    await tester.pumpAndSettle();
    expect(service.committed!.single.ownName, '');
    await stopApp(tester);
  });

  testWidgets('duplicate defaults to Skip and says where it is; switch '
      'imports it anyway', (tester) async {
    await openModule(tester, [
      ok('new.pdf'),
      ok(
        'dup.pdf',
        existing: (
          displayName: 'Limits',
          subjectName: 'Math',
          moduleName: 'Module 2',
        ),
      ),
    ]);
    await tester.tap(find.text('Import handouts'));
    await tester.pumpAndSettle();

    expect(
      find.text('Already in SHELMS as “Limits” (Math › Module 2).'),
      findsOneWidget,
    );
    expect(find.text('Will be skipped'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Import 1'), findsOneWidget);

    await tester.tap(find.text('Import anyway'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(FilledButton, 'Import 2'), findsOneWidget);
    await tester.tap(find.text('Import anyway')); // back to Skip
    await tester.pumpAndSettle();

    await tester.tap(find.widgetWithText(FilledButton, 'Import 1'));
    await tester.pumpAndSettle();
    expect(service.committed!.map((c) => c.import), [true, false]);
    expect(find.text('Imported 1, skipped 1 duplicate.'), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets('rejected file shows why; only rejected → nothing to import', (
    tester,
  ) async {
    await openModule(tester, [
      ImportCandidate(
        file: const PickedPdf(name: 'notes.docx', path: '/cache/notes.docx'),
        problem: ImportProblem.notPdf,
      ),
    ]);
    await tester.tap(find.text('Import handouts'));
    await tester.pumpAndSettle();
    expect(
      find.text('This file isn’t a readable PDF. It won’t be imported.'),
      findsOneWidget,
    );
    final button = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(button.onPressed, isNull);
    expect(find.text('Nothing to import'), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets(
    'backing out of review clears the picker cache, imports nothing',
    (tester) async {
      await openModule(tester, [ok('a.pdf')]);
      await tester.tap(find.text('Import handouts'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(service.committed, isNull);
      expect(service.discards, 1);
      expect(find.text('No handouts yet'), findsOneWidget);
      await stopApp(tester);
    },
  );
}
