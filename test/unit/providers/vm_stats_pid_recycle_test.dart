import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';
import 'package:quickgui/infrastructure/process/process_fingerprint.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../support/fakes/fake_preferences_repository.dart';
import '../../support/fakes/fake_virtualization_backend.dart';

VmStats _stats() => const VmStats({});

void main() {
  test('sampler drops the jiffies baseline when the pid is recycled', () async {
    // A kernel can hand the SAME pid to a new process. The cached
    // (pid, fingerprint) pair then resolves to a different identity
    // — pid equality alone must not keep the dead process's
    // jiffies baseline, or the transition sample reports a garbage
    // (usually hugely negative) CPU% instead of null.
    const pid = 424242;
    var phase = 0; // 0 = first QEMU incarnation, 1 = recycled pid
    var calls = 0;
    ProcessFingerprint.debugReadOverride = (p) {
      calls++;
      // Phase 0 burned ~50k jiffies; the recycled process starts
      // near zero — without a baseline reset the delta is ~-50k.
      return ProcessFingerprint(
        pid: p,
        startTime: phase == 0 ? 1000 : 2000,
        exe: 'qemu-system-x86',
        cpuJiffies: (phase == 0 ? 50000 : 100) + calls,
      );
    };
    addTearDown(() => ProcessFingerprint.debugReadOverride = null);

    final histDir = Directory.systemTemp.createTempSync('qg_recycle_');
    addTearDown(() => histDir.deleteSync(recursive: true));
    File('${histDir.path}/vm1.conf').writeAsStringSync('guest_os="x"\n');
    final conf = '${histDir.path}/vm1.conf';
    final backend = FakeVirtualizationBackend()
      ..vmStatsByTarget[conf] = _stats()
      ..states = {
        'vm1': {'name': 'vm1', 'state': 'running', 'pid': pid},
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

    // One VmSample per emission — the newest sample of each yield.
    final emitted = <VmSample>[];
    final sub = c.listen(vmStatsSamplerProvider(conf), (_, next) {
      final v = next.value;
      if (v != null && v.isNotEmpty) emitted.add(v.last);
    });
    addTearDown(sub.close);

    // Two phase-0 rounds: baseline, then a normal CPU% sample.
    for (var i = 0; i < 200 && emitted.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(
      emitted.length,
      greaterThanOrEqualTo(2),
      reason: 'two rounds needed before the pid is recycled',
    );
    expect(emitted.last.cpuPercent, isNotNull);

    // The kernel recycles the pid: same number, new incarnation.
    final before = emitted.length;
    phase = 1;
    for (var i = 0; i < 200 && emitted.length <= before; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(
      emitted.length,
      greaterThan(before),
      reason: 'expected a sample after the pid was recycled',
    );
    final transition = emitted[before];
    expect(
      transition.cpuPercent,
      isNull,
      reason:
          'a recycled pid must reset the jiffies baseline — got '
          '${transition.cpuPercent}% (delta against the dead '
          "process's counters)",
    );
  }, timeout: const Timeout(Duration(minutes: 1)));
}
