import 'dart:ui' show ImageFilter;

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../theme.dart';

// Building blocks of the "liquid glass" look (colours in theme.dart).
//
// Real blur (BackdropFilter) is costly on phones, so it is only used where
// content actually moves behind the glass: the navigation bar, floating
// buttons, dialogs and sheets. List cards sit on a still background, so a
// translucent fill looks the same there without the cost.

/// Calm background with soft colour glows, behind every screen. Opaque, so
/// a page sliding over another never shows the one below.
class GlassBackground extends StatelessWidget {
  const GlassBackground({super.key, this.tint});

  /// Colour of the largest glow. Inside a subject this is the subject's
  /// colour (D29), so the whole screen says "you are in Databases"; on other
  /// screens it is null and the glow uses the app's accent.
  final Color? tint;

  @override
  Widget build(BuildContext context) {
    final glass = Glass.of(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final blobs = tint == null
        ? glass.blobs
        : [tint!.withValues(alpha: dark ? 0.32 : 0.26), ...glass.blobs.skip(1)];
    // Drawn once and cached: it never changes while the screen is shown.
    return RepaintBoundary(
      child: CustomPaint(
        painter: _GlowPainter(glass.background, blobs),
        child: const SizedBox.expand(),
      ),
    );
  }
}

class _GlowPainter extends CustomPainter {
  _GlowPainter(this.base, this.blobs);
  final Color base;
  final List<Color> blobs;

  // Glow centres and radii as fractions of the screen.
  static const _spots = [
    (Offset(0.05, 0.02), 0.85),
    (Offset(1.0, 0.38), 0.75),
    (Offset(0.15, 0.95), 0.80),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = base);
    for (var i = 0; i < blobs.length && i < _spots.length; i++) {
      final (c, r) = _spots[i];
      final center = Offset(c.dx * size.width, c.dy * size.height);
      final radius = r * size.shortestSide;
      canvas.drawCircle(
        center,
        radius,
        Paint()
          ..shader = RadialGradient(
            colors: [blobs[i], blobs[i].withValues(alpha: 0)],
          ).createShader(Rect.fromCircle(center: center, radius: radius)),
      );
    }
  }

  @override
  bool shouldRepaint(_GlowPainter old) =>
      old.base != base || !listEquals(old.blobs, blobs);
}

/// A rounded glass panel: translucent fill that is brighter at the top
/// (light falling on it), a thin bright edge and a soft shadow.
/// [blur] frosts whatever is behind it — only use it over moving content.
class GlassPanel extends StatelessWidget {
  const GlassPanel({
    super.key,
    required this.child,
    this.radius = 22,
    this.blur = false,
    this.padding,
    this.shadow = true,
  });

  final Widget child;
  final double radius;
  final bool blur;
  final EdgeInsetsGeometry? padding;
  final bool shadow;

  @override
  Widget build(BuildContext context) {
    final glass = Glass.of(context);
    final shape = BorderRadius.circular(radius);
    Widget body = DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [glass.fillTop, glass.fill],
          stops: const [0, 0.6],
        ),
        border: Border.all(color: glass.border, width: 0.8),
      ),
      child: padding == null ? child : Padding(padding: padding!, child: child),
    );
    if (blur) {
      body = BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 24, sigmaY: 24),
        child: body,
      );
    }
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: shadow
            ? [
                BoxShadow(
                  color: glass.shadow,
                  blurRadius: 24,
                  offset: const Offset(0, 8),
                ),
              ]
            : null,
      ),
      child: ClipRRect(borderRadius: shape, child: body),
    );
  }
}

/// One row of a list as a glass card. Taps get a rounded press highlight.
class GlassTile extends StatelessWidget {
  const GlassTile({super.key, required this.child, this.radius = 20});
  final Widget child; // usually a ListTile

  /// Corner radius: subject cards are rounder than module rows (D29).
  final double radius;

  @override
  Widget build(BuildContext context) => GlassPanel(
    radius: radius,
    child: Material(
      type: MaterialType.transparency,
      child: ListTileTheme.merge(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
        ),
        child: child,
      ),
    ),
  );
}

