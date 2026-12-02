import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/guest_loadavg.dart';

void main() {
  test('parses /proc/loadavg into load averages and process counts', () {
    final parsed = parseLoadavg('0.42 0.36 0.30 2/412 1234');
    expect(parsed, isNotNull);
    expect(parsed!['1 min'], '0.42');
    expect(parsed['5 min'], '0.36');
    expect(parsed['15 min'], '0.3');
    expect(parsed['processes'], '2 running / 412 total');
  });

  test('malformed process counts return null, not a bogus map', () {
    expect(parseLoadavg('0.1 0.2 0.3 2/abc 1234'), isNull);
    expect(parseLoadavg('0.1 0.2 0.3 2/ 1234'), isNull);
    expect(parseLoadavg('0.1 0.2 0.3 x/412 1234'), isNull);
    expect(parseLoadavg('garbage'), isNull);
  });
}
