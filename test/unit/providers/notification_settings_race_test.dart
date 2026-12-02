import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/notifications/providers/notification_providers.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../support/fakes/fake_preferences_repository.dart';

/// A preferences repo whose `get` parks on [gate] and then returns
/// [stale] — models the in-flight read a real store performs while a
/// mutation's `set` lands in between: the load resolves with the
/// pre-mutation document. (`getAs` is an extension that delegates to
/// `get`, so `get` is the seam to hold.)
class _StaleReadPreferences extends FakePreferencesRepository {
  final Completer<void> gate = Completer<void>();
  Object? stale;

  /// Per-key overrides — consulted before [stale] so multi-key stores
  /// (UiPreferences) can model a full pre-mutation snapshot.
  final Map<String, Object?> staleByKey = {};

  @override
  Future<Object?> get(String key) async {
    await gate.future;
    return staleByKey.containsKey(key) ? staleByKey[key] : stale;
  }
}

void main() {
  test('a mutation during the initial load is not clobbered', () async {
    final prefs = _StaleReadPreferences()
      ..stale = jsonEncode({
        'enabled': true,
        'kinds': <String, bool>{},
        'mutedVms': ['already-muted'],
        'mutedUntilMs': 0,
      });
    final c = ProviderContainer(
      overrides: [preferencesRepositoryProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);

    // First read → build() kicks the load, parked on the gate.
    c.read(notificationSettingsProvider);

    // Mutate while the load is still in flight.
    final mut = c
        .read(notificationSettingsProvider.notifier)
        .setVmMuted('linux', true);

    // The stale read resolves now — it carries the pre-mutation doc.
    prefs.gate.complete();
    await mut;
    await pumpEventQueue();

    final s = c.read(notificationSettingsProvider);
    expect(s.mutedVms, containsAll(['already-muted', 'linux']));
    expect(s.enabled, isTrue);
  });

  test('a ui-preferences mutation during load keeps loaded fields', () async {
    // UiPreferences persists each field under its own key — the stale
    // snapshot carries fontScale=2.0 + highContrast=true. A mutation
    // computed on the default state would persist highContrast=false
    // and the in-flight load would then restore the stale doc.
    final prefs = _StaleReadPreferences()
      ..staleByKey.addAll({prefFontScale: 2.0, prefHighContrast: true});
    final c = ProviderContainer(
      overrides: [preferencesRepositoryProvider.overrideWithValue(prefs)],
    );
    addTearDown(c.dispose);

    c.read(uiPreferencesProvider);
    final mut = c.read(uiPreferencesProvider.notifier).setFontScale(1.5);
    prefs.gate.complete();
    await mut;
    await pumpEventQueue();

    final s = c.read(uiPreferencesProvider);
    expect(s.fontScale, 1.5);
    expect(s.highContrast, isTrue);
  });
}
