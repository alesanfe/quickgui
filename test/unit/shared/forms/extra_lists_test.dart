import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/forms/extra_disks_editor.dart';
import 'package:quickgui/shared/forms/extra_nics_editor.dart';

void main() {
  group('ExtraDisksEditor', () {
    test('parse splits format at the last colon', () {
      expect(ExtraDisksEditor.parseRows('a.qcow2, b.raw:raw'), [
        ['a.qcow2', ''],
        ['b.raw', 'raw'],
      ]);
      // Windows drive letters are not a format suffix.
      expect(ExtraDisksEditor.parseRows(r'C:\img.qcow2'), [
        [r'C:\img.qcow2', ''],
      ]);
    });

    test('remote URIs keep their option colons intact (STO-10)', () {
      // An rbd URI's `:` segments are options, not a format suffix —
      // only a whitelist tail is parsed as format (matches the
      // launcher's known-format check).
      expect(
        ExtraDisksEditor.parseRows(
          'rbd:vms/vm1:conf=/etc/ceph/ceph.conf, '
          'nbd://nas:10809/export1, '
          'iscsi://nas:3260/iqn.2024-01.x:lun/0:raw',
        ),
        [
          ['rbd:vms/vm1:conf=/etc/ceph/ceph.conf', ''],
          ['nbd://nas:10809/export1', ''],
          ['iscsi://nas:3260/iqn.2024-01.x:lun/0', 'raw'],
        ],
      );
      // Round-trip preserves the URIs untouched.
      expect(
        ExtraDisksEditor.serialise(
          ExtraDisksEditor.parseRows('rbd:vms/vm1:conf=/etc/ceph/ceph.conf'),
        ),
        'rbd:vms/vm1:conf=/etc/ceph/ceph.conf',
      );
    });

    test('serialise keeps the format suffix', () {
      expect(
        ExtraDisksEditor.serialise([
          ['a.qcow2', ''],
          ['b.raw', 'raw'],
          ['', ''],
        ]),
        'a.qcow2, b.raw:raw',
      );
    });
  });

  group('ExtraNicsEditor', () {
    test('parse pairs macs positionally', () {
      expect(
        ExtraNicsEditor.parseRows('user, bridge:br0', 'aa:bb:cc:00:00:01'),
        [
          ['user', 'aa:bb:cc:00:00:01'],
          ['bridge:br0', ''],
        ],
      );
    });
  });
}