/// iOS-Settings-style rounded square with a white icon on a colour
/// gradient; marks what kind of thing a row is.
class IconBadge extends StatelessWidget {
  const IconBadge({
    super.key,
    required this.icon,
    required this.color,
    this.size = 34,
    this.circle = false,
  });
  final IconData icon;
  final Color color;
  final double size;

  /// Round instead of a rounded square: modules use round badges so they
  /// don't look like subjects (D29).
  final bool circle;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(circle ? size / 2 : size * 0.28),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [Color.lerp(color, Colors.white, 0.18)!, color],
      ),
    ),
    child: Icon(icon, color: Colors.white, size: size * 0.55),
  );
}

/// Frosted bar behind the navigation bar (and the bottom action bar).
/// [hairline] shows the thin edge iOS draws once content scrolls under it.
class GlassBar extends StatelessWidget {
  const GlassBar({
    super.key,
    required this.child,
    this.hairline = true,
    this.top = false,
    this.filled = true,
    this.blur = true,
  });
  final Widget child;
  final bool hairline;

  /// False where nothing scrolls behind the bar (blurring would only smear
  /// the content's edge into it).
  final bool blur;

  /// False: the bar is see-through until content scrolls under it (iOS).
  final bool filled;

  /// True for a bar at the bottom of the screen (edge on its top side).
  final bool top;

  @override
  Widget build(BuildContext context) {
    final glass = Glass.of(context);
    final edge = BorderSide(
      color: hairline ? glass.hairline : Colors.transparent,
      width: 0.5,
    );
    final bar = AnimatedContainer(
      duration: const Duration(milliseconds: 200),
      decoration: BoxDecoration(
        color: filled ? glass.barFill : glass.barFill.withValues(alpha: 0),
        border: top ? Border(top: edge) : Border(bottom: edge),
      ),
      child: child,
    );
    // No blur while see-through: blurring the still background only drew a
    // faint seam at the bar's edge.
    if (!blur || !filled) return bar;
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 30, sigmaY: 30),
        child: bar,
      ),
    );
  }
}

/// Floating glass button tinted with the accent colour (replaces the
/// Material FAB): "+ Subject", "Import".
class GlassPillButton extends StatelessWidget {
  const GlassPillButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final accent = scheme.primary;
    // Label colour picked for contrast with the accent (white or dark).
    final onAccent = scheme.onPrimary;
    final shape = BorderRadius.circular(28);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: shape,
        boxShadow: [
          BoxShadow(
            color: accent.withValues(alpha: 0.35),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: shape,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 20, sigmaY: 20),
          child: Material(
            type: MaterialType.transparency,
            child: Ink(
              decoration: BoxDecoration(
                borderRadius: shape,
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  // Lit from above, but the middle (behind the label) stays
                  // the accent itself, so the label keeps its contrast.
                  colors: [
                    Color.lerp(
                      accent,
                      Colors.white,
                      0.14,
                    )!.withValues(alpha: 0.94),
                    Color.lerp(
                      accent,
                      Colors.black,
                      0.06,
                    )!.withValues(alpha: 0.94),
                  ],
                ),
                border: Border.all(
                  color: Colors.white.withValues(alpha: 0.35),
                  width: 0.8,
                ),
              ),
              child: InkWell(
                onTap: onPressed,
                borderRadius: shape,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 15, 24, 15),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(icon, color: onAccent, size: 22),
                      const SizedBox(width: 8),
                      Text(
                        label,
                        style: TextStyle(
                          color: onAccent,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          letterSpacing: -0.2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The big iOS-style title at the top of a list, with an optional small
/// coloured line above it (e.g. the subject above a module's name).
class LargeTitle extends StatelessWidget {
  const LargeTitle(
    this.title, {
    super.key,
    this.eyebrow,
    this.eyebrowColor,
    this.leading,
  });
  final String title;
  final String? eyebrow;
  final Color? eyebrowColor;

  /// Shown left of the title, e.g. the subject's badge.
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (eyebrow != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Text(
              eyebrow!.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelMedium?.copyWith(
                // Small text: darkened/lightened if the colour (e.g. a
                // yellow subject) would be too faint on the background.
                color: readableOn(
                  eyebrowColor ?? theme.colorScheme.primary,
                  Glass.of(context).background,
                ),
                fontWeight: FontWeight.w600,
                letterSpacing: 0.6,
              ),
            ),
          ),
        Text(title, style: theme.textTheme.headlineLarge),
      ],
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 4, 6, 14),
      child: leading == null
          ? text
          : Row(
              children: [
                leading!,
                const SizedBox(width: 14),
                Expanded(child: text),
              ],
            ),
    );
  }
}

/// A screen in the glass style: colour background, frosted navigation bar,
/// and a large title that shrinks into the bar once the list scrolls under
/// it (like iOS).
///
/// [body] gets a scroll controller (attach it to the list so the bar knows
/// when to show the small title), the [LargeTitle] header to put first in
/// the list, and the padding that keeps content clear of the bars.
class GlassPage extends StatefulWidget {
  const GlassPage({
    super.key,
    required this.title,
    required this.body,
    this.eyebrow,
    this.eyebrowColor,
    this.titleLeading,
    this.leading,
    this.leadingWidth,
    this.backLabel,
    this.tint,
    this.actions = const [],
    this.floatingButton,
    this.bottomBar,
  });

