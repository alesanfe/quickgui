import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/features/machines/providers/vm_idle_watcher.dart';

import '../../support/fakes/fake_virtualization_backend.dart';

/// Spawns a real process so `/proc/<pid>/stat` answers the watcher's
/// jiffies read — a busy loop so utime+stime move between ticks.
Future<Process> _spawnBusy() => Process.start('sh', [
  '-c',
  'while :; do :; done',
], mode: ProcessStartMode.detached);

void main() {
  test('idle watcher re-resolves the QEMU pid after the VM restarts', () async {
    // The watcher caches the resolved pid inside VmIdleSample. A
    // restart replaces the QEMU process under the same VM name — a
    // cached dead pid makes the watcher permanently blind to the new
    // process (j null forever), so auto-pause silently stops firing.
    final p1 = await _spawnBusy();
    final backend = FakeVirtualizationBackend()
      ..states = {
        'vm1': {'name': 'vm1', 'state': 'running', 'pid': p1.pid},
      };
    final c = ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(backend),
        trackedBackendProvider.overrideWithValue(backend),
      ],
    );
    addTearDown(c.dispose);

    final watcher = c.read(vmIdleWatcherProvider.notifier);
    final running = {'vm1': '/pool/vm1.conf'};

    // Tick 1: resolves p1's pid and baselines its jiffies.
    await watcher.tick(running, 5);
    expect(c.read(vmIdleWatcherProvider)['vm1']?.pid, p1.pid);

    // Restart: p1 dies, p2 is the new QEMU process for the same VM.
    p1.kill();
    final p2 = await _spawnBusy();
    addTearDown(p2.kill);
    backend.states['vm1'] = {'name': 'vm1', 'state': 'running', 'pid': p2.pid};

    // Tick 2 with the dead pid cached: /proc read fails — the record
    // must drop the stale pid so the next tick re-resolves.
    await watcher.tick(running, 5);
    // Tick 3: must resolve p2 and start measuring it again.
    await watcher.tick(running, 5);

    expect(
      c.read(vmIdleWatcherProvider)['vm1']?.pid,
      p2.pid,
      reason:
          'a restarted VM must get its new QEMU pid resolved — '
          'a cached dead pid leaves the watcher unable to measure '
          '(or pause) the machine ever again',
    );
  }, timeout: const Timeout(Duration(minutes: 1)));

  test('one failing inspection does not sink the whole tick', () async {
    // inspectVirtualMachine spawns the backend — a transient failure
    // for one VM must not abort the tick, or auto-pause silently stops
    // working for every machine until the failure clears.
    final backend = FakeVirtualizationBackend()
      ..states = {
        'vm-ok': {'name': 'vm-ok', 'state': 'running', 'pid': 0},
        'vm-bad': {'name': 'vm-bad', 'state': 'running', 'pid': 0},
      }
      ..inspectThrows.add('vm-bad');
    final c = ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(backend),
        trackedBackendProvider.overrideWithValue(backend),
      ],
    );
    addTearDown(c.dispose);

    await c.read(vmIdleWatcherProvider.notifier).tick({
      'vm-ok': '/pool/vm-ok.conf',
      'vm-bad': '/pool/vm-bad.conf',
    }, 5);

    final samples = c.read(vmIdleWatcherProvider);
    expect(
      samples.containsKey('vm-ok'),
      isTrue,
      reason:
          'a healthy VM must still be sampled when a sibling '
          'inspection fails',
    );
  });
}
