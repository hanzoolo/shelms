import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

// The app's look: an iOS-inspired "liquid glass" style — translucent,
// softly lit panels over a calm colour background, large titles, rounded
// shapes, no Android ripples. Everything here is plain Flutter (no extra
// packages). Glass widgets themselves live in widgets/glass.dart.

/// iOS-style system colours (light, dark).
class AppColors {
  static const blue = (Color(0xFF007AFF), Color(0xFF0A84FF));
  static const red = (Color(0xFFFF3B30), Color(0xFFFF453A));
  static const green = (Color(0xFF34C759), Color(0xFF30D158));
  static const orange = (Color(0xFFFF9500), Color(0xFFFF9F0A));

  /// Named colours for subjects (D27). The student picks one in the
  /// subject editor; a subject's modules and handouts share it.
  /// Order matters: subjects that never picked a colour get one by id from
  /// the first seven (the original palette, so their colour never changes).
  static const subjectColors = <String, (Color, Color)>{
    'blue': (Color(0xFF007AFF), Color(0xFF0A84FF)),
    'purple': (Color(0xFFAF52DE), Color(0xFFBF5AF2)),
    'orange': (Color(0xFFFF9500), Color(0xFFFF9F0A)),
    'teal': (Color(0xFF30B0C7), Color(0xFF40C8E0)),
    'pink': (Color(0xFFFF2D55), Color(0xFFFF375F)),
    'indigo': (Color(0xFF5856D6), Color(0xFF5E5CE6)),
    'green': (Color(0xFF34C759), Color(0xFF30D158)),
    'red': (Color(0xFFFF3B30), Color(0xFFFF453A)),
    'yellow': (Color(0xFFE6B800), Color(0xFFFFD60A)),
    'mint': (Color(0xFF00C7BE), Color(0xFF63E6E2)),
    'brown': (Color(0xFFA2845E), Color(0xFFAC8E68)),
    'graphite': (Color(0xFF8E8E93), Color(0xFF98989D)),
  };

  /// The colour key a subject shows: its own choice, or one by id.
  static String subjectColorKey(int subjectId, String? chosen) {
    if (chosen != null && subjectColors.containsKey(chosen)) return chosen;
    final keys = subjectColors.keys.take(7).toList();
    return keys[subjectId % keys.length];
  }

  static Color subject(int subjectId, Brightness b, [String? chosen]) =>
      pick(subjectColors[subjectColorKey(subjectId, chosen)]!, b);

  /// App accent colours ("Theme" in Settings, D26). The light-mode values
  /// of orange, green and teal are a little darker than iOS's so that both
  /// accent text on the background and white labels on accent buttons reach
  /// 3:1 contrast (checked in theme_test.dart).
  static const accents = <String, (Color, Color)>{
    'blue': (Color(0xFF007AFF), Color(0xFF0A84FF)),
    'purple': (Color(0xFFAF52DE), Color(0xFFBF5AF2)),
    'pink': (Color(0xFFFF2D55), Color(0xFFFF375F)),
    'orange': (Color(0xFFD86D00), Color(0xFFFF9F0A)),
    'green': (Color(0xFF26A042), Color(0xFF30D158)),
    'teal': (Color(0xFF0A9AB1), Color(0xFF40C8E0)),
    'graphite': (Color(0xFF636366), Color(0xFF98989D)),
  };

  static String label(String key) => key[0].toUpperCase() + key.substring(1);

  static Color pick((Color, Color) pair, Brightness b) =>
      b == Brightness.dark ? pair.$2 : pair.$1;
}

/// Contrast ratio between two colours (WCAG formula): 1 = none, 21 = max.
double contrastRatio(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  return (la > lb ? la + 0.05 : lb + 0.05) / (la > lb ? lb + 0.05 : la + 0.05);
}

/// Colour for text or icons drawn ON [background]: white where it reads
/// (≥ 3:1, enough for bold button labels), otherwise near-black. Bright
/// accents such as dark-mode green get dark labels instead of white ones
/// at 2:1.
Color onColor(Color background) =>
    contrastRatio(background, Colors.white) >= 3.0
    ? Colors.white
    : const Color(0xFF111114);

/// [color], darkened on a light background (or lightened on a dark one)
/// just enough to reach [min] contrast — for small coloured text such as
/// the subject name above a title, where yellow or mint would be too faint.
Color readableOn(Color color, Color background, {double min = 4.5}) {
  final towards = background.computeLuminance() > 0.5
      ? Colors.black
      : Colors.white;
  var c = color;
  for (var t = 0.05; contrastRatio(c, background) < min && t <= 1; t += 0.05) {
    c = Color.lerp(color, towards, t)!;
  }
  return c;
}

/// Colours of the glass material, light or dark. Read with `Glass.of`.
@immutable
class Glass extends ThemeExtension<Glass> {
  const Glass({
    required this.background,
    required this.blobs,
    required this.fill,
    required this.fillTop,
    required this.border,
    required this.barFill,
    required this.hairline,
    required this.shadow,
    required this.secondaryText,
  });

