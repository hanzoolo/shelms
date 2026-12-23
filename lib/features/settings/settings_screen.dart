import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import '../../data/repositories/settings_repo.dart';
import '../../theme.dart';
import '../../widgets/feedback.dart';
import '../../widgets/format.dart';
import '../../widgets/glass.dart';

/// Settings (D26): light/dark mode, accent colour, text size. Every change
/// is saved at once and the whole app updates live.
class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  static const _sizeLabels = ['Small', 'Default', 'Large', 'Extra large'];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final AppSettingsData settings =
        ref.watch(settingsProvider).value ?? ref.watch(initialSettingsProvider);

    Future<void> save(AppSettingsData changed) => tryAction(
      context,
      'Couldn’t save the setting.',
      () => ref.read(settingsRepoProvider).save(changed),
    );

    final scales = AppSettingsData.textScales;
    // Nearest step, in case a stored value isn't exactly one of them.
    var sizeIndex = 0;
    for (var i = 0; i < scales.length; i++) {
      if ((scales[i] - settings.textScale).abs() <
          (scales[sizeIndex] - settings.textScale).abs()) {
        sizeIndex = i;
      }
    }

    return GlassPage(
      title: 'Settings',
      eyebrow: 'SHELMS',
      body: (_, scroll, header, padding) => FormScrollView(
        controller: scroll,
        padding: padding,
        children: [
          header,
          const _SectionLabel('Appearance'),
          GlassPanel(
            padding: const EdgeInsets.all(12),
            child: SizedBox(
              width: double.infinity,
              child: CupertinoSlidingSegmentedControl<ThemeMode>(
                groupValue: settings.themeMode,
                thumbColor: theme.brightness == Brightness.dark
                    ? const Color(0xFF3A3B44)
                    : Colors.white,
                backgroundColor: theme.colorScheme.onSurface.withValues(
                  alpha: 0.06,
                ),
                children: const {
                  ThemeMode.system: _Segment(
                    Icons.brightness_auto_rounded,
                    'System',
                  ),
                  ThemeMode.light: _Segment(Icons.light_mode_rounded, 'Light'),
                  ThemeMode.dark: _Segment(Icons.dark_mode_rounded, 'Dark'),
                },
                onValueChanged: (mode) {
                  if (mode != null) save(settings.copyWith(themeMode: mode));
                },
              ),
            ),
          ),
          const _Hint('System follows your phone’s light or dark setting.'),
          const _SectionLabel('Theme color'),
          GlassPanel(
            padding: const EdgeInsets.all(14),
            child: ColorDotRows(
              perRow: 7,
              dots: [
                for (final entry in AppColors.accents.entries)
                  ColorDot(
                    label: AppColors.label(entry.key),
                    color: AppColors.pick(entry.value, theme.brightness),
                    selected: entry.key == settings.accent,
                    onTap: () => save(settings.copyWith(accent: entry.key)),
                  ),
              ],
            ),
          ),
          const _Hint('Used for buttons, links and the background glow.'),
          const _SectionLabel('Text size'),
          GlassPanel(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _sizeLabels[sizeIndex],
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelLarge,
                ),
                Row(
                  children: [
                    // The small and large "A" step the size down / up: easier
                    // than grabbing the slider's thumb. Fixed sizes, so they
                    // don't grow with the setting they control.
                    _StepButton(
                      tooltip: 'Smaller text',
                      fontSize: 14,
                      onPressed: sizeIndex == 0
                          ? null
                          : () => save(
                              settings.copyWith(
                                textScale: scales[sizeIndex - 1],
                              ),
                            ),
                    ),
                    Expanded(
                      child: Semantics(
                        label: 'Text size',
                        value: _sizeLabels[sizeIndex],
                        child: CupertinoSlider(
                          value: sizeIndex.toDouble(),
                          min: 0,
                          max: (scales.length - 1).toDouble(),
                          divisions: scales.length - 1,
                          activeColor: theme.colorScheme.primary,
                          onChanged: (v) {
                            final scale = scales[v.round()];
                            if (scale != settings.textScale) {
                              save(settings.copyWith(textScale: scale));
                            }
                          },
                        ),
                      ),
                    ),
                    _StepButton(
                      tooltip: 'Larger text',
                      fontSize: 24,
                      onPressed: sizeIndex == scales.length - 1
                          ? null
                          : () => save(
                              settings.copyWith(
                                textScale: scales[sizeIndex + 1],
                              ),
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const _SectionLabel('Preview'),
          // A sample row, drawn at the chosen size.
          GlassTile(
            child: ListTile(
              leading: IconBadge(
                icon: Icons.description_rounded,
                // The chosen theme colour itself.
                color: theme.colorScheme.primary,
              ),
              title: const Text('Intro to Databases'),
              subtitle: Text('${formatPages(4)} · ${formatSize(1200)}'),
            ),
          ),
          const SizedBox(height: 28),
          Center(
            child: Column(
              children: [
                Icon(
                  Icons.lock_rounded,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(height: 6),
                Text(
                  'SHELMS works fully offline.\n'
                  'Your handouts never leave this phone.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Segment extends StatelessWidget {
  const _Segment(this.icon, this.label);
  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 6),
        Flexible(child: Text(label, overflow: TextOverflow.ellipsis)),
      ],
    ),
  );
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 22, 6, 8),
      child: Text(
        text.toUpperCase(),
        style: theme.textTheme.labelMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          letterSpacing: 0.6,
        ),
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(6, 8, 6, 0),
    child: Text(text, style: Theme.of(context).textTheme.bodySmall),
  );
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.tooltip,
    required this.fontSize,
    required this.onPressed,
  });
  final String tooltip;
  final double fontSize;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Text(
        'A',
        textScaler: TextScaler.noScaling,
        style: TextStyle(
          fontSize: fontSize,
          fontWeight: FontWeight.w600,
          color: onPressed == null
              ? theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.4)
              : theme.colorScheme.primary,
        ),
      ),
    );
  }
}
