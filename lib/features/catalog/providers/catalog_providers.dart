import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/catalog/application/load_catalog.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import 'package:quickgui/features/catalog/domain/artifact_variant.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/catalog_curation.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_parser.dart';

/// Bootstrap-provided initial catalogue future — the controller's
/// seed. Production bootstrap overrides this; tests keep overriding
/// [osCatalogueProvider] directly exactly as before.
final catalogueSeedProvider = Provider<Future<List<OperatingSystem>>?>(
  (ref) => null,
);

/// Snapshot the catalogue controller exposes: the loading future plus
/// when the data actually arrived — the staleness input the daily
/// refresh policy evaluates.
class CatalogueState {
  const CatalogueState({this.future, this.loadedAt});

  final Future<List<OperatingSystem>>? future;
  final DateTime? loadedAt;
}

/// QGUI-P1-064: refresh-capable catalogue controller. The catalogue is
/// baked into the quickget binary, so a refresh only brings new data
/// when the binary itself changed under a running session — real but
/// rare, which is why the default policy is once-per-launch and
/// anything fresher is opt-in.
class OsCatalogueController extends Notifier<CatalogueState> {
  @override
  CatalogueState build() {
    final seed = ref.watch(catalogueSeedProvider);
    if (seed != null) {
      // The startup load IS a catalogue load — the daily policy must
      // measure the snapshot age from it, or the first in-session
      // evaluation re-fetches data that arrived seconds ago. The
      // timestamp only lands once the future completes: a failed
      // load is not fresh data, and neither is a load still in
      // flight (build runs synchronously, before a single byte).
      seed.then((_) {
        try {
          // A refresh that started meanwhile owns the clock now.
          if (!identical(state.future, seed)) return;
          final now = DateTime.now();
          state = CatalogueState(future: seed, loadedAt: now);
          unawaited(
            ref
                .read(preferencesRepositoryProvider)
                .set(prefCatalogLoadedAt, now.millisecondsSinceEpoch),
          );
        } catch (_) {
          // The controller was disposed before the seed landed —
          // nothing to record.
        }
      }, onError: (_) {});
    }
    return CatalogueState(future: seed);
  }

  /// Re-queries the backend now, regardless of policy. The future is
  /// exposed immediately so consumers render the refresh in flight;
  /// the timestamp only advances once the data actually lands — a
  /// failed refresh must not pretend the catalogue is fresh.
  Future<void> refresh() async {
    final pending = loadOperatingSystems(ref.read(backendProvider));
    state = CatalogueState(future: pending, loadedAt: state.loadedAt);
    try {
      await pending;
      state = CatalogueState(future: pending, loadedAt: DateTime.now());
      await ref
          .read(preferencesRepositoryProvider)
          .set(prefCatalogLoadedAt, DateTime.now().millisecondsSinceEpoch);
    } catch (_) {
      // The failed future stays in state — consumers already render
      // catalogue errors as absence, and the retry is one tap away.
    }
  }

  /// Policy evaluation — called when the catalogue UI opens. 'startup'
  /// never refreshes in-session; 'daily' refreshes when the persisted
  /// snapshot age passes a day; 'manual' waits for the user.
  Future<void> refreshIfPolicyDue() async {
    final prefs = ref.read(preferencesRepositoryProvider);
    final policy = await prefs.get(prefCatalogRefreshPolicy);
    if (policy != 'daily') return;
    final loadedMs = await prefs.getAs<int>(prefCatalogLoadedAt);
    final loadedAt = loadedMs == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(loadedMs);
    final stale =
        loadedAt == null ||
        DateTime.now().difference(loadedAt) >= const Duration(days: 1);
    if (stale) await refresh();
  }
}

final osCatalogueControllerProvider =
    NotifierProvider<OsCatalogueController, CatalogueState>(
      OsCatalogueController.new,
    );

/// OS catalogue loaded at startup; null while the backend is missing or
/// the catalogue has not been loaded yet.
final osCatalogueProvider = Provider<Future<List<OperatingSystem>>?>(
  (ref) => ref.watch(osCatalogueControllerProvider).future,
);

/// OS icon asset paths keyed by OS code; populated at startup from the
/// bundled asset manifest.
final osIconsProvider = Provider<Map<String, String>>((ref) => const {});

/// OS codes curated as "popular" — used by the create page's one-tap
/// picks and the catalogue's Popular badge so both stay in sync.
const List<String> popularOsCodes = catalogPopularCodes;

/// Declared availability matrix for one OS (`quickget --variants`) —
/// lazily fetched when a version/edition selector opens. Null when the
/// backend cannot answer (older quickget); the UI degrades to no
/// availability badges rather than inventing them.
final FutureProvider<List<ArtifactVariant>?> Function(String osCode)
osVariantsProvider = FutureProvider.autoDispose
    .family<List<ArtifactVariant>?, String>((ref, osCode) async {
      final r = await ref.read(backendProvider).runQuickget([
        '--variants',
        osCode,
      ]);
      if (r.exitCode != 0) return null;
      return parseVariantsJson('${r.stdout}');
    });
