import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_backend.dart';

import 'quickemu_backend_test.dart';

String _envelope(String command, String data) =>
    '{"schemaVersion":1,"command":"$command","success":true,'
    '"data":$data,"warnings":[],"errors":[],'
    '"meta":{"quickemuVersion":"5.0.0","timestamp":"t"}}';

FakeProcessRunner _runner(String args, String stdout) =>
    FakeProcessRunner({'quickemu $args': ProcessResult(0, 0, stdout, '')});

void main() {
  // A malformed element inside a structured list must be skipped, not
  // crash the whole view with a TypeError — same element guard the
  // listVms scan already applies.
  test('listTrash skips non-map items', () async {
    final runner = _runner(
      '--trash-list --format json',
      _envelope(
        'vm.trash-list',
        '{"items":[42,"x",null,{"id":"t1","name":"vm1","deletedAt":"now"}]}',
      ),
    );
    final trash = await QuickemuBackend(runner).listTrash();
    expect(trash, hasLength(1));
  });

  test('readEvents skips non-map events', () async {
    final runner = _runner(
      '--vm vm1.conf --events 0 --format json',
      _envelope(
        'vm.events',
        '{"events":[["junk"],{"ts":1,"message":"m","level":"info"}]}',
      ),
    );
    final events = await QuickemuBackend(runner).readEvents('vm1');
    expect(events, hasLength(1));
  });

  test('listBackups skips non-map backups', () async {
    final runner = _runner(
      '--vm vm1.conf --backup-list --format json',
      _envelope(
        'vm.backup-list',
        '{"backups":[null,{"path":"b.tar.gz","createdAt":"now"}]}',
      ),
    );
    final backups = await QuickemuBackend(runner).listBackups('vm1');
    expect(backups, hasLength(1));
  });

  test('snapshotTree skips non-map snapshots', () async {
    final runner = _runner(
      '--vm vm1.conf --snapshot-tree --format json',
      _envelope(
        'vm.snapshot-tree',
        '{"snapshots":[7,{"tag":"t","createdAt":"now"}]}',
      ),
    );
    final snaps = await QuickemuBackend(runner).snapshotTree('vm1.conf');
    expect(snaps, hasLength(1));
  });

  test('listOperations skips non-map operations', () async {
    final runner = _runner(
      '--vm vm1.conf --op-list --format json',
      _envelope(
        'vm.op-list',
        '{"operations":[false,{"id":"o1","kind":"start"}]}',
      ),
    );
    final ops = await QuickemuBackend(runner).listOperations('vm1');
    expect(ops, hasLength(1));
  });

  test('vfioScan skips non-map devices', () async {
    final runner = _runner(
      '--vfio-scan --format json',
      _envelope('host.vfio-scan', '{"devices":[3.14,{"pci":"0000:01:00.0"}]}'),
    );
    final devices = await QuickemuBackend(runner).vfioScan();
    expect(devices, hasLength(1));
  });

  group('envelope data shapes', () {
    // The `data` field itself may be a wrong type (string/int/null) or
    // carry `vms` of the wrong shape — the `_smap` guard must degrade
    // each to the conf-scan resilience fallback, never a TypeError.
    for (final shape in [
      '"oops"',
      '42',
      'null',
      '{"vms":"notalist"}',
      '{"vms":42}',
    ]) {
      test('listVirtualMachines survives data=$shape', () async {
        final runner = _runner(
          '--list-vms --format json',
          _envelope('vm.list', shape),
        );
        expect(
          await QuickemuBackend(runner).listVirtualMachines(),
          isA<List<String>>(),
        );
      });
    }

    test('listVirtualMachines survives a missing data field', () async {
      final runner = _runner(
        '--list-vms --format json',
        '{"schemaVersion":1,"command":"vm.list","success":true,'
            '"warnings":[],"errors":[],'
            '"meta":{"quickemuVersion":"5.0.0","timestamp":"t"}}',
      );
      expect(
        await QuickemuBackend(runner).listVirtualMachines(),
        isA<List<String>>(),
      );
    });
  });
}
