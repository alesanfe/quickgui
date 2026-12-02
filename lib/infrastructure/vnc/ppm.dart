import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

// Binary PPM (P6) decoding for QEMU screendump fallback.
// Extracted from vm_console_page.

/// Decodes a binary PPM (P6) framebuffer. QEMU screendump emits
/// `P6 <w> <h> <maxval>` followed by w*h*3 bytes of RGB.
///
/// [maxDimension] caps the decoded image's longest side (thumbnail
/// callers pass ~256 so a 1080p screendump doesn't pin an 8 MB
/// texture per VM); full-size callers (console) omit it.
Future<ui.Image?> decodePpm(Uint8List bytes, {int? maxDimension}) async {
  var i = 0;
  final tokens = <int>[];
  while (tokens.length < 4 && i < bytes.length) {
    // skip whitespace and '#' comments
    while (i < bytes.length && (bytes[i] <= 0x20 || bytes[i] == 0x23)) {
      if (bytes[i] == 0x23) {
        while (i < bytes.length && bytes[i] != 0x0a) {
          i++;
        }
      } else {
        i++;
      }
    }
    var v = 0;
    final start = i;
    if (i + 1 < bytes.length &&
        bytes[i] == 0x50 /*P*/ &&
        bytes[i + 1] == 0x36 /*6*/ ) {
      tokens.add(-1); // magic consumed
      i += 2;
      continue;
    }
    while (i < bytes.length && bytes[i] > 0x20) {
      v = v * 10 + (bytes[i] - 0x30);
      i++;
    }
    if (i != start) tokens.add(v);
  }
  if (tokens.length < 4 || tokens[0] != -1) return null;
  var w = tokens[1];
  var h = tokens[2];
  final maxval = tokens[3];
  // Dimension/pixel caps mirror the domain PPM reader — a corrupt
  // header must not turn into an unbounded allocation.
  if (w <= 0 ||
      h <= 0 ||
      w > 32768 ||
      h > 32768 ||
      w * h > 64 * 1024 * 1024 ||
      maxval <= 0 ||
      maxval > 65535) {
    return null;
  }
  // Exactly one whitespace byte separates the header from the raster
  // (a CRLF pair counts as one, like lenient readers).
  if (i >= bytes.length || bytes[i] > 0x20) return null;
  i += (bytes[i] == 0x0d && i + 1 < bytes.length && bytes[i + 1] == 0x0a)
      ? 2
      : 1;
  final sampleBytes = maxval > 255 ? 2 : 1;
  if (i + w * h * 3 * sampleBytes > bytes.length) return null;
  var rgba = Uint8List(w * h * 4);
  if (sampleBytes == 1) {
    for (var s = 0, d = 0; d < rgba.length; s += 3, d += 4) {
      rgba[d] = bytes[i + s];
      rgba[d + 1] = bytes[i + s + 1];
      rgba[d + 2] = bytes[i + s + 2];
      rgba[d + 3] = 0xff;
    }
  } else {
    // 16-bit big-endian samples — keep the high byte (QEMU always
    // writes 8-bit; preview-grade fidelity like the domain reader).
    for (var s = 0, d = 0; d < rgba.length; s += 6, d += 4) {
      rgba[d] = bytes[i + s];
      rgba[d + 1] = bytes[i + s + 2];
      rgba[d + 2] = bytes[i + s + 4];
      rgba[d + 3] = 0xff;
    }
  }
  if (maxDimension != null && (w > maxDimension || h > maxDimension)) {
    final scale = maxDimension / (w > h ? w : h);
    final rw = (w * scale).round().clamp(1, w);
    final rh = (h * scale).round().clamp(1, h);
    final small = Uint8List(rw * rh * 4);
    // Nearest-neighbour downscale — thumbnails don't need filtering.
    for (var y = 0; y < rh; y++) {
      final sy = (y * h / rh).floor();
      for (var x = 0; x < rw; x++) {
        final sx = (x * w / rw).floor();
        final s = (sy * w + sx) * 4;
        final d = (y * rw + x) * 4;
        small[d] = rgba[s];
        small[d + 1] = rgba[s + 1];
        small[d + 2] = rgba[s + 2];
        small[d + 3] = 0xff;
      }
    }
    rgba = small;
    w = rw;
    h = rh;
  }
  final c = Completer<ui.Image>();
  ui.decodeImageFromPixels(rgba, w, h, ui.PixelFormat.rgba8888, c.complete);
  return await c.future;
}
