import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/domain/ppm_image.dart';

Uint8List _ppm(int w, int h, List<int> rgb, {int maxval = 255}) {
  final head = utf8Encode('P6\n$w $h\n$maxval\n');
  return Uint8List.fromList([...head, ...rgb]);
}

Uint8List utf8Encode(String s) => Uint8List.fromList(s.codeUnits);

void main() {
  test('decodes a 2x1 P6 raster to RGBA', () {
    // red, green
    final img = decodePpm(_ppm(2, 1, [255, 0, 0, 0, 255, 0]));
    expect(img.width, 2);
    expect(img.height, 1);
    expect(img.rgba.length, 8);
    expect(img.rgba.sublist(0, 4), [255, 0, 0, 255]);
    expect(img.rgba.sublist(4, 8), [0, 255, 0, 255]);
  });

  test('tolerates comments and extra whitespace in the header', () {
    final bytes = Uint8List.fromList([
      ...utf8Encode('P6 # screendump\n# another\n  1\t1\n255\r\n'),
      1,
      2,
      3,
    ]);
    final img = decodePpm(bytes);
    expect(img.rgba, [1, 2, 3, 255]);
  });

  test('16-bit maxval keeps the high byte', () {
    final bytes = Uint8List.fromList([
      ...utf8Encode('P6\n1 1\n65535\n'),
      0x12,
      0x34,
      0,
      0,
      0xff,
      0xff,
      0,
      0,
    ]);
    final img = decodePpm(bytes);
    expect(img.rgba.sublist(0, 3), [0x12, 0x00, 0xff]);
  });

  test('rejects non-P6 magic', () {
    expect(
      () => decodePpm(utf8Encode('P3\n1 1\n255\n0 0 0\n')),
      throwsFormatException,
    );
  });

  test('rejects truncated raster', () {
    expect(
      () => decodePpm(_ppm(4, 4, List.filled(10, 0))),
      throwsFormatException,
    );
  });

  test('rejects absurd dimensions', () {
    expect(
      () => decodePpm(_ppm(40000, 1, List.filled(3, 0))),
      throwsFormatException,
    );
    expect(() => decodePpm(_ppm(0, 1, const [])), throwsFormatException);
  });

  test('rejects garbage header', () {
    expect(
      () => decodePpm(utf8Encode('not a ppm at all')),
      throwsFormatException,
    );
    expect(() => decodePpm(Uint8List(0)), throwsFormatException);
  });
}
