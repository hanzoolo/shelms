import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/app.dart';
import 'package:shelms/data/database.dart';
import 'package:shelms/data/providers.dart';
import 'package:shelms/data/repositories/settings_repo.dart';
import 'package:shelms/data/repositories/subject_repo.dart';
import 'package:shelms/features/settings/settings_screen.dart';
import 'package:shelms/services/storage_service.dart';
import 'package:shelms/services/subject_image.dart';

import '../data/test_db.dart';

/// No disk access (it doesn't run under the fake clock); records deletes.
class FakeStorage extends StorageService {
  FakeStorage() : super(() async => Directory('/fake'));
  final deletedHandouts = <String>[];
  final deletedImages = <String>[];

  @override
  Future<Directory> subjectImagesDir() async => Directory('/fake/images');

  @override
  Future<int> deleteHandoutFiles(Iterable<String> names) async {
    deletedHandouts.addAll(names);
    return 0;
  }

  @override
  Future<int> deleteSubjectImages(Iterable<String?> names) async {
    deletedImages.addAll(names.whereType<String>());
    return 0;
  }
}

/// "Imports" photos by handing out new names; [fail] simulates a non-image.
class FakeImages extends SubjectImageService {
  FakeImages(FakeStorage storage)
    : super(
        storage: storage,
        clearPickerCache: () async {},
        shrink: (_) async => Uint8List(0),
      );
  var _n = 0;
  bool fail = false;
  final deleted = <String>[];

  @override
  Future<String> importPhoto(String sourcePath) async {
    if (fail) throw NotAnImage();
    return 'new-${++_n}.png';
  }

  @override
  Future<void> delete(Iterable<String?> filenames) async =>
      deleted.addAll(filenames.whereType<String>());
}

/// A subject repo whose save waits until [gate] is completed, to act in
/// the middle of a save.
class SlowSaveRepo extends SubjectRepo {
  SlowSaveRepo(super.db);
  final gate = Completer<void>();

  @override
  Future<String?> updateLook(
    int id, {
    required String name,
    required String? icon,
    required String? color,
    required String? imageFilename,
  }) async {
    await gate.future;
    return super.updateLook(
      id,
      name: name,
      icon: icon,
      color: color,
      imageFilename: imageFilename,
    );
  }
}

