import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/x509_expiry.dart';

void main() {
  group('parseX509NotAfter', () {
    test('parses the openssl notAfter line', () {
      final d = parseX509NotAfter('notAfter=Oct 15 12:34:56 2030 GMT\n');
      expect(d, DateTime.utc(2030, 10, 15, 12, 34, 56));
    });

    test('single-digit day is accepted', () {
      expect(
        parseX509NotAfter('notAfter=Jan  5 00:00:00 2028 GMT'),
        DateTime.utc(2028, 1, 5),
      );
    });

    test('rejects malformed and missing dates', () {
      expect(parseX509NotAfter(''), isNull);
      expect(parseX509NotAfter('notBefore=Oct 15 12:34:56 2030 GMT'), isNull);
      expect(parseX509NotAfter('notAfter=Foo 15 12:34:56 2030 GMT'), isNull);
    });
  });
}
