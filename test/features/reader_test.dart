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
import 'package:shelms/features/reader/reader_screen.dart';
import 'package:shelms/services/storage_service.dart';

import '../data/test_db.dart';

/// Every handout file is "missing". (The real PDF viewer needs native PDFium,
/// so rendering itself is checked on a phone, not here.)
class MissingFilesStorage extends StorageService {
  MissingFilesStorage() : super(() async => Directory.systemTemp);

  @override
  Future<File?> existingHandoutFile(String storedFilename) async => null;
}

void main() {
  group('initialPage', () {
    test('first open starts at page 1', () {
      expect(initialPage(lastPage: null, pageCount: 10), 1);
    });
    test('reopens at the last page read', () {
      expect(initialPage(lastPage: 7, pageCount: 10), 7);
    });
    test('stays inside the document', () {
      expect(initialPage(lastPage: 15, pageCount: 10), 10);
      expect(initialPage(lastPage: 0, pageCount: 10), 1);
      expect(initialPage(lastPage: 4, pageCount: null), 4);
    });
  });

  group('reader error screens', () {
    late AppDatabase db;
    late HandoutRepo handouts;
    late int handoutId;

    setUp(() async {
      db = openTestDb();
      handouts = HandoutRepo(db);
      final s = await SubjectRepo(db).create('Math');
      final m = await ModuleRepo(db).create(s, 'Module 1');
      handoutId = await addHandout(handouts, m, 'Limits intro');
    });
    tearDown(() => db.close());

    Future<void> openHandout(WidgetTester tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            storageServiceProvider.overrideWithValue(MissingFilesStorage()),
          ],
          child: const ShelmsApp(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Math'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Module 1'));
      await tester.pumpAndSettle();
      // The list would offer Replace/Remove instead of opening a missing
      // file, so open the reader directly, as if the file vanished after
      // the list checked it.
      final context = tester.element(find.text('Math – Limits intro'));
      Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => ReaderScreen(handoutId: handoutId)),
      );
      await tester.pumpAndSettle();
    }

    Future<void> stopApp(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await tester.pumpAndSettle();
    }

    testWidgets('missing file: says so, Back returns, row is kept (rule 6)', (
      tester,
    ) async {
      await openHandout(tester);

      expect(find.text('File missing'), findsOneWidget);
      expect(find.text('Math – Limits intro'), findsOneWidget); // title
      // A missing file is not "opened": no timestamp is recorded.
      expect((await handouts.getById(handoutId))!.lastOpenedAt, isNull);

      await tester.tap(find.widgetWithText(FilledButton, 'Back'));
      await tester.pumpAndSettle();
      expect(find.text('File missing'), findsNothing);
      expect(
        find.text('Math – Limits intro'),
        findsOneWidget,
      ); // back on the list
      expect(await handouts.getById(handoutId), isNotNull); // never deleted
      await stopApp(tester);
    });

    testWidgets('handout deleted meanwhile: "not found" with Back', (
      tester,
    ) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [databaseProvider.overrideWithValue(db)],
          child: const MaterialApp(home: ReaderScreen(handoutId: 999)),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Handout not found'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Back'), findsOneWidget);
      await stopApp(tester);
    });
  });
}
