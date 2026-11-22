import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/window_visibility_provider.dart';

import '../../support/fakes/fake_preferences_repository.dart';
import '../../support/fakes/fake_virtualization_backend.dart';

class _CountingBackend extends FakeVirtualizationBackend {
  int calls = 0;

  @override
  Future<VmStats?> vmStats(String target) async {
    calls++;
    return const VmStats({
      'cpus': {
        'return': [<String, Object?>{}],
      },
    });
  }
}

void main() {
  test(
    'QA-05: sampler backs off while the window is hidden, resumes on show',
    () async {
      final backend = _CountingBackend();
      final prefs = FakePreferencesRepository()
        ..store[prefRefreshIntervalSeconds] = 2;
      final tmp = Directory.systemTemp.createTempSync('qg_bp');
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
      final sub = c.listen(vmStatsSamplerProvider(conf), (_, _) {});
      addTearDown(sub.close);

      // First sample always lands — the card needs initial data.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(backend.calls, greaterThanOrEqualTo(1));
      final atHide = backend.calls;

      c.read(windowHiddenProvider.notifier).apply(hidden: true);
      await Future<void>.delayed(const Duration(seconds: 3)); // >1 interval
      expect(backend.calls, atHide, reason: 'hidden window still polled');

      c.read(windowHiddenProvider.notifier).apply(hidden: false);
      await Future<void>.delayed(const Duration(seconds: 3));
      expect(backend.calls, greaterThan(atHide), reason: 'no resume');
    },
  );
}
