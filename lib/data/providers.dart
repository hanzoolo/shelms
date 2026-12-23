import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';

import '../services/import_service.dart';
import '../services/pdf_pages.dart';
import '../services/subject_image.dart';
import '../services/storage_service.dart';
import 'database.dart';
import 'repositories/handout_repo.dart';
import 'repositories/module_repo.dart';
import 'repositories/settings_repo.dart';
import 'repositories/subject_repo.dart';

/// One database for the whole app. Tests override this with an in-memory
/// database: `databaseProvider.overrideWithValue(AppDatabase(NativeDatabase.memory()))`.
final databaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(db.close);
  return db;
});

final storageServiceProvider = Provider(
  (ref) => StorageService(getApplicationSupportDirectory),
);

// The UI reads these repos; it never touches the database directly.
final subjectRepoProvider = Provider(
  (ref) => SubjectRepo(ref.watch(databaseProvider)),
);
final moduleRepoProvider = Provider(
  (ref) => ModuleRepo(ref.watch(databaseProvider)),
);
final handoutRepoProvider = Provider(
  (ref) => HandoutRepo(ref.watch(databaseProvider)),
);

// Live lists for the screens. They wrap the repos' drift `watch` streams, so
// any change (add, rename, reorder, move, delete) redraws the list.
// `autoDispose` stops the query when no screen shows it any more;
// `family` gives one list per parent id.
final subjectsProvider = StreamProvider.autoDispose<List<Subject>>(
  (ref) => ref.watch(subjectRepoProvider).watchAll(),
);

final modulesProvider = StreamProvider.autoDispose.family<List<Module>, int>(
  (ref, subjectId) => ref.watch(moduleRepoProvider).watchForSubject(subjectId),
);

/// "2 modules · 5 handouts" per subject id (D29).
final subjectCountsProvider =
    StreamProvider.autoDispose<Map<int, ({int modules, int handouts})>>(
      (ref) => ref.watch(subjectRepoProvider).watchContentCounts(),
    );

/// "3 handouts" per module id, for one subject's modules (D29).
final moduleHandoutCountsProvider = StreamProvider.autoDispose
    .family<Map<int, int>, int>(
      (ref, subjectId) =>
          ref.watch(moduleRepoProvider).watchHandoutCounts(subjectId),
    );

final handoutsProvider = StreamProvider.autoDispose.family<List<Handout>, int>(
  (ref, moduleId) => ref.watch(handoutRepoProvider).watchForModule(moduleId),
);

final importServiceProvider = Provider(
  (ref) => ImportService(
    handouts: ref.watch(handoutRepoProvider),
    storage: ref.watch(storageServiceProvider),
    countPages: countPdfPages,
    clearPickerCache: FilePicker.clearTemporaryFiles,
  ),
);

/// Opens the system file picker for PDFs (multi-select). Returns an empty
/// list if the student cancels. A provider so widget tests can swap in a
/// fake picker.
final pickPdfsProvider = Provider<Future<List<PickedPdf>> Function()>(
  (ref) => () async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    // On Android the picker copies each file into the app cache and gives
    // that copy's path (SPEC §5 step 1: treat it as temporary).
    return [for (final f in files) PickedPdf(name: f.name, path: f.path)];
  },
);

/// Opens the system file picker for one PDF ("Replace file"). Returns null if
/// the student cancels. A provider so widget tests can swap in a fake.
final pickOnePdfProvider = Provider<Future<PickedPdf?> Function()>(
  (ref) => () async {
    final f = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['pdf'],
    );
    return f == null ? null : PickedPdf(name: f.name, path: f.path);
  },
);

/// Ids of a module's handouts whose file is gone, shown as "File missing"
/// (SPEC §6). Re-checked whenever the module's handout list changes, e.g.
/// after "Replace file". Missing rows are only flagged, never deleted.
final missingHandoutsProvider = FutureProvider.autoDispose
    .family<Set<int>, int>((ref, moduleId) async {
      final handouts = await ref.watch(handoutsProvider(moduleId).future);
      final storage = ref.watch(storageServiceProvider);
      final missing = <int>{};
      for (final h in handouts) {
        try {
          if (await storage.existingHandoutFile(h.storedFilename) == null) {
            missing.add(h.id);
          }
        } catch (_) {
          missing.add(h.id); // can't even check → can't open it either
        }
      }
      return missing;
    });

/// Live search results for one query (SPEC §3 Search, D11).
final searchResultsProvider = StreamProvider.autoDispose
    .family<List<SearchHit>, String>(
      (ref, query) => ref.watch(handoutRepoProvider).watchSearch(query),
    );

// --- Settings (D26) ---------------------------------------------------------

final settingsRepoProvider = Provider(
  (ref) => SettingsRepo(ref.watch(databaseProvider)),
);

/// Settings as loaded in `main` before the first frame, so the app opens
/// straight in the saved light/dark mode and text size (no flash).
/// Tests leave it at the defaults.
final initialSettingsProvider = Provider<AppSettingsData>(
  (ref) => AppSettingsData.defaults,
);

/// Live settings: the app redraws as soon as one changes.
final settingsProvider = StreamProvider<AppSettingsData>(
  (ref) => ref.watch(settingsRepoProvider).watch(),
);

// --- Subject display images (D27) ------------------------------------------

final subjectImageServiceProvider = Provider(
  (ref) => SubjectImageService(
    storage: ref.watch(storageServiceProvider),
    clearPickerCache: FilePicker.clearTemporaryFiles,
  ),
);

/// Where subject photos live; the badge needs the folder to show one.
final subjectImagesDirProvider = FutureProvider(
  (ref) => ref.watch(storageServiceProvider).subjectImagesDir(),
);

/// Opens the system picker for one picture. Returns its (temporary) path,
/// or null if cancelled. A provider so widget tests can use a fake.
final pickImageProvider = Provider<Future<String?> Function()>(
  (ref) => () async {
    final f = await FilePicker.pickFile(type: FileType.image);
    if (f == null) return null; // cancelled
    // Picked, but no readable copy (e.g. a cloud photo that didn't
    // download): an error, so the editor says so instead of doing nothing.
    return f.path ??
        (throw const FileSystemException('Picked photo has no path'));
  },
);
