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

  test('network mounts parse; pseudo filesystems still drop', () {
    // NFS/Ceph/sshfs sources don't start with '/' — the old guard
    // silently dropped real remote storage from the disk report.
    final rows = parseDfKT(
      'Filesystem              Type     1K-blocks    Used Available Use% Mounted on\n'
      'server:/export          nfs4      1048576  524288    524288  50% /mnt/nfs\n'
      '192.168.1.10:6789:/vol  cephfs   2097152 1048576   1048576  50% /mnt/ceph\n'
      'user@host:/share        fuse.ssh  524288   1024    523264   1% /mnt/ssh\n'
      'selinuxfs               selinuxfs        0       0         0    - /sys/fs/selinux\n'
      'sunrpc                  rpc_pipefs       0       0         0    - /run/rpc_pipefs\n',
    );
    expect(rows, isNotNull);
    expect(rows!.map((r) => r.mount), ['/mnt/nfs', '/mnt/ceph', '/mnt/ssh']);
    expect(rows[0].fstype, 'nfs4');
    expect(rows[0].total, 1048576 * 1024);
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