  final String title;
  final String? eyebrow;
  final Color? eyebrowColor;

  /// Shown left of the large title (e.g. the subject's badge).
  final Widget? titleLeading;

  /// Replaces the back button (e.g. "Cancel" on an editor).
  final Widget? leading;
  final double? leadingWidth;

  /// Names the screen the back button returns to ("‹ Subjects"), as on iOS,
  /// so the student knows where they came from (D29). Null: plain "‹".
  final String? backLabel;

  /// Colour of the background glow (the subject's colour inside a subject).
  final Color? tint;
  final List<Widget> actions;
  final Widget? floatingButton;
  final Widget? bottomBar;
  final Widget Function(
    BuildContext context,
    ScrollController scroll,
    Widget header,
    EdgeInsets padding,
  )
  body;

  @override
  State<GlassPage> createState() => _GlassPageState();
}

class _GlassPageState extends State<GlassPage> {
  final _scroll = ScrollController();
  bool _scrolled = false;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      // Past the large title: show the small one in the bar.
      final scrolled = _scroll.hasClients && _scroll.offset > 40;
      if (scrolled != _scrolled) setState(() => _scrolled = scrolled);
    });
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final header = LargeTitle(
      widget.title,
      eyebrow: widget.eyebrow,
      eyebrowColor: widget.eyebrowColor,
      leading: widget.titleLeading,
    );
    return Stack(
      children: [
        Positioned.fill(child: GlassBackground(tint: widget.tint)),
        Scaffold(
          backgroundColor: Colors.transparent,
          extendBodyBehindAppBar: true,
          extendBody: true,
          appBar: AppBar(
            leading:
                widget.leading ??
                (widget.backLabel == null
                    ? null
                    : _LabelledBackButton(widget.backLabel!)),
            leadingWidth:
                widget.leadingWidth ??
                (widget.backLabel == null
                    ? null
                    : _LabelledBackButton.widthFor(context, widget.backLabel!)),
            flexibleSpace: GlassBar(
              hairline: _scrolled,
              filled: _scrolled,
              child: const SizedBox.expand(),
            ),
            // Only built once scrolled, so the title isn't on screen twice.
            title: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: _scrolled
                  ? Text(widget.title, key: const ValueKey('small-title'))
                  : const SizedBox.shrink(),
            ),
            actions: [...widget.actions, const SizedBox(width: 8)],
          ),
          floatingActionButton: widget.floatingButton,
          bottomNavigationBar: widget.bottomBar,
          body: Builder(
            builder: (context) {
              // With the bars "extended", the Scaffold reports their height
              // as padding, so content can scroll under the glass.
              final insets = MediaQuery.paddingOf(context);
              final bottomRoom = widget.floatingButton != null ? 104.0 : 24.0;
              return widget.body(
                context,
                _scroll,
                header,
                EdgeInsets.fromLTRB(
                  16,
                  insets.top + 4,
                  16,
                  insets.bottom + bottomRoom,
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

/// Like `showDialog`, but the screen behind is softly frosted (iOS alert
/// style); the dialog itself is translucent through the theme.
Future<T?> showGlassDialog<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  bool barrierDismissible = true,
}) {
  final dark = Theme.of(context).brightness == Brightness.dark;
  return showDialog<T>(
    context: context,
    barrierDismissible: barrierDismissible,
    barrierColor: Colors.black.withValues(alpha: dark ? 0.35 : 0.18),
    builder: (context) => BackdropFilter(
      filter: ImageFilter.blur(sigmaX: 6, sigmaY: 6),
      child: builder(context),
    ),
  );
}

/// A round colour swatch to pick from (subject colour, accent colour).
class ColorDot extends StatelessWidget {
  const ColorDot({
    super.key,
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
  });
  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: label,
    child: Semantics(
      button: true,
      selected: selected,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          width: 38,
          height: 38,
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(
              color: selected ? color : Colors.transparent,
              width: 2.5,
            ),
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
            child: selected
                ? const Icon(Icons.check_rounded, color: Colors.white, size: 18)
                : null,
          ),
        ),
      ),
    ),
  );
}

