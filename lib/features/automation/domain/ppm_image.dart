import 'dart:typed_data';

/// Decoded binary PPM (P6) — the format QEMU's QMP `screendump`
/// command emits for automation screenshots (AUT-EVI-006).
class PpmImage {
  const PpmImage({
    required this.width,
    required this.height,
    required this.rgba,
  });

  final int width;
  final int height;

  /// Tightly-packed RGBA8888 pixels, row-major.
  final Uint8List rgba;
}

/// Upper bound on decoded pixels — a hostile/corrupt header can't
/// make the preview allocate unbounded memory (64 MP ≈ 256 MiB of
/// RGBA, already generous for a VM framebuffer).
const int _kMaxPixels = 64 * 1024 * 1024;
const int _kMaxDim = 32768;

bool _isSpace(int b) =>
    b == 0x20 || b == 0x09 || b == 0x0a || b == 0x0d || b == 0x0b || b == 0x0c;

/// Decodes a P6 PPM into RGBA8888. Throws [FormatException] on any
/// malformed header, unsupported magic, or truncated raster —
/// callers surface that as "not a valid screenshot", never a crash.
/// 16-bit samples (maxval > 255) keep their high byte: preview-grade
/// fidelity, and QEMU always writes 8-bit anyway.
PpmImage decodePpm(Uint8List b) {
  var i = 0;

  // Header tokenizer: skips whitespace and `#`-to-EOL comments.
  String token() {
    for (;;) {
      while (i < b.length && _isSpace(b[i])) {
        i++;
      }
      if (i < b.length && b[i] == 0x23) {
        while (i < b.length && b[i] != 0x0a) {
          i++;
        }
        continue;
      }
      break;
    }
    final s = i;
    while (i < b.length && !_isSpace(b[i])) {
      i++;
    }
    return String.fromCharCodes(b.sublist(s, i));
  }

  int number(String what) {
    final t = token();
    final v = int.tryParse(t);
    if (v == null) {
      throw FormatException('PPM: bad $what "$t"');
    }
    return v;
  }

  if (token() != 'P6') {
    throw const FormatException('PPM: not a binary P6 stream');
  }
  final w = number('width');
  final h = number('height');
  final maxval = number('maxval');
  if (w <= 0 || h <= 0 || w > _kMaxDim || h > _kMaxDim) {
    throw FormatException('PPM: unreasonable dimensions ${w}x$h');
  }
  if (w * h > _kMaxPixels) {
    throw const FormatException('PPM: image too large');
  }
  if (maxval <= 0 || maxval > 65535) {
    throw FormatException('PPM: bad maxval $maxval');
  }
  // Exactly one whitespace byte separates the header from the
  // raster — a CRLF pair counts as one (lenient readers agree).
  if (i >= b.length || !_isSpace(b[i])) {
    throw const FormatException('PPM: missing raster separator');
  }
  i += (b[i] == 0x0d && i + 1 < b.length && b[i + 1] == 0x0a) ? 2 : 1;

  final bytesPerSample = maxval > 255 ? 2 : 1;
  final need = w * h * 3 * bytesPerSample;
  if (b.length - i < need) {
    throw const FormatException('PPM: truncated raster');
  }

  final rgba = Uint8List(w * h * 4);
  var s = i;
  var d = 0;
  for (var px = 0; px < w * h; px++) {
    int sample() {
      if (bytesPerSample == 1) {
        return b[s++];
      }
      final v = (b[s] << 8) | b[s + 1];
      s += 2;
      return v >> 8;
    }

    rgba[d++] = sample();
    rgba[d++] = sample();
    rgba[d++] = sample();
    rgba[d++] = 0xff;
  }
  return PpmImage(width: w, height: h, rgba: rgba);
}
