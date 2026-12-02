import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/providers/guest_scheduler.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';
import 'package:quickgui/features/machines/domain/serial_console.dart';

void main() {
  group('VmStats.netdevTotals (MET-05)', () {
    test('sums rx/tx bytes across netdev providers only', () {
      const stats = VmStats({
        'net': {
          'return': [
            {
              'provider': 'netdev',
              'stats': {'rx-bytes': 1000, 'tx-bytes': 500},
            },
            {
              'provider': 'netdev',
              'stats': {'rx-bytes': 7, 'tx-bytes': 3, 'rx-packets': 2},
            },
            {
              'provider': 'kvm',
              'stats': {'rx-bytes': 999},
            },
          ],
        },
      });
      expect(stats.netdevTotals.rxBytes, 1007);
      expect(stats.netdevTotals.txBytes, 503);
    });

    test('missing net key reports zeros', () {
      expect(const VmStats({}).netdevTotals.rxBytes, 0);
    });
  });

  group('VmStats.blockIoErrors (STO-10)', () {
    test('flags devices whose inserted io-status is not ok', () {
      const stats = VmStats({
        'blockio': {
          'return': [
            {
              'device': 'drive0',
              'inserted': {'io-status': 'ok', 'file': '/vms/d.qcow2'},
            },
            {
              'device': 'drive1',
              'inserted': {'io-status': 'failed', 'file': 'iscsi://nas/lun1'},
            },
            {
              'qdev': '/machine/virtio1',
              'inserted': {'io-status': 'nospace'},
            },
            // No media inserted — nothing to fail.
            {'device': 'ide1-cd0'},
          ],
        },
      });
      expect(stats.blockIoErrors, [
        'drive1:failed',
        '/machine/virtio1:nospace',
      ]);
    });

    test('missing blockio key reports none', () {
      expect(const VmStats({}).blockIoErrors, isEmpty);
      expect(const VmStats({'blockio': null}).blockIoErrors, isEmpty);
    });
  });

  group('VmSample JSON round-trip (MET-03/MET-08)', () {
    test('serialises and parses every field', () {
      final s = VmSample(
        at: DateTime.utc(2026, 3, 4, 12),
        balloonBytes: 1 << 30,
        cpuPercent: 42.5,
        diskReadBps: 100,
        diskWriteBps: 200,
        netRxBps: 300,
        netTxBps: 400,
      );
      final back = VmSample.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back, isNotNull);
      expect(back!.at, s.at);
      expect(back.balloonBytes, s.balloonBytes);
      expect(back.cpuPercent, s.cpuPercent);
      expect(back.diskReadBps, s.diskReadBps);
      expect(back.netTxBps, s.netTxBps);
    });

    test('io-errors persist through the history line', () {
      final s = VmSample(
        at: DateTime.utc(2026, 3, 4, 12),
        blockIoErrors: const ['drive1:failed'],
      );
      final back = VmSample.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back!.blockIoErrors, ['drive1:failed']);
      // And absent when clean.
      final clean = VmSample.fromJson(
        jsonDecode(jsonEncode(VmSample(at: DateTime.utc(2026)).toJson())),
      );
      expect(clean!.blockIoErrors, isEmpty);
    });

    test('rejects malformed lines', () {
      expect(VmSample.fromJson('not a map'), isNull);
      expect(VmSample.fromJson({'no': 'at'}), isNull);
    });

    test('wrong-typed fields degrade to null, never throw', () {
      // A hand-edited/corrupt history line must not kill the sample
      // (the loader also skips per-line, but fromJson itself stays
      // total).
      final s = VmSample.fromJson({
        'at': '2026-03-04T12:00:00Z',
        'balloon': 'not-a-num',
        'cpu%': [1],
        'ioerr': 'notalist',
      });
      expect(s, isNotNull);
      expect(s!.balloonBytes, isNull);
      expect(s.cpuPercent, isNull);
      expect(s.blockIoErrors, isEmpty);
    });

    test('decodeSampleHistory skips torn lines, keeps the rest', () {
      // A crashed/partial write leaves a truncated tail record; the
      // export path used to throw on the whole file.
      final good = jsonEncode(
        VmSample(at: DateTime.utc(2026, 3, 4), cpuPercent: 10).toJson(),
      );
      final good2 = jsonEncode(
        VmSample(at: DateTime.utc(2026, 3, 5), cpuPercent: 20).toJson(),
      );
      final records = decodeSampleHistory([
        good,
        '{"at": "2026-03-04T12:00:00Z", "cpu%":', // torn tail line
        'not json at all',
        '42', // decodes, but not a sample map
        '{"no": "at"}', // map, but not a valid sample
        good2,
        '', // trailing empty line
      ]);
      expect(records, hasLength(2));
      expect(records[0].cpuPercent, 10);
      expect(records[1].cpuPercent, 20);
    });
  });

  group('GuestSchedule (GUEST-04)', () {
    test('round-trips through json', () {
      const s = GuestSchedule(
        command: 'echo hi',
        intervalMin: 15,
        enabled: false,
      );
      final back = GuestSchedule.fromJson(jsonDecode(jsonEncode(s.toJson())));
      expect(back!.command, 'echo hi');
      expect(back.intervalMin, 15);
      expect(back.enabled, isFalse);
      expect(back.lastRun, isNull);
    });

    test('rejects empty command and zero interval', () {
      expect(GuestSchedule.fromJson({'cmd': '', 'min': 5}), isNull);
      expect(GuestSchedule.fromJson({'cmd': 'x', 'min': 0}), isNull);
    });
  });

  group('DISP-10 embedded serial console', () {
    test('serialSocketCandidates prefers the .s layout over legacy', () {
      final c = serialSocketCandidates('/vms/vm1', 'vm1');
      expect(c.first, '/vms/vm1/.s/serial');
      expect(c.last, '/vms/vm1/vm1-serial.socket');
    });

    test('SerialScrollback drops whole leading lines past the cap', () {
      final b = SerialScrollback(maxBytes: 64);
      for (var i = 0; i < 10; i++) {
        b.append('line-$i-0123456789\n');
      }
      // Buffer stays bounded and still ends at a line boundary.
      expect(b.length <= 64 * 2, isTrue);
      expect(b.text.endsWith('\n'), isTrue);
      expect(b.text.contains('line-9'), isTrue);
    });

    test('SerialScrollback filter is case-insensitive and keeps order', () {
      final b = SerialScrollback();
      b.append('Boot ok\nFAILED thing\nall good\n');
      expect(b.filter('failed'), ['FAILED thing']);
      expect(b.filter('').length, 4);
    });
  });
}
