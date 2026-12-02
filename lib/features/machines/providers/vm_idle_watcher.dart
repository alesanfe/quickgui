import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/machines/application/structured_or_legacy.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/infrastructure/process/process_fingerprint.dart';

/// LIFE-03: auto-pause idle VMs. Each manager tick hands the running
/// set to `tick`; a VM whose QEMU process burns under the per-minute
/// jiffies threshold for `idleMinutes` consecutive ticks is paused.
/// Threshold is process CPU (all threads) — honest host-side idleness;
/// guest-internal activity (disk, net) is intentionally out of scope.
class VmIdleWatcher extends Notifier<Map<String, VmIdleSample>> {
  /// Jiffies consumed over ~60 s below this count ≈ <1% of one CPU.
  static const _idleJiffiesPerMin = 60;

  @override
  Map<String, VmIdleSample> build() => const {};

  /// Called once a minute by the manager with the live running set.
  /// [idleMinutes] 0 disables the feature.
  Future<void> tick(Map<String, String> running, int idleMinutes) async {
    if (idleMinutes < 1) {
      if (state.isNotEmpty) state = const {};
      return;
    }
    final next = Map<String, VmIdleSample>.of(state);
    next.removeWhere((vm, _) => !running.containsKey(vm));
    for (final vm in running.keys) {
      var rec = next[vm] ?? const VmIdleSample();
      var pid = rec.pid;
      var fp = ProcessFingerprint.read(pid);
      // Trust the cached pid while its fingerprint validates; a record
      // without one yet (fresh resolve, or pre-QG-006 samples) trusts a
      // readable pid once and captures the fingerprint below.
      final trusted =
          fp != null &&
          (rec.startTime == 0 ||
              (fp.startTime == rec.startTime && fp.exe == rec.exe));
      if (!trusted) {
        // Never seen, dead, or a recycled pid — a QEMU restart between
        // ticks swaps the process under the same name; keeping the
        // stale pid here would leave the watcher permanently blind to
        // the new process (or worse, measure a foreign one).
        // `running[vm]` carries the pool-resolved conf path — inspect
        // needs its stem so pooled VMs resolve outside the primary dir.
        // A backend failure for one VM must not abort the whole tick —
        // it is treated as unmeasurable, same as a dead pid.
        try {
          pid =
              (await ref
                      .read(backendProvider)
                      .inspectVirtualMachine(
                        p.withoutExtension(running[vm] ?? '$vm.conf'),
                      ))
                  .pid ??
              0;
        } catch (_) {
          pid = 0;
        }
        fp = ProcessFingerprint.read(pid);
      }
      final j = fp?.cpuJiffies;
      if (fp == null || j == null) {
        // Can't measure — reset the streak AND the pid.
        rec = const VmIdleSample();
      } else if (rec.jiffies > 0 && j - rec.jiffies < _idleJiffiesPerMin) {
        rec = VmIdleSample(
          pid: pid,
          jiffies: j,
          idleMin: rec.idleMin + 1,
          startTime: fp.startTime,
          exe: fp.exe,
        );
      } else {
        rec = VmIdleSample(
          pid: pid,
          jiffies: j,
          startTime: fp.startTime,
          exe: fp.exe,
        );
      }
      next[vm] = rec;
      if (rec.idleMin >= idleMinutes) {
        next.remove(vm);
        try {
          await runVmActionOrLegacy(ref.read(trackedBackendProvider), 'pause', [
            '--vm',
            running[vm] ?? '$vm.conf',
            '--pause',
          ]);
        } catch (_) {
          /* the journal records the failure */
        }
      }
    }
    state = next;
  }
}

class VmIdleSample {
  const VmIdleSample({
    this.pid = 0,
    this.jiffies = 0,
    this.idleMin = 0,
    this.startTime = 0,
    this.exe = '',
  });
  final int pid;
  final int jiffies;
  final int idleMin;

  /// QG-006: the pid's captured identity — kernel start time plus exe
  /// name — so a recycled pid never validates as "the same process".
  final int startTime;
  final String exe;
}

final vmIdleWatcherProvider =
    NotifierProvider<VmIdleWatcher, Map<String, VmIdleSample>>(
      VmIdleWatcher.new,
    );
