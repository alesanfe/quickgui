import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/machines/domain/guest_df.dart';
import 'package:quickgui/features/machines/domain/guest_free.dart';
import 'package:quickgui/features/machines/domain/guest_offline.dart';
import 'package:quickgui/features/machines/domain/guest_ps.dart';
import 'package:quickgui/features/machines/domain/guest_windows.dart';
import 'package:quickgui/features/machines/domain/guest_xrandr.dart';
import 'package:quickgui/features/machines/domain/library_pool.dart';
import 'package:quickgui/features/machines/domain/serial_console.dart';
import 'package:quickgui/features/machines/domain/vm_config_value.dart';
import 'package:quickgui/features/machines/domain/vm_event.dart';
import 'package:quickgui/features/notifications/domain/vm_event_notification.dart';
import 'package:quickgui/infrastructure/storage/conf_document.dart';

import '../support/property_testing.dart';

/// Fuzz net over the external-input surfaces that had no property
/// coverage: guest-command parsers (df/free/ps/CSV/virt-ls/xrandr),
/// the conf document parser + edit machinery, the persisted-JSON
/// decoders and the bounded scrollback. Every entry point must be
/// total — a hostile input degrades to null/empty, never throws.
void main() {
  group('text parsers', () {
    final seeds = [
      'Filesystem 1K-blocks Used Available Use% Mounted on\n/dev/sda1 100 50 50 50% /\n',
      'Mem: 100 50 20 10 30\nSwap: 0 0 0\n',
      'USER PID %CPU %MEM VSZ RSS TTY STAT START TIME COMMAND\nroot 1 0.1 0.2 100 10 ? Ss 00:00 0:01 init\n',
      'name,Size\nC:,100\n',
      'd - - 0 0 /dir\n- - - 0 0 /file\n',
      'HDMI-1 connected 1920x1080+0+0 510mm x 290mm\n',
      '/home/user/vms,/opt/vms',
      r'("a" "b c" "d\"e")',
    ];

    propertyTest('guest command + conf-value parsers never throw', (g) {
      final input = g.boolean()
          ? mutateString(g, g.pick(seeds))
          : fuzzBytes(g, maxLen: 1024);
      final parsers = <String, Object? Function(String)>{
        'df': parseDfKT,
        'free': parseFreeK,
        'ps': parsePsAux,
        'winmem': parseWinMemCsv,
        'windisk': parseWinDiskCsv,
        'winproc': parseWinProcCsv,
        'winload': parseWinLoadCsv,
        'virtls': parseVirtLs,
        'xrandr': parseXrandrOutputs,
        'pool': parseLibraryDirPref,
        'vmarr': parseVmArray,
        'decodeVm': decodeVmValue,
      };
      for (final p in parsers.entries) {
        expectTotal(g, () {
          p.value(input);
        }, '${p.key} input=${propRepr(input)}');
      }
    });

    propertyTest('ConfDocument parse/edit/merge never throws', (g) {
      final input = g.boolean()
          ? mutateString(
              g,
              'guest_os="linux"\nram="4G"\narray=("a" "b c")\ndisplay="spice"\n',
            )
          : fuzzBytes(g, maxLen: 2048);
      expectTotal(g, () {
        final doc = ConfDocument.parse(input);
        doc.toMap();
        doc.applyEdits({'k': 'v${g.caseIndex}', 'x': '"quoted"'});
        mergeConfDocuments(input, 'a="1"\nb="2"\n', original: 'a="0"\n');
      }, 'input=${propRepr(input)}');
    });

    propertyTest('SerialScrollback stays bounded and total', (g) {
      final sb = SerialScrollback(maxBytes: 64);
      expectTotal(g, () {
        sb.append(mutateString(g, 'line one\nline two\n'));
        sb.filter(g.string(maxLen: 8));
        if (sb.length > 64 * 8) {
          fail('scrollback exceeded 8x cap: ${sb.length}');
        }
      }, 'case=${g.caseIndex}');
    });
  });

  group('persisted-JSON decoders', () {
    Object? jitter(PropGen g, int depth) {
      switch (g.intIn(0, depth > 2 ? 7 : 9)) {
        case 0:
          return g.intIn(-1 << 31, 1 << 31);
        case 1:
          return g.intIn(0, 1 << 31) * 1.5;
        case 2:
          return g.boolean();
        case 3:
          return g.string(maxLen: 120);
        case 4:
          return null;
        case 5:
          return [for (var i = 0; i < g.intIn(0, 3); i++) jitter(g, depth + 1)];
        case 6:
          return {'k${g.caseIndex}': jitter(g, depth + 1)};
        case 7:
          return {
            'nested': [1, 'a', true, null],
          };
        default:
          return g.string(maxLen: 40);
      }
    }

    Map<String, dynamic> jitterMap(PropGen g, Map<String, dynamic> base) => {
      for (final e in base.entries) e.key: jitter(g, 0),
      'extra_${g.intIn(0, 9)}': jitter(g, 0),
    };

    final opBase = {
      'id': 'op-1',
      'kind': 'start',
      'target': 'vm1',
      'state': 'running',
      'startedAt': 1700000000000,
      'occurrences': 1,
      'targetKind': 'vm',
      'progress': 0.5,
    };
    final eventBase = {
      'seq': 1,
      'event': 'vm.stopped',
      'vm': 'vm1',
      'pid': 4242,
      'ts': '2024-01-01T00:00:00Z',
      'data': {'exit': 0},
    };
    final notifBase = {
      'enabled': true,
      'mutedUntilMs': 0,
      'kinds': {'vmStopped': true},
    };

    propertyTest('fromJson surfaces degrade instead of throwing', (g) {
      expectTotal(g, () {
        OperationHistoryEntry.fromJson(jitterMap(g, opBase));
        VmEvent.tryParse(jsonEncode(jitterMap(g, eventBase)));
        NotificationSettings.fromJson(jitterMap(g, notifBase));
        RetrySpec.fromJson(jitter(g, 0));
        OperationHistoryEntry.fromJson(
          jsonDecode(jsonEncode(jitterMap(g, opBase))) as Map<String, dynamic>,
        );
      }, 'case=${g.caseIndex}');
    });
  });
}
