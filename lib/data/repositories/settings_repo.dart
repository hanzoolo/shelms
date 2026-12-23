import 'package:drift/drift.dart';
import 'package:flutter/foundation.dart' show immutable;
import 'package:flutter/material.dart' show ThemeMode;

import '../database.dart';

/// The student's settings (D26). Plain values, so the UI never sees drift.
@immutable
class AppSettingsData {
  const AppSettingsData({
    required this.themeMode,
    required this.accent,
    required this.textScale,
  });

  final ThemeMode themeMode;

  /// Accent colour key (see `AppColors.accents`).
  final String accent;

  /// Text size multiplier, one of [textScales].
  final double textScale;

  static const defaults = AppSettingsData(
    themeMode: ThemeMode.system,
    accent: 'blue',
    textScale: 1.0,
  );

  /// The steps of the text size slider: Small, Default, Large, Extra large.
  static const textScales = [0.9, 1.0, 1.15, 1.3];

  AppSettingsData copyWith({
    ThemeMode? themeMode,
    String? accent,
    double? textScale,
  }) => AppSettingsData(
    themeMode: themeMode ?? this.themeMode,
    accent: accent ?? this.accent,
    textScale: textScale ?? this.textScale,
  );

  @override
  bool operator ==(Object other) =>
      other is AppSettingsData &&
      other.themeMode == themeMode &&
      other.accent == accent &&
      other.textScale == textScale;

  @override
  int get hashCode => Object.hash(themeMode, accent, textScale);
}

/// Reads and saves the one settings row (id 1). If it doesn't exist yet,
/// the defaults apply.
class SettingsRepo {
  SettingsRepo(this._db);
  final AppDatabase _db;

  static const _id = 1;

  SimpleSelectStatement<$AppSettingsTable, SettingsRow> _row() =>
      _db.select(_db.appSettings)..where((s) => s.id.equals(_id));

  Future<AppSettingsData> get() async =>
      _toData(await _row().getSingleOrNull());

  /// Emits again whenever the settings change.
  Stream<AppSettingsData> watch() => _row().watchSingleOrNull().map(_toData);

  Future<void> save(AppSettingsData s) => _db
      .into(_db.appSettings)
      .insertOnConflictUpdate(
        AppSettingsCompanion.insert(
          id: const Value(_id),
          themeMode: Value(s.themeMode.name),
          accent: Value(s.accent),
          textScale: Value(s.textScale),
        ),
      );

  static AppSettingsData _toData(SettingsRow? row) {
    if (row == null) return AppSettingsData.defaults;
    return AppSettingsData(
      // Unknown values (e.g. from a newer version) fall back to defaults.
      themeMode:
          ThemeMode.values.where((m) => m.name == row.themeMode).firstOrNull ??
          ThemeMode.system,
      accent: row.accent,
      textScale: row.textScale,
    );
  }
}
