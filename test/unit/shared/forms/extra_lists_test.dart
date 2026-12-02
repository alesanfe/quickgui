import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/forms/extra_disks_editor.dart';
import 'package:quickgui/shared/forms/extra_nics_editor.dart';
import 'package:quickgui/shared/forms/usb_device_editor.dart';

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

    test('parse reads the backend space-separated list form', () {
      // Hand-written confs separate list entries with spaces — the
      // launcher's confList uses strings.Fields. Comma-only parsing
      // fused the whole value into one garbage row.
      expect(ExtraDisksEditor.parseRows('a.qcow2:qcow2 b.raw:raw'), [
        ['a.qcow2', 'qcow2'],
        ['b.raw', 'raw'],
      ]);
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

    test('parse reads space-separated confs and keeps mac pairing', () {
      expect(
        ExtraNicsEditor.parseRows(
          'user bridge:br0',
          'aa:bb:cc:00:00:01 11:22:33:44:55:66',
        ),
        [
          ['user', 'aa:bb:cc:00:00:01'],
          ['bridge:br0', '11:22:33:44:55:66'],
        ],
      );
    });

    test('isValidNicMode rejects empty bridge/internal/qenet suffixes', () {
      expect(ExtraNicsEditor.isValidNicMode('user'), isTrue);
      expect(ExtraNicsEditor.isValidNicMode('bridge:br0'), isTrue);
      expect(ExtraNicsEditor.isValidNicMode('internal:lab'), isTrue);
      expect(ExtraNicsEditor.isValidNicMode('qenet:net1'), isTrue);
      expect(ExtraNicsEditor.isValidNicMode('qenet:net1:5'), isTrue);
      // A bare prefix has no target — same rule internal:/qenet: apply.
      expect(ExtraNicsEditor.isValidNicMode('bridge:'), isFalse);
      expect(ExtraNicsEditor.isValidNicMode('internal:'), isFalse);
      expect(ExtraNicsEditor.isValidNicMode('qenet:'), isFalse);
      expect(ExtraNicsEditor.isValidNicMode('bridge'), isFalse);
      expect(ExtraNicsEditor.isValidNicMode('bogus'), isFalse);
    });

    test('isValidNicMode rejects modes containing whitespace', () {
      // The backend splits extra_nics on whitespace AND commas —
      // 'bridge: br0' validates today but reloads as two broken
      // entries ('bridge:' + 'br0'), corrupting the round-trip.
      expect(ExtraNicsEditor.isValidNicMode('bridge: br0'), isFalse);
      expect(ExtraNicsEditor.isValidNicMode('internal: my net'), isFalse);
      expect(ExtraNicsEditor.isValidNicMode('qenet: net1'), isFalse);
      expect(ExtraNicsEditor.isValidNicMode('user '), isTrue); // trim ok
      expect(ExtraNicsEditor.isValidNicMode(' bridge:br0'), isTrue);
    });
  });

  group('UsbDeviceEditor', () {
    test('parse reads space-separated device ids', () {
      expect(UsbDeviceEditor.parse('046d:c52b 0781:5567'), [
        ('046d', 'c52b'),
        ('0781', '5567'),
      ]);
    });

    test('serialise/parse round-trip is stable for malformed fragments', () {
      // 'a:b:c' parses verbatim into the vendor slot; the serialiser
      // must not append ':' or it grows every edit cycle.
      final rows = UsbDeviceEditor.parse('a:b:c');
      final once = UsbDeviceEditor.serialise(rows);
      expect(once, 'a:b:c');
      expect(UsbDeviceEditor.serialise(UsbDeviceEditor.parse(once)), once);
    });
  });
}
