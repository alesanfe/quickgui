import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/vnc/framebuffer_composite.dart';
import 'package:quickgui/infrastructure/vnc/rfb_client.dart';

/// Framebuffer filled so every pixel of row `y` carries marker `y` in
/// all four bytes — row identity is readable from any pixel offset.
Uint8List rowMarkedFb(int w, int h) {
  final fb = Uint8List(w * h * 4);
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      final i = (y * w + x) * 4;
      fb[i] = y;
      fb[i + 1] = y;
      fb[i + 2] = y;
      fb[i + 3] = y;
    }
  }
  return fb;
}

int rowMarker(Uint8List fb, int w, int y) => fb[(y * w) * 4];

void main() {
  group('compositeRfbRects', () {
    test('raw rect writes pixels and forces opaque alpha', () {
      final fb = rowMarkedFb(4, 4);
      // 2x1 raw rect at (1,1): BGRA bytes, alpha byte deliberately 0.
      final px = Uint8List.fromList([9, 8, 7, 0, 6, 5, 4, 0]);
      compositeRfbRects(fb, 4, 4, [
        RfbRect(x: 1, y: 1, width: 2, height: 1, pixels: px),
      ]);
      expect(fb[(1 * 4 + 1) * 4], 9);
      expect(fb[(1 * 4 + 1) * 4 + 3], 0xff); // alpha forced opaque
      expect(fb[(1 * 4 + 2) * 4], 6);
      // Neighbouring pixels untouched.
      expect(rowMarker(fb, 4, 0), 0);
      expect(rowMarker(fb, 4, 3), 3);
    });

    test('CopyRect copies the source region verbatim', () {
      final fb = rowMarkedFb(4, 4);
      compositeRfbRects(fb, 4, 4, [
        // dst (0,2) 4x2 ← src (0,0): bottom half mirrors the top.
        const RfbRect(x: 0, y: 2, width: 4, height: 2, srcX: 0, srcY: 0),
      ]);
      expect(rowMarker(fb, 4, 2), 0);
      expect(rowMarker(fb, 4, 3), 1);
      expect(rowMarker(fb, 4, 0), 0);
      expect(rowMarker(fb, 4, 1), 1);
    });

    test('overlapping CopyRect copies as-if-snapshot, not smeared', () {
      // dst rows 1..3 ← src rows 0..2 on a 4x4 fb: rows 1-2 are both
      // source and destination. A row-by-row fb→fb copy re-reads rows
      // it already overwrote and smears the top row across the whole
      // region; the spec-correct result is a snapshot copy.
      final fb = rowMarkedFb(4, 4);
      compositeRfbRects(fb, 4, 4, [
        const RfbRect(x: 0, y: 1, width: 4, height: 3, srcX: 0, srcY: 0),
      ]);
      expect(rowMarker(fb, 4, 1), 0);
      expect(rowMarker(fb, 4, 2), 1);
      expect(rowMarker(fb, 4, 3), 2);
    });

    test('out-of-bounds rects are skipped, never indexed past fb', () {
      final fb = rowMarkedFb(4, 4);
      compositeRfbRects(fb, 4, 4, [
        // Destination escapes the right edge.
        RfbRect(x: 3, y: 0, width: 2, height: 1, pixels: Uint8List(16)),
        // CopyRect source escapes the bottom edge.
        const RfbRect(x: 0, y: 0, width: 2, height: 2, srcX: 0, srcY: 3),
      ]);
      for (var y = 0; y < 4; y++) {
        expect(rowMarker(fb, 4, y), y);
      }
    });
  });
}
