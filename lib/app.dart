import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'data/providers.dart';
import 'data/repositories/settings_repo.dart';
import 'features/subjects/subjects_screen.dart';
import 'theme.dart';

/// Root widget: theme and the first screen. Navigation is a plain push
/// stack (SPEC §7): Subjects → Modules → Handouts.
///
/// Light/dark mode, accent colour and text size come from Settings (D26)
/// and apply live.
class ShelmsApp extends ConsumerWidget {
  const ShelmsApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AppSettingsData settings =
        ref.watch(settingsProvider).value ?? ref.watch(initialSettingsProvider);
    return MaterialApp(
      title: 'SHELMS',
      theme: buildTheme(Brightness.light, accent: settings.accent),
      darkTheme: buildTheme(Brightness.dark, accent: settings.accent),
      themeMode: settings.themeMode,
      scrollBehavior: const AppScrollBehavior(),
      debugShowCheckedModeBanner: false,
      // Text size: the phone's own font-size setting, times the app's.
      builder: (context, child) {
        final media = MediaQuery.of(context);
        return MediaQuery(
          data: media.copyWith(
            textScaler: ScaledTextScaler(media.textScaler, settings.textScale),
          ),
          child: child!,
        );
      },
      home: const SubjectsScreen(),
    );
  }
}

/// Multiplies the phone's text scaling by the app's text-size setting.
/// (Keeps Android's own non-linear scaling for very large system fonts.)
class ScaledTextScaler extends TextScaler {
  const ScaledTextScaler(this.base, this.factor);
  final TextScaler base;
  final double factor;

  @override
  double scale(double fontSize) => base.scale(fontSize) * factor;

  @override
  // ignore: deprecated_member_use
  double get textScaleFactor => base.textScaleFactor * factor;

  @override
  bool operator ==(Object other) =>
      other is ScaledTextScaler && other.base == base && other.factor == factor;

  @override
  int get hashCode => Object.hash(base, factor);
}
