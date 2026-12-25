import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/guest_scheduler.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../support/fakes/fake_preferences_repository.dart';
import '../../support/fakes/fake_virtualization_backend.dart';

/// Backend whose guestExec parks on a gate — keeps a tick's per-schedule
/// await in flight so a concurrent setSchedules can interleave.
class _GatedGuestBackend extends FakeVirtualizationBackend {
  final gate = Completer<void>();
  int calls = 0;

  @override
  Future<GuestExecResult?> guestExec(
    String confPath,
    List<String> argv, {
    bool shell = false,
  }) async {
    calls++;
    await gate.future;
    return null;
  }
}

/// A preferences repo whose reads always fail — models a store IO
/// error while the provider's initial load is in flight.
class _ThrowingReadPreferences extends FakePreferencesRepository {
  @override
  Future<Object?> get(String key) async =>
      throw StateError('prefs read failed');
}

void main() {
  test('tick survives a preferences read failure during load', () async {
    // `_load` awaits the prefs read outside its try — a store failure
    // leaves `_loaded` in error, and `tick` (called unawaited once a
    // minute by the manager) rethrows it as an unhandled async error.
    final prefs = _ThrowingReadPreferences();
    final c = ProviderContainer(
      overrides: [preferencesRepositoryProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    c.read(guestSchedulerProvider);
    await expectLater(
      c.read(guestSchedulerProvider.notifier).tick(const {}),
      completes,
    );
  });

  test('load keeps valid VMs when one entry is corrupt', () async {
    // A single non-list value in the pref map must not abort the whole
    // load — otherwise every other VM's schedules silently vanish, and
    // the next _save would erase them from preferences for good.
    final prefs = FakePreferencesRepository();
    prefs.store[prefVmGuestSchedules] = jsonEncode({
      'good-vm': [
        {'cmd': 'ls', 'min': 5, 'on': true},
      ],
      'bad-vm': 'corrupt-not-a-list',
    });
    final c = ProviderContainer(
      overrides: [preferencesRepositoryProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);
    c.read(guestSchedulerProvider);
    await c.read(guestSchedulerProvider.notifier).tick(const {});
    final state = c.read(guestSchedulerProvider);
    expect(state['good-vm'], hasLength(1));
    expect(state['good-vm']!.single.command, 'ls');
  });

  test(
    'a schedule edit during a tick is not overwritten by stale state',
    () async {
      // tick() builds `next` from the schedule list captured before its
      // guestExec awaits; the write-back `{...state, key: next}` then
      // clobbers any setSchedules that landed mid-flight — the user's
      // edit silently reverts and the fired schedule loses its stamp.
      final backend = _GatedGuestBackend();
      final prefs = FakePreferencesRepository();
      final c = ProviderContainer(
        overrides: [
          preferencesRepositoryProvider.overrideWithValue(prefs),
          backendProvider.overrideWithValue(backend),
        ],
      );
      addTearDown(c.dispose);
      final notifier = c.read(guestSchedulerProvider.notifier);
      c.read(guestSchedulerProvider);
      await notifier.setSchedules('vm1', [
        const GuestSchedule(command: 'ls', intervalMin: 5),
      ]);

      final tick = notifier.tick({'vm1': '/pool/vm1/vm1.conf'});
      // Wait until the due schedule's guestExec is parked on the gate.
      while (backend.calls == 0) {
        await Future<void>.delayed(const Duration(milliseconds: 1));
      }
      await notifier.setSchedules('vm1', [
        const GuestSchedule(command: 'uptime', intervalMin: 9),
      ]);
      backend.gate.complete();
      await tick;

      final schedules = c.read(guestSchedulerProvider)['vm1']!;
      expect(schedules.map((s) => s.command), ['uptime']);
    },
  );

  test(
    'duplicate commands at different intervals stamp only the fired one',
    () async {
      // Regression: firedAt was keyed by command string — the twin
      // that never executed inherited the stamp and its interval
      // silently restarted.
      final backend = FakeVirtualizationBackend();
      final prefs = FakePreferencesRepository();
      final c = ProviderContainer(
        overrides: [
          preferencesRepositoryProvider.overrideWithValue(prefs),
          backendProvider.overrideWithValue(backend),
        ],
      );
      addTearDown(c.dispose);
      final notifier = c.read(guestSchedulerProvider.notifier);
      // The twin ran an hour ago — inside its 1440-minute interval,
      // so it is not due. Its stamp must survive the tick unchanged.
      final twinStamp = DateTime.now().subtract(const Duration(hours: 1));
      await notifier.setSchedules('vm1', [
        const GuestSchedule(command: 'backup.sh', intervalMin: 60),
        GuestSchedule(
          command: 'backup.sh',
          intervalMin: 1440,
          lastRun: twinStamp,
        ),
      ]);
      await notifier.tick(const {'vm1': '/pool/vm1.conf'});
      final schedules = c.read(guestSchedulerProvider)['vm1']!;
      expect(schedules[0].lastRun, isNotNull, reason: 'the fired one stamps');
      expect(
        schedules[1].lastRun,
        twinStamp,
        reason: 'the twin that never fired keeps its original stamp',
      );
    },
  );
}
