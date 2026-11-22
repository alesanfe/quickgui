import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/guest_df.dart';

void main() {
  test('parses df -kT rows and drops pseudo filesystems', () {
    final rows = parseDfKT(
      'Filesystem     Type     1K-blocks    Used Available Use% Mounted on\n'
      'udev           devtmpfs   4000000       0   4000000   0% /dev\n'
      'tmpfs          tmpfs       819200    1200    818000   1% /run\n'
      '/dev/vda3      ext4      20480000 8192000  12288000  40% /\n'
      '/dev/vda1      vfat        524288   10240    514048   2% /boot/efi\n'
      '/dev/sdb1      btrfs    104857600 5242880  99614720   5% /mnt/data disk\n',
    );
    expect(rows, isNotNull);
    expect(rows!.length, 3);
    expect(rows[0].mount, '/');
    expect(rows[0].fstype, 'ext4');
    expect(rows[0].total, 20480000 * 1024);
    expect(rows[0].used, 8192000 * 1024);
    expect(rows[0].avail, 12288000 * 1024);
    expect(rows[1].mount, '/boot/efi');
    // Mount points with spaces rejoin correctly.
    expect(rows[2].mount, '/mnt/data disk');
  });

  test('non-df output returns null', () {
    expect(parseDfKT(''), isNull);
    expect(parseDfKT('df: command not found'), isNull);
    expect(
      parseDfKT('tmpfs tmpfs 1024 0 1024 0% /run'),
      isNull, // no /dev source → nothing real mounted
    );
  });
}
