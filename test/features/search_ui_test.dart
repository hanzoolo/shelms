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

/// Every handout file is missing, so tapping a result shows the fix-it
/// sheet instead of the real PDF viewer (which needs native PDFium).
class MissingFilesStorage extends StorageService {
  MissingFilesStorage() : super(() async => Directory.systemTemp);

  @override
  Future<File?> existingHandoutFile(String storedFilename) async => null;

  // Real file IO never completes under widget tests' fake clock.
  @override
  Future<int> deleteHandoutFiles(Iterable<String> storedFilenames) async => 0;
}

void main() {
  late AppDatabase db;

  setUp(() async {
    db = openTestDb();
    final handouts = HandoutRepo(db);
    final math = await SubjectRepo(db).create('Math');
    final physics = await SubjectRepo(db).create('Physics');
    final m1 = await ModuleRepo(db).create(math, 'Module 1');
    final p1 = await ModuleRepo(db).create(physics, 'Waves');
    await handouts.insert(
      moduleId: m1,
      ownName: 'Limits intro',
      originalFilename: '02 Handout 01.pdf',
      storedFilename: 'a.pdf',
      sha256: 'a',
      sizeBytes: 1,
    );
    await handouts.insert(
      moduleId: p1,
      ownName: 'Wave basics',
      originalFilename: '02 Handout 07.pdf',
      storedFilename: 'b.pdf',
      sha256: 'b',
      sizeBytes: 1,
    );
  });
  tearDown(() => db.close());

  Future<void> openSearch(WidgetTester tester) async {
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
    await tester.tap(find.byTooltip('Search handouts'));
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pumpAndSettle();
  }

  Future<void> stopApp(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
  }

  testWidgets('search icon on home opens search with a hint', (tester) async {
    await openSearch(tester);
    expect(find.text('Search all handouts'), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets('finds by name and shows Subject › Module', (tester) async {
    await openSearch(tester);
    await type(tester, 'limits');
    expect(find.text('Math – Limits intro'), findsOneWidget);
    expect(find.text('Math › Module 1'), findsOneWidget);
    expect(find.text('Physics – Wave basics'), findsNothing);
    await stopApp(tester);
  });

  testWidgets('finds by original filename and shows that filename', (
    tester,
  ) async {
    await openSearch(tester);
    await type(tester, 'handout 07');
    expect(find.text('Physics – Wave basics'), findsOneWidget);
    expect(find.text('Physics › Waves\n02 Handout 07.pdf'), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets('a query matching both lists both, in subject order', (
    tester,
  ) async {
    await openSearch(tester);
    await type(tester, '02 handout');
    final yLimits = tester.getCenter(find.text('Math – Limits intro')).dy;
    final yWaves = tester.getCenter(find.text('Physics – Wave basics')).dy;
    expect(yLimits < yWaves, isTrue); // Math comes before Physics
    await stopApp(tester);
  });

  testWidgets('no match says so; clear goes back to the hint', (tester) async {
    await openSearch(tester);
    await type(tester, 'chemistry');
    expect(find.text('No handouts match “chemistry”'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(find.text('Search all handouts'), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets('tapping a result with a missing file offers Replace/Remove', (
    tester,
  ) async {
    await openSearch(tester);
    await type(tester, 'limits');
    await tester.tap(find.text('Math – Limits intro'));
    await tester.pumpAndSettle();
    expect(find.text('Replace file'), findsOneWidget);
    expect(find.text('Remove'), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets('results update live: deleting from search removes the row', (
    tester,
  ) async {
    await openSearch(tester);
    await type(tester, 'limits');
    await tester.tap(find.text('Math – Limits intro'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Remove'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(TextButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No handouts match “limits”'), findsOneWidget);
    expect(find.text('Deleted “Math – Limits intro”.'), findsOneWidget);
    await stopApp(tester);
  });

  testWidgets('results stay on screen while the next letter is typed', (
    tester,
  ) async {
    await openSearch(tester);
    await type(tester, 'li');
    await tester.enterText(find.byType(TextField), 'lim');
    // The very next frame, before the new query has answered.
    await tester.pump();
    expect(find.text('Math – Limits intro'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(find.text('Math – Limits intro'), findsOneWidget);
    await stopApp(tester);
  });
}
