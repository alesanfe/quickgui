import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../support/fakes/fake_preferences_repository.dart';
import '../../support/fakes/fake_virtualization_backend.dart';

VmStats _stats() => const VmStats({});

/// Spawns a real process whose /proc entry the sampler's jiffies
/// reader can see — a busy loop so utime+stime accumulate between
/// rounds (an idle `sleep` sits at 0 jiffies and the prevJiffies>0
/// guard would keep CPU% null even when resolution works).
Future<Process> _spawnBusy() => Process.start('sh', [
  '-c',
  'while :; do :; done',
], mode: ProcessStartMode.detached);

void main() {
  test(
    'per-VM sampler re-resolves the QEMU pid after the VM restarts',
    () async {
      // The sampler resolves the QEMU pid once and keeps it for the
      // whole stream. A restart between rounds replaces the process
      // under the same VM name — without re-resolution /proc/<pid>/stat
      // reads null forever and CPU% dies stuck at '—'.
      final p1 = await _spawnBusy();
      final histDir = Directory.systemTemp.createTempSync('qg_metrics_');
      addTearDown(() => histDir.deleteSync(recursive: true));
      File('${histDir.path}/vm1.conf').writeAsStringSync('guest_os="x"\n');
      final conf = '${histDir.path}/vm1.conf';
      final backend = FakeVirtualizationBackend()
        ..vmStatsByTarget[conf] = _stats()
        ..states = {
          'vm1': {'name': 'vm1', 'state': 'running', 'pid': p1.pid},
        };
      final c = ProviderContainer(
        overrides: [
          backendProvider.overrideWithValue(backend),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository()..store[prefRefreshIntervalSeconds] = 2,
          ),
        ],
      );
      addTearDown(c.dispose);

      // One entry per emission — the newest sample each yield.
      final lastSamples = <VmSample>[];
      final sub = c.listen(vmStatsSamplerProvider(conf), (_, next) {
        final v = next.value;
        if (v != null && v.isNotEmpty) lastSamples.add(v.last);
      });
      addTearDown(sub.close);

      for (var i = 0; i < 200 && lastSamples.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(
        lastSamples.length,
        greaterThanOrEqualTo(2),
        reason: 'two rounds needed — the second baselines jiffies',
      );

      // Restart: p1 dies, a new QEMU process appears under the same
      // name. The sampler must not keep reading the dead pid.
      p1.kill();
      final p2 = await _spawnBusy();
      addTearDown(p2.kill);
      backend.states['vm1'] = {
        'name': 'vm1',
        'state': 'running',
        'pid': p2.pid,
      };

      // Next two rounds: the first re-baselines against the new
      // process, the second must report CPU%.
      for (var i = 0; i < 200 && lastSamples.length < 4; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(
        lastSamples.length,
        greaterThanOrEqualTo(4),
        reason: 'expected at least four samples',
      );
      expect(
        lastSamples.last.cpuPercent,
        isNotNull,
        reason:
            'a restarted VM must get its new QEMU pid resolved — '
            'CPU% stuck at null means the dead pid stayed cached',
      );
    },
    timeout: const Timeout(Duration(minutes: 1)),
  );
}
