import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/catalog/application/load_catalog.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../../support/fakes/fake_preferences_repository.dart';
import '../../../support/fakes/fake_virtualization_backend.dart';

/// QGUI-P1-064: the catalogue refresh policy controller. The catalogue
/// is baked into the quickget binary — refreshes matter when the
/// binary changes mid-session, so the default policy never refreshes
/// in-session and 'daily' gates on the persisted snapshot age.
void main() {
  late FakeVirtualizationBackend backend;
  late FakePreferencesRepository prefs;

  // One minimal well-formed catalogue row: display, os, release,
  // option, downloader.
  const row = ['Ubuntu', 'ubuntu', '24.04', 'desktop', 'curl'];

  ProviderContainer makeContainer() {
    return ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(backend),
        preferencesRepositoryProvider.overrideWithValue(prefs),
      ],
    );
  }

  setUp(() {
    backend = FakeVirtualizationBackend()..catalog = [row];
    prefs = FakePreferencesRepository();
  });

  test('the controller seeds from the bootstrap-provided future', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    // No seed override — the empty default.
    expect(container.read(osCatalogueControllerProvider).future, isNull);
  });

  test('startup policy never refreshes in-session even when stale', () async {
    prefs.store[prefCatalogRefreshPolicy] = 'startup';
    prefs.store[prefCatalogLoadedAt] = 0; // ancient
    final container = makeContainer();
    addTearDown(container.dispose);
    final controller = container.read(osCatalogueControllerProvider.notifier);
    await controller.refreshIfPolicyDue();
    // Never queried the backend — the policy is once-per-launch.
    expect(backend.catalogCalls, 0);
  });

  test(
    'daily policy refreshes when the snapshot is older than a day',
    () async {
      prefs.store[prefCatalogRefreshPolicy] = 'daily';
      prefs.store[prefCatalogLoadedAt] = 0; // 1970 — definitely stale
      final container = makeContainer();
      addTearDown(container.dispose);
      final controller = container.read(osCatalogueControllerProvider.notifier);
      await controller.refreshIfPolicyDue();
      expect(backend.catalogCalls, greaterThan(0));
      // The fresh timestamp landed in the prefs for the next launch.
      final stamped = prefs.store[prefCatalogLoadedAt]! as int;
      expect(DateTime.now().millisecondsSinceEpoch - stamped, lessThan(60000));
    },
  );

  test('daily policy leaves a fresh snapshot untouched', () async {
    prefs.store[prefCatalogRefreshPolicy] = 'daily';
    prefs.store[prefCatalogLoadedAt] = DateTime.now().millisecondsSinceEpoch;
    final container = makeContainer();
    addTearDown(container.dispose);
    await container
        .read(osCatalogueControllerProvider.notifier)
        .refreshIfPolicyDue();
    expect(backend.catalogCalls, 0);
  });

  test('manual policy waits for the user — never auto-refreshes', () async {
    prefs.store[prefCatalogRefreshPolicy] = 'manual';
    prefs.store[prefCatalogLoadedAt] = 0;
    final container = makeContainer();
    addTearDown(container.dispose);
    await container
        .read(osCatalogueControllerProvider.notifier)
        .refreshIfPolicyDue();
    expect(backend.catalogCalls, 0);
  });

  test(
    'a successful startup seed timestamps the snapshot for the policy',
    () async {
      // Regression: the bootstrap load is the freshest data most
      // sessions ever have — if it never lands in prefCatalogLoadedAt,
      // the first daily evaluation re-fetches data seconds old.
      prefs.store[prefCatalogRefreshPolicy] = 'daily';
      prefs.store[prefCatalogLoadedAt] = 0; // ancient — stale on paper
      final seed = loadOperatingSystems(backend);
      final container = ProviderContainer(
        overrides: [
          backendProvider.overrideWithValue(backend),
          preferencesRepositoryProvider.overrideWithValue(prefs),
          catalogueSeedProvider.overrideWithValue(seed),
        ],
      );
      addTearDown(container.dispose);
      // Reading the controller attaches the seed-completion listener.
      container.read(osCatalogueControllerProvider);
      await seed;
      // The completion handler runs on the event loop — drain it.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      final stamped = prefs.store[prefCatalogLoadedAt]! as int;
      expect(DateTime.now().millisecondsSinceEpoch - stamped, lessThan(60000));
      // …and the policy now sees fresh data — no redundant refresh.
      backend.catalogCalls = 0;
      await container
          .read(osCatalogueControllerProvider.notifier)
          .refreshIfPolicyDue();
      expect(backend.catalogCalls, 0);
    },
  );

  test('a failed startup seed never masquerades as fresh data', () async {
    prefs.store[prefCatalogRefreshPolicy] = 'daily';
    prefs.store[prefCatalogLoadedAt] = 0;
    final seed = Future<List<OperatingSystem>>.error(
      StateError('backend down'),
    );
    final container = ProviderContainer(
      overrides: [
        backendProvider.overrideWithValue(backend),
        preferencesRepositoryProvider.overrideWithValue(prefs),
        catalogueSeedProvider.overrideWithValue(seed),
      ],
    );
    addTearDown(container.dispose);
    container.read(osCatalogueControllerProvider);
    await seed.then((_) {}, onError: (_) {});
    await Future<void>.delayed(const Duration(milliseconds: 50));
    // No timestamp — the next evaluation must treat the catalogue as
    // stale and refresh.
    expect(prefs.store[prefCatalogLoadedAt], 0);
  });

  test('explicit refresh reloads and exposes the data', () async {
    final container = makeContainer();
    addTearDown(container.dispose);
    final controller = container.read(osCatalogueControllerProvider.notifier);
    await controller.refresh();
    final state = container.read(osCatalogueControllerProvider);
    final catalogue = await state.future!;
    expect(catalogue, isNotEmpty);
    expect(state.loadedAt, isNotNull);
  });
}
