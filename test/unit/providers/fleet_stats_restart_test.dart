import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../support/fakes/fake_preferences_repository.dart';
import '../../support/fakes/fake_virtualization_backend.dart';

VmStats _stats({num rd = 0, num wr = 0}) => VmStats({
  'block': {
    'return': [
      {
        'stats': {'rd_bytes': rd, 'wr_bytes': wr},
      },
    ],
  },
});

LibraryMachine _machine(String name) => LibraryMachine(
  name: name,
  confPath: '/pool/$name.conf',
  state: 'running',
  values: const {},
);

/// Spawns a real process whose /proc entry the sampler's jiffies
/// reader can see — a busy loop so utime+stime accumulate between
/// ticks (an idle `sleep` sits at 0 jiffies and the pj>0 guard would
/// keep CPU% null even when resolution works).
Future<Process> _spawnBusy() => Process.start('sh', [
  '-c',
  'while :; do :; done',
], mode: ProcessStartMode.detached);

void main() {
  test(
    'fleet sampler re-resolves the QEMU pid after the VM restarts',
    () async {
      // Tick 1 caches the pid + jiffies baseline for the running VM.
      // A restart replaces the QEMU process — same VM name, new pid.
      // The sampler must drop the dead pid and pick the new one up;
      // otherwise CPU% stays '—' (or worse, mixes two processes'
      // counters) for the rest of the session.
      final p1 = await _spawnBusy();
      final c = ProviderContainer(
        overrides: [
          backendProvider.overrideWithValue(
            FakeVirtualizationBackend()
              ..vmStatsByTarget['/pool/vm1'] = _stats()
              ..states = {
                'vm1': {'name': 'vm1', 'state': 'running', 'pid': p1.pid},
              },
          ),
          vmLibraryProvider.overrideWith((_) async => [_machine('vm1')]),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository()..store[prefRefreshIntervalSeconds] = 10,
          ),
        ],
      );
      addTearDown(c.dispose);
      final backend = c.read(backendProvider) as FakeVirtualizationBackend;

      // One entry per emission — the newest tick of each yield, so
      // [lastTicks] indexes actual tick rounds rather than the
      // append-only window the provider re-emits whole.
      final lastTicks = <FleetTick>[];
      final sub = c.listen(fleetStatsProvider, (_, next) {
        final v = next.value;
        if (v != null && v.isNotEmpty) lastTicks.add(v.last);
      });
      addTearDown(sub.close);

      for (var i = 0; i < 100 && lastTicks.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(lastTicks, isNotEmpty, reason: 'first tick should emit');

      // VM restarts between ticks: p1 dies, a new QEMU process (p2)
      // appears under the same name.
      p1.kill();
      final p2 = await _spawnBusy();
      addTearDown(p2.kill);
      backend.states['vm1'] = {
        'name': 'vm1',
        'state': 'running',
        'pid': p2.pid,
      };
      backend.vmStatsByTarget['/pool/vm1'] = _stats(rd: 4000);

      // Two more ticks at the 10 s fleet cadence: the first one after
      // the restart re-baselines the jiffies delta, the next one must
      // report CPU% against the new process.
      for (var i = 0; i < 600 && lastTicks.length < 3; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(
        lastTicks.length,
        greaterThanOrEqualTo(3),
        reason: 'expected at least three fleet ticks',
      );
      expect(
        lastTicks.last.sample.cpuPercent,
        isNotNull,
        reason:
            'a restarted VM must get its new QEMU pid resolved — '
            'CPU% stuck at null means the dead pid stayed cached',
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );

  test(
    'fleet sampler never reports negative rates after a counter reset',
    () async {
      // A QEMU restart between ticks resets the QMP block/netdev
      // counters to ~0 while the VM stays 'running' — `prev` still
      // holds the pre-restart totals, so the raw delta goes hugely
      // negative and the dashboard would plot <0 B/s. Rates are
      // cumulative-monotonic: a negative delta means "reset", not a
      // rate — the tick must report null, not a negative number.
      final c = ProviderContainer(
        overrides: [
          backendProvider.overrideWithValue(
            FakeVirtualizationBackend()
              ..vmStatsByTarget['/pool/vm1'] = _stats(rd: 1000000000),
          ),
          vmLibraryProvider.overrideWith((_) async => [_machine('vm1')]),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository()..store[prefRefreshIntervalSeconds] = 10,
          ),
        ],
      );
      addTearDown(c.dispose);

      final lastTicks = <FleetTick>[];
      final sub = c.listen(fleetStatsProvider, (_, next) {
        final v = next.value;
        if (v != null && v.isNotEmpty) lastTicks.add(v.last);
      });
      addTearDown(sub.close);

      // Tick 1: baseline totals (~1 GB read). Tick 2 lands ~10 s
      // later with the counters reset to ~0 — the restart window.
      for (var i = 0; i < 100 && lastTicks.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(lastTicks, isNotEmpty, reason: 'first tick should emit');
      (c.read(
        backendProvider,
      ) as FakeVirtualizationBackend).vmStatsByTarget['/pool/vm1'] = _stats(
        rd: 1000,
      );

      for (var i = 0; i < 600 && lastTicks.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(
        lastTicks.length,
        greaterThanOrEqualTo(2),
        reason: 'expected at least two fleet ticks',
      );
      final bps = lastTicks.last.sample.diskReadBps;
      expect(
        bps == null || bps >= 0,
        isTrue,
        reason:
            'a counter reset must not surface as a negative rate — '
            'got $bps B/s',
      );
    },
    timeout: const Timeout(Duration(minutes: 2)),
  );
}
