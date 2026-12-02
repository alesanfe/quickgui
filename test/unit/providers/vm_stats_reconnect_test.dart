import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../support/fakes/fake_preferences_repository.dart';
import '../../support/fakes/fake_virtualization_backend.dart';

/// Reports a persistently failed remote disk; the reconnect attempt
/// result is configurable.
class _FailingDiskBackend extends FakeVirtualizationBackend {
  _FailingDiskBackend({this.reconnectExit = 1});
  final int reconnectExit;

  @override
  Future<VmStats?> vmStats(String target) async => const VmStats({
    'blockio': {
      'return': [
        <String, Object?>{
          'device': 'drive0',
          'inserted': {'io-status': 'failed', 'node-name': '#block1'},
        },
      ],
    },
  });

  @override
  Future<ProcResult> reconnectDisks(String target) async {
    reconnectCalls.add(target);
    return ProcResult(reconnectExit, '', '');
  }
}

ProviderContainer _container(FakeVirtualizationBackend b, Directory tmp) =>
    ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(b),
        preferencesRepositoryProvider.overrideWithValue(
          FakePreferencesRepository()..store[prefRefreshIntervalSeconds] = 2,
        ),
      ],
    );

void main() {
  late Directory tmp;
  setUp(() {
    tmp = Directory.systemTemp.createTempSync('qg_recon');
    Directory('${tmp.path}/vm1').createSync();
    File('${tmp.path}/vm1/vm1.conf').writeAsStringSync('guest_os="linux"\n');
  });
  tearDown(() => tmp.deleteSync(recursive: true));

  test(
    'STO-10: first failed io-status triggers one reconnect; failures back off',
    () async {
      final backend = _FailingDiskBackend();
      final c = _container(backend, tmp);
      addTearDown(c.dispose);
      final sub = c.listen(
        vmStatsSamplerProvider('${tmp.path}/vm1/vm1.conf'),
        (_, _) {},
      );
      addTearDown(sub.close);

      // Two+ sample intervals pass — the first detection reconnects at
      // once, then the 30s backoff suppresses further attempts.
      await Future<void>.delayed(const Duration(seconds: 5));
      expect(backend.reconnectCalls, ['${tmp.path}/vm1/vm1']);
    },
  );

  test('a successful reopen still waits out the io-status grace', () async {
    final backend = _FailingDiskBackend(reconnectExit: 0);
    final c = _container(backend, tmp);
    addTearDown(c.dispose);
    final sub = c.listen(
      vmStatsSamplerProvider('${tmp.path}/vm1/vm1.conf'),
      (_, _) {},
    );
    addTearDown(sub.close);

    // Success grants a 10s grace — still failed io-status within it
    // must not reopen once per interval.
    await Future<void>.delayed(const Duration(seconds: 5));
    expect(backend.reconnectCalls, ['${tmp.path}/vm1/vm1']);
  });
}
