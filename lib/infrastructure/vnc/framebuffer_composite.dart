import 'dart:typed_data';

import 'rfb_client.dart';

/// Applies one FramebufferUpdate's rectangles into [fb] — a BGRA buffer
/// [fbWidth]×[fbHeight] matching the negotiated server framebuffer.
///
/// CopyRect sources are staged through a temporary buffer so overlapping
/// regions copy as-if-snapshot; a row-by-row framebuffer→framebuffer
/// copy would re-read rows it already overwrote (vertical smear on
/// scrolls and window moves). Rectangles outside the framebuffer are
/// skipped — the wire parser already rejects them, this is defence in
/// depth for callers that feed the function from elsewhere.
void compositeRfbRects(
  Uint8List fb,
  int fbWidth,
  int fbHeight,
  List<RfbRect> rects,
) {
  for (final r in rects) {
    if (r.x < 0 ||
        r.y < 0 ||
        r.width <= 0 ||
        r.height <= 0 ||
        r.x + r.width > fbWidth ||
        r.y + r.height > fbHeight) {
      continue;
    }
    if (r.isCopyRect) {
      final sx = r.srcX;
      final sy = r.srcY;
      if (sx == null ||
          sy == null ||
          sx < 0 ||
          sy < 0 ||
          sx + r.width > fbWidth ||
          sy + r.height > fbHeight) {
        continue;
      }
      // Stage the source region first: writing rows straight back into
      // fb corrupts the source when the two regions overlap.
      final staged = Uint8List(r.width * r.height * 4);
      for (var row = 0; row < r.height; row++) {
        final src = ((sy + row) * fbWidth + sx) * 4;
        staged.setRange(row * r.width * 4, (row + 1) * r.width * 4, fb, src);
      }
      for (var row = 0; row < r.height; row++) {
        final dst = ((r.y + row) * fbWidth + r.x) * 4;
        fb.setRange(dst, dst + r.width * 4, staged, row * r.width * 4);
      }
    } else {
      final px = r.pixels!;
      if (px.length < r.width * r.height * 4) continue;
      for (var row = 0; row < r.height; row++) {
        final dst = ((r.y + row) * fbWidth + r.x) * 4;
        final src = row * r.width * 4;
        fb.setRange(dst, dst + r.width * 4, px, src);
        // QEMU's unused byte may be 0 — force opaque alpha.
        for (var i = dst + 3; i < dst + r.width * 4; i += 4) {
          fb[i] = 0xff;
        }
      }
    }
  }
}
