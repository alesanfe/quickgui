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

VmStats _stats({
  num rd = 0,
  num wr = 0,
  num rx = 0,
  num tx = 0,
  num balloon = 0,
}) => VmStats({
  'block': {
    'return': [
      {
        'stats': {'rd_bytes': rd, 'wr_bytes': wr},
      },
    ],
  },
  'net': {
    'return': [
      {
        'provider': 'netdev',
        'stats': {'rx-bytes': rx, 'tx-bytes': tx},
      },
    ],
  },
  'memory': {
    'return': {'actual': balloon},
  },
});

LibraryMachine _machine(String name, {String state = 'running'}) =>
    LibraryMachine(
      name: name,
      confPath: '/pool/$name.conf',
      state: state,
      values: const {},
    );

void main() {
  test('fleet sampler sums running VMs and skips non-reporting ones', () async {
    final backend = FakeVirtualizationBackend()
      ..vmStatsByTarget['/pool/vm1'] = _stats(balloon: 1 << 30)
      ..vmStatsByTarget['/pool/vm2'] = _stats(balloon: 2 << 30)
    // vm3 reports no stats — excluded, not zeroed.
    ;
    final c = ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(backend),
        vmLibraryProvider.overrideWith(
          (_) async => [
            _machine('vm1'),
            _machine('vm2'),
            _machine('vm3'),
            _machine('vm4', state: 'stopped'),
          ],
        ),
        preferencesRepositoryProvider.overrideWithValue(
          FakePreferencesRepository()..store[prefRefreshIntervalSeconds] = 10,
        ),
      ],
    );
    addTearDown(c.dispose);

    final ticks = <FleetTick>[];
    final sub = c.listen(fleetStatsProvider, (_, next) {
      final v = next.value;
      if (v != null) ticks.addAll(v);
    });
    addTearDown(sub.close);

    // First tick lands immediately — wait for the first emission.
    for (var i = 0; i < 100 && ticks.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(ticks, isNotEmpty);
    final tick = ticks.last;
    expect(tick.vms, 2);
    expect(tick.sample.balloonBytes, (1 << 30) + (2 << 30));
    // No per-VM baseline yet — rates/cpu are honestly null, not 0.
    expect(tick.sample.diskReadBps, isNull);
    expect(tick.sample.cpuPercent, isNull);
  });

  test('second tick reports counter deltas as rates', () async {
    const rd = 1000;
    final backend = FakeVirtualizationBackend()
      ..vmStatsByTarget['/pool/vm1'] = _stats(rd: rd);
    final c = ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(backend),
        vmLibraryProvider.overrideWith((_) async => [_machine('vm1')]),
        preferencesRepositoryProvider.overrideWithValue(
          FakePreferencesRepository()..store[prefRefreshIntervalSeconds] = 10,
        ),
      ],
    );
    addTearDown(c.dispose);

    final ticks = <FleetTick>[];
    final sub = c.listen(fleetStatsProvider, (_, next) {
      final v = next.value;
      if (v != null) ticks.addAll(v);
    });
    addTearDown(sub.close);

    for (var i = 0; i < 100 && ticks.isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(ticks, hasLength(1));
    // Bump the cumulative counter, wait out the 10 s fleet cadence.
    backend.vmStatsByTarget['/pool/vm1'] = _stats(rd: rd + 5000);
    for (var i = 0; i < 300 && ticks.length < 2; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    expect(ticks.length, greaterThanOrEqualTo(2));
    final rate = ticks.last.sample.diskReadBps;
    expect(rate, isNotNull);
    expect(rate, greaterThan(0));
    // ~5000 B over a ~10 s cadence — loose bound for clock jitter.
    expect(rate, lessThan(1000));
  });

  test(
    'same-named VMs in different pools keep separate rate baselines',
    () async {
      // Pool dirs are independent — 'alpine.conf' can exist in two of
      // them. vmStats is invoked per confPath, so the delta baselines
      // must be keyed the same way: by bare name they collide and one
      // VM's cumulative counters get differenced against the other's.
      final backend = FakeVirtualizationBackend()
        ..vmStatsByTarget['/poolA/alpine'] = _stats(rd: 1000)
        ..vmStatsByTarget['/poolB/alpine'] = _stats(rd: 5000);
      LibraryMachine m(String pool) => LibraryMachine(
        name: 'alpine',
        confPath: '$pool/alpine.conf',
        state: 'running',
        values: const {},
      );
      final c = ProviderContainer(
        overrides: [
          backendProvider.overrideWithValue(backend),
          vmLibraryProvider.overrideWith(
            (_) async => [m('/poolA'), m('/poolB')],
          ),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository()..store[prefRefreshIntervalSeconds] = 10,
          ),
        ],
      );
      addTearDown(c.dispose);

      final ticks = <FleetTick>[];
      final sub = c.listen(fleetStatsProvider, (_, next) {
        final v = next.value;
        if (v != null) ticks.addAll(v);
      });
      addTearDown(sub.close);

      for (var i = 0; i < 100 && ticks.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(ticks, hasLength(1));
      // A +10000, B +1000 → the honest fleet delta is 11000 B over the
      // ~10 s cadence ≈ 1050–1100 B/s. Name-keyed baselines instead
      // difference across VMs: ~670 B/s (only one delta survives) or
      // ~1430 B/s (a cross-VM delta) depending on write order.
      backend.vmStatsByTarget['/poolA/alpine'] = _stats(rd: 11000);
      backend.vmStatsByTarget['/poolB/alpine'] = _stats(rd: 6000);
      for (var i = 0; i < 300 && ticks.length < 2; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
      expect(ticks.length, greaterThanOrEqualTo(2));
      final rate = ticks.last.sample.diskReadBps;
      expect(rate, isNotNull);
      expect(rate, greaterThan(950));
      expect(rate, lessThan(1150));
    },
  );
}
