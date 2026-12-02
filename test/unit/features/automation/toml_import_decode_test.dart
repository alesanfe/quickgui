import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/presentation/automation_page.dart';

void main() {
  test('decodeUtf8Lenient survives malformed bytes', () {
    // A binary renamed to .toml passes the picker's extension filter —
    // strict utf8.decode throws FormatException inside the import
    // handler; the import path must degrade instead.
    expect(() => utf8.decode(const [0xFF, 0xFE, 0x80]), throwsFormatException);
    expect(decodeUtf8Lenient(const [0xFF, 0xFE, 0x80]), contains('�'));
  });

  test('profileSizeOk caps the picked file before it is read', () {
    // readAsBytes on a multi-GB pick OOMs — the size must be checked
    // before touching the file. TOML profiles are KB-scale.
    expect(profileSizeOk(0), isTrue);
    expect(profileSizeOk(1024 * 1024), isTrue);
    expect(profileSizeOk(1024 * 1024 + 1), isFalse);
    expect(profileSizeOk(1 << 62), isFalse);
  });
}
