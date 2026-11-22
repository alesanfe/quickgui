import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/guest_offline.dart';

void main() {
  test('parseVirtLs parses ls -l rows, marks dirs and links', () {
    final entries = parseVirtLs(
      'drwxr-xr-x  2 root root 4096 Mar 18  2022 etc\n'
      '-rw-r--r--  1 root root  220 Feb 25  2022 .bash_logout\n'
      'lrwxrwxrwx  1 root root    7 Jan  1  1970 bin -> usr/bin\n'
      'drwxr-xr-x  3 root root 4096 Apr  1  2023 dir with spaces\n',
    )!;
    expect(entries.length, 4);
    expect(entries[0].name, 'etc');
    expect(entries[0].isDir, isTrue);
    expect(entries[1].name, '.bash_logout');
    expect(entries[1].isDir, isFalse);
    expect(entries[2].name, 'bin'); // link target stripped
    expect(entries[2].isLink, isTrue);
    expect(entries[3].name, 'dir with spaces');
  });

  test('parseVirtLs skips dot entries and totals', () {
    final entries = parseVirtLs(
      'total 48\n'
      'drwxr-xr-x  2 root root 4096 Apr  1  2023 .\n'
      'drwxr-xr-x  5 root root 4096 Apr  1  2023 ..\n'
      'drwxr-xr-x  2 root root 4096 Jan  1  1970 opt\n',
    )!;
    expect(entries.map((e) => e.name), ['opt']);
  });

  test('parseVirtLs returns null on non-listing output', () {
    expect(parseVirtLs('virt-ls: cannot open disk'), isNull);
    expect(parseVirtLs(''), isNull);
  });
}
