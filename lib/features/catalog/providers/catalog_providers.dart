import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'package:quickgui/features/catalog/domain/artifact_variant.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/catalog_curation.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_parser.dart';

/// OS catalogue loaded at startup; null while the backend is missing or
/// the catalogue has not been loaded yet.
final osCatalogueProvider = Provider<Future<List<OperatingSystem>>?>(
  (ref) => null,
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
