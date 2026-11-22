import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/forms/mac_field.dart';
import 'package:quickgui/shared/forms/size_field.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';

/// Pure-format units that had no direct coverage: byte formatting,
/// the size amount+unit split and the MAC pattern.
void main() {
  group('formatBytes', () {
    test('byte/KB/MB/GB boundaries', () {
      expect(formatBytes(0), '0 B');
      expect(formatBytes(1023), '1023 B');
      expect(formatBytes(1024), '1.0 KB');
      expect(formatBytes(1024 * 1024 - 1), '1024.0 KB');
      expect(formatBytes(1024 * 1024), '1.0 MB');
      expect(formatBytes(1024 * 1024 * 1024), '1.0 GB');
      expect(formatBytes(5 * 1024 * 1024 * 1024 + 300 * 1024 * 1024), '5.3 GB');
    });
  });

  group('SizeField.split', () {
    test('splits amount and unit', () {
      expect(SizeField.split('32G'), ('32', 'G'));
      expect(SizeField.split('512M'), ('512', 'M'));
      expect(SizeField.split('1.5T'), ('1.5', 'T'));
      expect(SizeField.split('2048k'), ('2048', 'K'));
    });

    test('bare number keeps the fallback unit', () {
      expect(SizeField.split('8'), ('8', 'G'));
      expect(SizeField.split('8', fallbackUnit: 'M'), ('8', 'M'));
    });

    test('unparseable values pass through raw (no silent data loss)', () {
      expect(SizeField.split('lots'), ('LOTS', 'G'));
      expect(SizeField.split(''), ('', 'G'));
      expect(SizeField.split('12XB'), ('12XB', 'G'));
    });
  });

  group('MacField.macPattern', () {
    test('accepts canonical MACs', () {
      expect(MacField.macPattern.hasMatch('52:54:00:12:34:56'), isTrue);
      expect(MacField.macPattern.hasMatch('AA:BB:CC:DD:EE:FF'), isTrue);
    });

    test('rejects malformed MACs', () {
      expect(MacField.macPattern.hasMatch('52:54:00:12:34'), isFalse);
      expect(MacField.macPattern.hasMatch('52:54:00:12:34:56:78'), isFalse);
      expect(MacField.macPattern.hasMatch('52-54-00-12-34-56'), isFalse);
      expect(MacField.macPattern.hasMatch('gg:54:00:12:34:56'), isFalse);
      expect(MacField.macPattern.hasMatch(''), isFalse);
    });
  });
}
