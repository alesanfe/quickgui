// QG-045 — onTagColor returns a readable foreground for every swatch
// the deterministic tag palette can produce: black on light fills,
// white on dark ones (relative-luminance pivot).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';

void main() {
  test('onTagColor is black on light fills, white on dark', () {
    expect(onTagColor(const Color(0xFF00BCD4)), Colors.black); // cyan
    expect(onTagColor(const Color(0xFF8BC34A)), Colors.black); // lime
    expect(onTagColor(const Color(0xFFFF9800)), Colors.black); // orange
    expect(onTagColor(const Color(0xFF3F51B5)), Colors.white); // indigo
    expect(onTagColor(const Color(0xFF9C27B0)), Colors.white); // purple
    expect(onTagColor(Colors.white), Colors.black);
    expect(onTagColor(Colors.black), Colors.white);
  });

  test('every palette colour a real tag can hit keeps ≥4.5:1 contrast '
      'against its onTagColor (WCAG AA)', () {
    double luminance(Color c) => c.computeLuminance();
    double ratio(Color a, Color b) {
      final (hi, lo) = luminance(a) > luminance(b)
          ? (luminance(a), luminance(b))
          : (luminance(b), luminance(a));
      return (hi + 0.05) / (lo + 0.05);
    }

    // Drive a spread of tags through every palette bucket.
    final colours = <Color>{for (var i = 0; i < 200; i++) tagColor('tag-$i')};
    expect(colours, hasLength(10));
    for (final c in colours) {
      expect(
        ratio(c, onTagColor(c)),
        greaterThanOrEqualTo(4.5),
        reason:
            'tag colour $c has only '
            '${ratio(c, onTagColor(c)).toStringAsFixed(2)}:1',
      );
    }
  });
}
