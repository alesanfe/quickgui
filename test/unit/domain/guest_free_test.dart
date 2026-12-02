import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/guest_free.dart';

void main() {
  test('parses procps-ng free -k output into bytes', () {
    final parsed = parseFreeK(
      '               total        used        free      shared  buff/cache   available\n'
      'Mem:        8192000     2048000     4096000      102400     2048000     5898240\n'
      'Swap:       1024000      256000      768000\n',
    );
    expect(parsed, isNotNull);
    expect(parsed!['total'], 8192000 * 1024);
    expect(parsed['used'], 2048000 * 1024);
    expect(parsed['available'], 5898240 * 1024);
    expect(parsed['swap-total'], 1024000 * 1024);
    expect(parsed['swap-used'], 256000 * 1024);
  });

  test('old procps free without the available column still parses', () {
    final parsed = parseFreeK(
      '             total       used       free\n'
      'Mem:       1024000    512000     512000\n',
    );
    expect(parsed!['total'], 1024000 * 1024);
    expect(parsed.containsKey('available'), isFalse);
  });

  test('six-column free (buffers/cached, no available) does not '
      'report cached as available', () {
    // procps-ng <3.3.10 and older busybox print
    // "total used free shared buffers cached" — index 6 is 'cached',
    // not 'available'. The header row is the only way to tell the
    // layouts apart.
    final parsed = parseFreeK(
      '             total       used       free     shared    buffers     cached\n'
      'Mem:       1024000    512000     512000      64000     128000     256000\n'
      'Swap:      2048000         0    2048000\n',
    );
    expect(parsed, isNotNull);
    expect(parsed!['total'], 1024000 * 1024);
    expect(parsed.containsKey('available'), isFalse);
  });

  test('non-free output returns null instead of a bogus map', () {
    expect(parseFreeK(''), isNull);
    expect(parseFreeK('command not found'), isNull);
    expect(parseFreeK('Windows is not Linux'), isNull);
  });
}
