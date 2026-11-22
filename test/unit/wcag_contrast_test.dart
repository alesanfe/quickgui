import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/theme/app_theme.dart';

/// WCAG 2.1 contrast audit — measures the theme's actual color pairs,
/// not eyeballs. AA requires ≥4.5:1 for normal text, ≥3:1 for large
/// text (≥24px or ≥19px bold) and for meaningful UI components/icons.
///
/// Each entry names the pair so a failure says *what* text became
/// unreadable, not just a number.
double _ratio(Color a, Color b) {
  final l1 = a.computeLuminance();
  final l2 = b.computeLuminance();
  return ((l1 > l2 ? l1 : l2) + 0.05) / ((l1 > l2 ? l2 : l1) + 0.05);
}

void main() {
  for (final (mode, theme) in [
    ('light', AppTheme.light()),
    ('dark', AppTheme.dark()),
  ]) {
    group(mode, () {
      final c = theme.colorScheme;
      final scaffold = theme.scaffoldBackgroundColor;

      test('body text on scaffold/panel ≥4.5', () {
        for (final (name, fg, bg) in [
          ('onSurface/surface', c.onSurface, c.surface),
          ('onSurface/panel', c.onSurface, c.surfaceContainer),
          ('onSurface/highest', c.onSurface, c.surfaceContainerHighest),
        ]) {
          expect(
            _ratio(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: '$name = ${_ratio(fg, bg).toStringAsFixed(2)}:1',
          );
        }
      });

      test('secondary/helper text ≥4.5', () {
        for (final (name, fg, bg) in [
          ('onSurfaceVariant/surface', c.onSurfaceVariant, c.surface),
          ('onSurfaceVariant/panel', c.onSurfaceVariant, c.surfaceContainer),
          (
            'onSurfaceVariant/highest',
            c.onSurfaceVariant,
            c.surfaceContainerHighest,
          ),
        ]) {
          expect(
            _ratio(fg, bg),
            greaterThanOrEqualTo(4.5),
            reason: '$name = ${_ratio(fg, bg).toStringAsFixed(2)}:1',
          );
        }
      });

      test('primary action colours ≥3.0/4.5', () {
        // Filled-button label.
        expect(_ratio(c.onPrimary, c.primary), greaterThanOrEqualTo(4.5));
        // TextButton labels + inline links on every background the app
        // uses — WCAG treats control labels as text.
        for (final bg in [c.surface, c.surfaceContainer, scaffold]) {
          expect(
            _ratio(c.primary, bg),
            greaterThanOrEqualTo(4.5),
            reason:
                'primary/${bg == scaffold ? 'scaffold' : 'panel'} = ${_ratio(c.primary, bg).toStringAsFixed(2)}:1',
          );
        }
      });

      test('error and warning surfaces ≥4.5', () {
        expect(
          _ratio(c.onErrorContainer, c.errorContainer),
          greaterThanOrEqualTo(4.5),
        );
        for (final bg in [c.surface, c.surfaceContainer]) {
          expect(
            _ratio(c.error, bg),
            greaterThanOrEqualTo(4.5),
            reason: 'error text = ${_ratio(c.error, bg).toStringAsFixed(2)}:1',
          );
        }
      });

      test('semantic accents (tertiary pause, secondary chips) ≥3.0', () {
        // Tertiary is used for the pause/resume icon — UI component,
        // not body text, so AA large/component applies.
        expect(_ratio(c.tertiary, c.surface), greaterThanOrEqualTo(3.0));
        expect(
          _ratio(c.onSecondaryContainer, c.secondaryContainer),
          greaterThanOrEqualTo(4.5),
        );
      });

      test('outlines/borders ≥3.0 where they delimit controls', () {
        expect(_ratio(c.outline, c.surface), greaterThanOrEqualTo(3.0));
      });
    });
  }
}