  /// Base colour behind everything, and the soft colour glows on it.
  final Color background;
  final List<Color> blobs;

  /// Panel fill: [fillTop] at the top edge fading to [fill], which gives the
  /// lit-from-above sheen.
  final Color fill;
  final Color fillTop;
  final Color border;

  /// Navigation / bottom bars (blurred).
  final Color barFill;
  final Color hairline;
  final Color shadow;
  final Color secondaryText;

  /// Falls back to the default set when a widget is shown outside the app
  /// theme (e.g. in a test with a bare MaterialApp).
  /// Falls back to the default set when a widget is shown outside the app
  /// theme (e.g. in a test with a bare MaterialApp).
  static Glass of(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<Glass>() ??
        Glass.forBrightness(theme.brightness, AppColors.blue);
  }

  /// The glass colours for light or dark. The first background glow takes
  /// the accent colour, so a theme change is felt across the whole app.
  factory Glass.forBrightness(Brightness b, (Color, Color) accent) {
    if (b == Brightness.dark) {
      return Glass(
        background: const Color(0xFF07080D),
        blobs: [
          accent.$2.withValues(alpha: 0.30),
          const Color(0x476D28D9),
          const Color(0x330E7490),
        ],
        fill: const Color(0x12FFFFFF), // white 7%
        fillTop: const Color(0x24FFFFFF), // white 14%
        border: const Color(0x26FFFFFF), // white 15%
        barFill: const Color(0x8C0C0D14),
        hairline: const Color(0x26FFFFFF),
        shadow: const Color(0x59000000),
        secondaryText: const Color(0xA6EBEBF5),
      );
    }
    return Glass(
      background: const Color(0xFFF2F3F8),
      blobs: [
        accent.$1.withValues(alpha: 0.22),
        const Color(0x47C9B8FF),
        const Color(0x3DFFD3B6),
      ],
      fill: const Color(0x8CFFFFFF), // white 55%
      fillTop: const Color(0xD9FFFFFF), // white 85%
      border: const Color(0xB3FFFFFF), // white 70%
      barFill: const Color(0xA6F7F7FB),
      hairline: const Color(0x1F000000),
      shadow: const Color(0x14000000),
      secondaryText: const Color(0xB83C3C43), // iOS secondary label, darker
    );
  }

  @override
  Glass copyWith() => this;

  @override
  Glass lerp(Glass? other, double t) => t < 0.5 ? this : (other ?? this);
}

