import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path_provider/path_provider.dart';
import 'package:pdfrx/pdfrx.dart';

import 'app.dart';
import 'data/database.dart';
import 'data/providers.dart';
import 'data/repositories/settings_repo.dart';
import 'services/storage_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Draw behind the status and navigation bars (the glass look reaches the
  // screen edges); screens keep their content clear of them with padding.
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);

  // Import opens PDFs (to validate them) before any pdfrx widget exists,
  // so pdfrx must be set up explicitly (pdfrx README, "Initialization").
  await pdfrxFlutterInitialize();

  // Startup cleanup (SPEC §5): delete leftover .tmp files from an import
  // that was interrupted. Never deletes .pdf files or DB rows (D14).
  final storage = StorageService(getApplicationSupportDirectory);
  try {
    await storage.cleanupTmpFiles();
  } catch (_) {
    // Not worth blocking the app over; it runs again next launch.
  }
  // Known before the first frame, so a subject's photo shows straight away
  // instead of its icon flashing first.
  // If that fails, the badge just looks the folder up itself later.
  Directory? imagesDir;
  try {
    imagesDir = await storage.subjectImagesDir();
  } catch (_) {}

  // Open the database here (not lazily) so the saved settings are known
  // before the first frame: the app opens straight in the chosen light/dark
  // mode and text size, without a flash of the defaults.
  final db = AppDatabase();
  AppSettingsData settings;
  try {
    settings = await SettingsRepo(db).get();
  } catch (_) {
    settings = AppSettingsData.defaults; // screens show their own errors
  }

  // ProviderScope holds every Riverpod provider's state for the whole app.
  runApp(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        initialSettingsProvider.overrideWithValue(settings),
        if (imagesDir != null)
          subjectImagesDirProvider.overrideWith((ref) => imagesDir!),
      ],
      child: const ShelmsApp(),
    ),
  );
}
