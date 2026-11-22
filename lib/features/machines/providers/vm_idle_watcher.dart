import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/features/machines/application/structured_or_legacy.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';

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
      if (pid == 0) {
        pid =
            (await ref.read(backendProvider).inspectVirtualMachine(vm)).pid ??
            0;
      }
      final j = pid > 0 ? _jiffies(pid) : null;
      if (j == null) {
        rec = VmIdleSample(pid: pid); // can't measure — reset the streak
      } else if (rec.jiffies > 0 && j - rec.jiffies < _idleJiffiesPerMin) {
        rec = VmIdleSample(pid: pid, jiffies: j, idleMin: rec.idleMin + 1);
      } else {
        rec = VmIdleSample(pid: pid, jiffies: j);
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

  int? _jiffies(int pid) {
    try {
      final s = File('/proc/$pid/stat').readAsStringSync();
      final f = s.substring(s.lastIndexOf(')') + 2).split(' ');
      return int.parse(f[11]) + int.parse(f[12]);
    } catch (_) {
      return null;
    }
  }
}

class VmIdleSample {
  const VmIdleSample({this.pid = 0, this.jiffies = 0, this.idleMin = 0});
  final int pid;
  final int jiffies;
  final int idleMin;
}

final vmIdleWatcherProvider =
    NotifierProvider<VmIdleWatcher, Map<String, VmIdleSample>>(
      VmIdleWatcher.new,
    );