/// A short form or settings page, built in full (unlike a lazy ListView,
/// which skips off-screen sections until they are scrolled to).
class FormScrollView extends StatelessWidget {
  const FormScrollView({
    super.key,
    required this.controller,
    required this.padding,
    required this.children,
    this.keyboardDismissBehavior = ScrollViewKeyboardDismissBehavior.manual,
  });

  final ScrollController controller;
  final EdgeInsets padding;
  final List<Widget> children;
  final ScrollViewKeyboardDismissBehavior keyboardDismissBehavior;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    controller: controller,
    padding: padding,
    keyboardDismissBehavior: keyboardDismissBehavior,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

/// Swatches laid out [perRow] to a row, spread evenly across the width.
/// (A Wrap left a lone dot on a second row, or a gap on the right, depending
/// on screen width.)
class ColorDotRows extends StatelessWidget {
  const ColorDotRows({super.key, required this.perRow, required this.dots});
  final int perRow;
  final List<Widget> dots;

  @override
  Widget build(BuildContext context) {
    final rows = <Widget>[];
    for (var i = 0; i < dots.length; i += perRow) {
      final chunk = dots.sublist(i, (i + perRow).clamp(0, dots.length));
      rows.add(
        Row(
          children: [
            for (final dot in chunk) Expanded(child: Center(child: dot)),
            // Empty slots keep a short last row aligned with the others.
            for (var k = chunk.length; k < perRow; k++)
              const Expanded(child: SizedBox()),
          ],
        ),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, row) in rows.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          row,
        ],
      ],
    );
  }
}

/// Width for a text button placed in the navigation bar's leading slot
/// (e.g. "Cancel"). The slot has a fixed width, so it must grow with the
/// text size; a fixed width made the label wrap and get cut off at
/// "Extra large".
double barTextButtonWidth(BuildContext context, String label) {
  final style =
      TextButtonTheme.of(context).style?.textStyle?.resolve(const {}) ??
      Theme.of(context).textTheme.labelLarge;
  final painter = TextPainter(
    text: TextSpan(text: label, style: style),
    textScaler: MediaQuery.textScalerOf(context),
    textDirection: TextDirection.ltr,
    maxLines: 1,
  )..layout();
  final width = painter.width;
  painter.dispose();
  // TextButton's horizontal padding (16 + 16) plus a little room.
  return width + 40;
}

/// "‹ Subjects": the back button with the previous screen's name (D29).
/// One line; a long name is cut with "…" rather than pushing the title away.
class _LabelledBackButton extends StatelessWidget {
  const _LabelledBackButton(this.label);
  final String label;

  static const _iconWidth = 24.0;

  /// Room for chevron + label, at most 45% of the screen width.
  static double widthFor(BuildContext context, String label) {
    final wanted = barTextButtonWidth(context, label) + _iconWidth;
    final cap = MediaQuery.sizeOf(context).width * 0.45;
    return wanted < cap ? wanted : cap;
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    // "Back" for screen readers (and Flutter's test helper pageBack).
    message: MaterialLocalizations.of(context).backButtonTooltip,
    child: TextButton(
      style: TextButton.styleFrom(
        padding: const EdgeInsets.only(left: 8, right: 8),
        alignment: Alignment.centerLeft,
      ),
      onPressed: () => Navigator.maybePop(context),
      child: Row(
        children: [
          const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              softWrap: false,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    ),
  );
}