void main() {
  late AppDatabase db;
  late SubjectRepo subjects;
  late FakeStorage storage;
  late FakeImages images;
  String? pickedImage;

  setUp(() {
    db = openTestDb();
    subjects = SubjectRepo(db);
    storage = FakeStorage();
    images = FakeImages(storage);
    pickedImage = '/picked/cat.jpg';
  });
  tearDown(() => db.close());

  Future<void> startApp(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          storageServiceProvider.overrideWithValue(storage),
          subjectImageServiceProvider.overrideWithValue(images),
          pickImageProvider.overrideWithValue(() async => pickedImage),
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

  /// Scrolls [f] to the middle of the screen, then taps it. (The top edge
  /// is under the glass navigation bar, which would catch the tap.)
  Future<void> tap(WidgetTester tester, Finder f) async {
    final element = tester.element(f);
    if (Scrollable.maybeOf(element) != null) {
      await Scrollable.ensureVisible(element, alignment: 0.5);
    }
    await tester.pumpAndSettle();
    await tester.tap(f);
    await tester.pumpAndSettle();
  }

  Future<void> openEdit(WidgetTester tester, String row) async {
    await tap(
      tester,
      find.descendant(
        of: find.ancestor(of: find.text(row), matching: find.byType(ListTile)),
        matching: find.byIcon(Icons.more_horiz_rounded),
      ),
    );
    await tap(tester, find.text('Edit'));
  }

  Future<Subject> only() async => (await subjects.getAll()).single;

  group('subject editor (D27)', () {
    testWidgets('new subject with a chosen icon and colour', (tester) async {
      await startApp(tester);
      await tap(tester, find.text('Subject'));
      expect(find.text('New subject'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Calculus');
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Calculate'));
      await tap(tester, find.byTooltip('Orange'));
      await tap(tester, find.widgetWithText(TextButton, 'Add'));

      final s = await only();
      expect(
        (s.name, s.icon, s.color, s.imageFilename),
        ('Calculus', 'calculate', 'orange', null),
      );
      expect(find.text('Calculus'), findsOneWidget); // back on the list
      await stopApp(tester);
    });

    testWidgets('Edit changes name and colour together', (tester) async {
      await subjects.create('Mth', icon: 'book', color: 'blue');
      await startApp(tester);
      await openEdit(tester, 'Mth');
      expect(find.text('Edit subject'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'Math');
      await tester.pumpAndSettle();
      await tap(tester, find.byTooltip('Teal'));
      await tap(tester, find.widgetWithText(TextButton, 'Save'));

      final s = await only();
      expect((s.name, s.color, s.icon), ('Math', 'teal', 'book'));
      await stopApp(tester);
    });

    testWidgets('Cancel discards changes and the photo picked meanwhile', (
      tester,
    ) async {
      await subjects.create('Math', imageFilename: 'old.png');
      await startApp(tester);
      await openEdit(tester, 'Math');
      await tap(tester, find.text('Change photo'));
      await tap(tester, find.byTooltip('Green'));
      await tap(tester, find.widgetWithText(TextButton, 'Cancel'));

      final s = await only();
      expect((s.imageFilename, s.color), ('old.png', null)); // unchanged
      expect(images.deleted, ['new-1.png']); // the unsaved copy only
      await stopApp(tester);
    });

    testWidgets('a new photo replaces the old one; old file deleted on save', (
      tester,
    ) async {
      await subjects.create('Math', imageFilename: 'old.png');
      await startApp(tester);
      await openEdit(tester, 'Math');
      await tap(tester, find.text('Change photo'));
      await tap(tester, find.text('Change photo')); // picks a second one
      expect(images.deleted, ['new-1.png']); // the first, dropped at once
      await tap(tester, find.widgetWithText(TextButton, 'Save'));

      expect((await only()).imageFilename, 'new-2.png');
      expect(images.deleted, ['new-1.png', 'old.png']);
      await stopApp(tester);
    });

    testWidgets('Remove photo goes back to the icon; file deleted on save', (
      tester,
    ) async {
      await subjects.create('Math', icon: 'science', imageFilename: 'old.png');
      await startApp(tester);
      await openEdit(tester, 'Math');
      await tap(tester, find.text('Remove photo'));
      expect(find.text('Choose photo'), findsOneWidget);
      await tap(tester, find.widgetWithText(TextButton, 'Save'));

      final s = await only();
      expect((s.imageFilename, s.icon), (null, 'science'));
      expect(images.deleted, ['old.png']);
      await stopApp(tester);
    });

    testWidgets('not a picture: says so, nothing changes', (tester) async {
      images.fail = true;
      await subjects.create('Math');
      await startApp(tester);
      await openEdit(tester, 'Math');
      await tap(tester, find.text('Choose photo'));
      expect(
        find.text('That file isn’t a picture SHELMS can use.'),
        findsOneWidget,
      );
      expect(find.text('Choose photo'), findsOneWidget);
      await stopApp(tester);
    });

    testWidgets('photo picker cancelled: nothing happens', (tester) async {
      pickedImage = null;
      await subjects.create('Math');
      await startApp(tester);
      await openEdit(tester, 'Math');
      await tap(tester, find.text('Choose photo'));
      expect(find.text('Choose photo'), findsOneWidget);
      expect(images.deleted, isEmpty);
      await stopApp(tester);
    });

    testWidgets('deleting a subject also deletes its photo', (tester) async {
      await subjects.create('Math', imageFilename: 'cover.png');
      await startApp(tester);
      await tap(
        tester,
        find.descendant(
          of: find.ancestor(
            of: find.text('Math'),
            matching: find.byType(ListTile),
          ),
          matching: find.byIcon(Icons.more_horiz_rounded),
        ),
      );
      await tap(tester, find.text('Delete'));
      await tap(tester, find.widgetWithText(TextButton, 'Delete'));
      expect(await subjects.getAll(), isEmpty);
      expect(storage.deletedImages, ['cover.png']);
      await stopApp(tester);
    });
  });

  group('editor while saving (review fixes)', () {
    testWidgets('Cancel and Back can’t close it mid-save; the new photo is '
        'kept and only the editor closes', (tester) async {
      final slow = SlowSaveRepo(db);
      await slow.create('Math');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            storageServiceProvider.overrideWithValue(storage),
            subjectRepoProvider.overrideWithValue(slow),
            subjectImageServiceProvider.overrideWithValue(images),
            pickImageProvider.overrideWithValue(() async => '/p.jpg'),
          ],
          child: const ShelmsApp(),
        ),
      );
      await tester.pumpAndSettle();
      await openEdit(tester, 'Math');
      await tap(tester, find.text('Choose photo'));

      await tester.tap(find.widgetWithText(TextButton, 'Save'));
      await tester.pump();
      // Mid-save: Cancel is off and the system Back gesture is blocked.
      final cancel = find.widgetWithText(TextButton, 'Cancel');
      expect(tester.widget<TextButton>(cancel).onPressed, isNull);
      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(find.text('Edit subject'), findsWidgets);

      slow.gate.complete();
      await tester.pumpAndSettle();
      expect((await slow.getAll()).single.imageFilename, 'new-1.png');
      expect(images.deleted, isEmpty); // the saved photo was not deleted
      // Only the editor closed: the subject list is still there.
      expect(find.text('Subjects'), findsOneWidget);
      expect(find.text('Math'), findsOneWidget);
      await stopApp(tester);
    });

    testWidgets('a photo the picker can’t hand over is reported', (
      tester,
    ) async {
      await subjects.create('Math');
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            databaseProvider.overrideWithValue(db),
            storageServiceProvider.overrideWithValue(storage),
            subjectImageServiceProvider.overrideWithValue(images),
            pickImageProvider.overrideWithValue(
              () async => throw const FileSystemException('no path'),
            ),
          ],
          child: const ShelmsApp(),
        ),
      );
      await tester.pumpAndSettle();
      await openEdit(tester, 'Math');
      await tap(tester, find.text('Choose photo'));
      expect(
        find.text('Couldn’t get a photo from the picker.'),
        findsOneWidget,
      );
      await stopApp(tester);
    });

    testWidgets('Cancel stays on one line at the largest text size', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await SettingsRepo(
        db,
      ).save(AppSettingsData.defaults.copyWith(textScale: 1.3));
      await subjects.create('Math');
      await startApp(tester);
      await openEdit(tester, 'Math');
      final cancel = tester.getSize(find.text('Cancel'));
      final save = tester.getSize(find.text('Save'));
      expect(cancel.height, save.height); // same single line, not wrapped
      await stopApp(tester);
    });
  });

  group('settings (D26)', () {
    Future<void> openSettings(WidgetTester tester) async {
      await startApp(tester);
      await tap(tester, find.byTooltip('Settings'));
      expect(find.text('Settings'), findsOneWidget);
    }

    Future<AppSettingsData> saved() => SettingsRepo(db).get();

    testWidgets('Dark is saved and applied to the whole app', (tester) async {
      await openSettings(tester);
      await tap(tester, find.text('Dark'));
      expect((await saved()).themeMode, ThemeMode.dark);
      final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
      expect(app.themeMode, ThemeMode.dark);
      expect(
        Theme.of(tester.element(find.byType(SettingsScreen))).brightness,
        Brightness.dark,
      );
      await stopApp(tester);
    });

    testWidgets('accent colour is saved and becomes the primary colour', (
      tester,
    ) async {
      await openSettings(tester);
      await tap(tester, find.byTooltip('Purple'));
      expect((await saved()).accent, 'purple');
      final primary = Theme.of(
        tester.element(find.byType(SettingsScreen)),
      ).colorScheme.primary;
      expect(primary, const Color(0xFFAF52DE)); // purple, light theme
      await stopApp(tester);
    });

    testWidgets('text size: buttons and slider save and scale the text', (
      tester,
    ) async {
      await openSettings(tester);
      await tap(tester, find.byTooltip('Larger text'));
      expect((await saved()).textScale, 1.15);
      await tap(tester, find.byTooltip('Larger text'));
      expect((await saved()).textScale, 1.3);
      expect(find.text('Extra large'), findsOneWidget);
      final scaler = MediaQuery.textScalerOf(
        tester.element(find.byType(SettingsScreen)),
      );
      expect(scaler.scale(10), closeTo(13, 0.001));

      // Drag the slider's thumb (it only reacts on the thumb, as on iOS)
      // from the right end all the way left.
      final rect = tester.getRect(find.byType(CupertinoSlider));
      await tester.dragFrom(
        Offset(rect.right - 20, rect.center.dy),
        Offset(-rect.width, 0),
      );
      await tester.pumpAndSettle();
      expect((await saved()).textScale, 0.9);
      expect(find.text('Small'), findsOneWidget);
      await stopApp(tester);
    });
  });
}
