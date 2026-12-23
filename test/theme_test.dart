import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shelms/theme.dart';

void main() {
  for (final brightness in Brightness.values) {
    group('$brightness', () {
      final background = Glass.forBrightness(
        brightness,
        AppColors.blue,
      ).background;

      for (final accent in AppColors.accents.keys) {
        test('accent "$accent": readable as text and as a button', () {
          final scheme = buildTheme(brightness, accent: accent).colorScheme;
          // Accent-coloured text/icons (Cancel, Save, links) on the page.
          expect(
            contrastRatio(scheme.primary, background),
            greaterThanOrEqualTo(3.0),
          );
          // Label on a filled accent button ("Import", "+ Subject").
          expect(
            contrastRatio(scheme.onPrimary, scheme.primary),
            greaterThanOrEqualTo(3.0),
          );
        });
      }

      test('small coloured text (subject name above a title) is readable '
          'for every subject colour', () {
        for (final pair in AppColors.subjectColors.values) {
          final text = readableOn(AppColors.pick(pair, brightness), background);
          expect(contrastRatio(text, background), greaterThanOrEqualTo(4.5));
        }
      });
    });
  }

  test('readableOn leaves colours that already contrast unchanged', () {
    const bg = Color(0xFFF2F3F8);
    expect(readableOn(Colors.black, bg), Colors.black);
  });
}
