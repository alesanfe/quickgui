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

/// `vmStats` throws for every AppFailure that isn't
/// VM_MUST_BE_RUNNING (QMP hiccup, spawn error, transport reset) —
/// a transient failure must skip the round, not kill the metrics
/// stream. "VM stopped" (null) still ends it, by contract.
class _FlakyBackend extends FakeVirtualizationBackend {
  int calls = 0;

  @override
  Future<VmStats?> vmStats(String target) async {
    calls++;
    if (calls == 1) throw StateError('QMP socket reset');
    return const VmStats({
      'cpus': {
        'return': [<String, Object?>{}],
      },
    });
  }
}

void main() {
  test(
    'a throwing vmStats skips the round instead of killing the stream',
    () async {
      final backend = _FlakyBackend();
      final prefs = FakePreferencesRepository()
        ..store[prefRefreshIntervalSeconds] = 2;
      final tmp = Directory.systemTemp.createTempSync('qg_probe');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final vmDir = Directory('${tmp.path}/vm1')..createSync();
      final conf = '${vmDir.path}/vm1.conf';
      File(conf).writeAsStringSync('guest_os="linux"\n');

      final c = ProviderContainer(
        overrides: [
          backendProvider.overrideWithValue(backend),
          preferencesRepositoryProvider.overrideWithValue(prefs),
        ],
      );
      addTearDown(c.dispose);
      final states = <AsyncValue<List<VmSample>>>[];
      final sub = c.listen(
        vmStatsSamplerProvider(conf),
        (_, next) => states.add(next),
      );
      addTearDown(sub.close);

      // Two sample rounds at the 2 s floor — round 1 throws, round 2
      // must still land for the stream to be alive.
      await Future<void>.delayed(const Duration(seconds: 5));
      expect(
        backend.calls,
        greaterThanOrEqualTo(2),
        reason: 'stream died on the first vmStats throw',
      );
      expect(
        states.whereType<AsyncError<List<VmSample>>>(),
        isEmpty,
        reason: 'transient probe failure surfaced as stream error',
      );
    },
  );
}