/// The whole theme for light or dark, in the student's accent colour
/// (a key of [AppColors.accents]; unknown keys fall back to blue).
ThemeData buildTheme(Brightness brightness, {String accent = 'blue'}) {
  final dark = brightness == Brightness.dark;
  final accentPair = AppColors.accents[accent] ?? AppColors.blue;
  final glass = Glass.forBrightness(brightness, accentPair);
  final primary = AppColors.pick(accentPair, brightness);
  final error = AppColors.pick(AppColors.red, brightness);
  final onSurface = dark ? Colors.white : const Color(0xFF111114);

  final scheme =
      ColorScheme.fromSeed(seedColor: primary, brightness: brightness).copyWith(
        primary: primary,
        onPrimary: onColor(primary),
        error: error,
        onError: Colors.white,
        surface: glass.background,
        onSurface: onSurface,
        onSurfaceVariant: glass.secondaryText,
        outline: glass.hairline,
        surfaceTint: Colors.transparent,
      );

  final base = ThemeData(
    useMaterial3: true,
    brightness: brightness,
    colorScheme: scheme,
  );

  // Tighter, heavier type reads closer to iOS than Material defaults.
  final text = base.textTheme.copyWith(
    headlineLarge: base.textTheme.headlineLarge?.copyWith(
      fontSize: 32,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.8,
      height: 1.15,
    ),
    titleLarge: base.textTheme.titleLarge?.copyWith(
      fontSize: 20,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.3,
    ),
    titleMedium: base.textTheme.titleMedium?.copyWith(
      fontSize: 17,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.2,
    ),
    bodyLarge: base.textTheme.bodyLarge?.copyWith(
      fontSize: 16,
      letterSpacing: -0.1,
    ),
    bodyMedium: base.textTheme.bodyMedium?.copyWith(
      fontSize: 15,
      letterSpacing: -0.1,
    ),
    bodySmall: base.textTheme.bodySmall?.copyWith(
      fontSize: 13,
      color: glass.secondaryText,
    ),
    labelLarge: base.textTheme.labelLarge?.copyWith(
      fontSize: 15,
      fontWeight: FontWeight.w600,
      letterSpacing: -0.1,
    ),
  );

  const stadium = StadiumBorder();
  final dialogShape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(28),
    side: BorderSide(color: glass.border, width: 0.8),
  );

  return base.copyWith(
    textTheme: text,
    scaffoldBackgroundColor: glass.background,
    extensions: [glass],
    // iOS has no ink ripples; keep only a light press highlight.
    splashFactory: NoSplash.splashFactory,
    highlightColor: onSurface.withValues(alpha: 0.06),
    // iOS-style page slide, including swipe-from-edge to go back.
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: {TargetPlatform.android: CupertinoPageTransitionsBuilder()},
    ),
    cupertinoOverrideTheme: CupertinoThemeData(
      brightness: brightness,
      primaryColor: primary,
    ),
    actionIconTheme: ActionIconThemeData(
      backButtonIconBuilder: (_) =>
          const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
    ),
    appBarTheme: AppBarTheme(
      // The bar is transparent, so Android can't tell which status-bar icon
      // colour to use; say it explicitly (dark icons on the light theme).
      // The navigation bar is see-through so the background shows behind it.
      systemOverlayStyle:
          (dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark)
              .copyWith(
                statusBarColor: Colors.transparent,
                systemNavigationBarColor: Colors.transparent,
                systemNavigationBarDividerColor: Colors.transparent,
                systemNavigationBarContrastEnforced: false,
                systemNavigationBarIconBrightness: dark
                    ? Brightness.light
                    : Brightness.dark,
              ),
      backgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: true,
      foregroundColor: onSurface,
      iconTheme: IconThemeData(color: primary),
      actionsIconTheme: IconThemeData(color: primary),
      titleTextStyle: text.titleMedium?.copyWith(color: onSurface),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: dark
          ? const Color(0xD91E1F26) // 85%
          : const Color(0xE6FBFBFD), // 90%
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: dialogShape,
      titleTextStyle: text.titleLarge?.copyWith(color: onSurface),
      contentTextStyle: text.bodyLarge?.copyWith(color: onSurface),
      actionsPadding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
    ),
    popupMenuTheme: PopupMenuThemeData(
      // Opaque: a menu can't blur what's behind it, and see-through text
      // underneath made it hard to read.
      color: dark ? const Color(0xFF26272E) : Colors.white,
      surfaceTintColor: Colors.transparent,
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: dark ? 0.6 : 0.18),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: glass.border, width: 0.8),
      ),
      textStyle: text.bodyLarge?.copyWith(color: onSurface),
      iconColor: onSurface,
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Colors.transparent,
      modalBackgroundColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: dark ? const Color(0xF22C2D35) : const Color(0xEB1C1C1E),
      contentTextStyle: text.bodyMedium?.copyWith(color: Colors.white),
      elevation: 0,
      insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: Colors.white.withValues(alpha: dark ? 0.12 : 0.08),
          width: 0.8,
        ),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        shape: stadium,
        minimumSize: const Size(0, 50),
        padding: const EdgeInsets.symmetric(horizontal: 24),
        textStyle: text.labelLarge?.copyWith(fontSize: 16),
        disabledBackgroundColor: onSurface.withValues(alpha: 0.08),
        disabledForegroundColor: onSurface.withValues(alpha: 0.35),
      ),
    ),
    textButtonTheme: TextButtonThemeData(
      style: TextButton.styleFrom(
        shape: stadium,
        minimumSize: const Size(64, 44),
        padding: const EdgeInsets.symmetric(horizontal: 16),
        textStyle: text.labelLarge?.copyWith(fontSize: 16),
      ),
    ),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(minimumSize: const Size(44, 44)),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      // Plain filled fields as on iOS: the label shows only while the field
      // is empty, instead of floating into the border.
      floatingLabelBehavior: FloatingLabelBehavior.never,
      fillColor: onSurface.withValues(alpha: dark ? 0.08 : 0.05),
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(
          color: primary.withValues(alpha: 0.45),
          width: 1,
        ),
      ),
      errorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: error, width: 1),
      ),
      focusedErrorBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: error, width: 1.5),
      ),
      labelStyle: TextStyle(color: glass.secondaryText),
      floatingLabelStyle: TextStyle(color: primary),
      helperStyle: TextStyle(color: glass.secondaryText),
      hintStyle: TextStyle(color: glass.secondaryText),
      counterStyle: TextStyle(color: glass.secondaryText, fontSize: 12),
    ),
    listTileTheme: ListTileThemeData(
      contentPadding: const EdgeInsets.only(left: 14, right: 4),
      minVerticalPadding: 12,
      horizontalTitleGap: 14,
      iconColor: onSurface,
      titleTextStyle: text.bodyLarge?.copyWith(
        fontSize: 17,
        fontWeight: FontWeight.w500,
        color: onSurface,
      ),
      subtitleTextStyle: text.bodyMedium?.copyWith(
        fontSize: 14,
        color: glass.secondaryText,
      ),
    ),
    dividerTheme: DividerThemeData(color: glass.hairline, thickness: 0.5),
    progressIndicatorTheme: ProgressIndicatorThemeData(color: primary),
    tooltipTheme: TooltipThemeData(
      decoration: BoxDecoration(
        color: dark ? const Color(0xF22C2D35) : const Color(0xEB1C1C1E),
        borderRadius: BorderRadius.circular(10),
      ),
    ),
  );
}

/// iOS-style bouncy scrolling everywhere.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}
