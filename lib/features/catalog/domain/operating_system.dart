import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/domain/catalog_curation.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';

class OperatingSystem {
  OperatingSystem(this.name, this.code)
    : versions = [],
      metadata = curatedCatalogMetadata(code);

  final String name;
  final String code;
  List<Version> versions;
  CatalogSystemMetadata metadata;
  Set<String> get tags => metadata.tagsFor();

  bool matchesFilters(CatalogFilter filter) => matchesCatalogue('', filter);

  /// Locale-stable portion of the matchable text, memoized per tag
  /// set — name/code/description/scope/raw tag ids never change after
  /// catalogue load, while the localized labels are appended per call
  /// so switching locale mid-session never serves a stale blob. Raw
  /// ids double as the canonical English terms: token queries match
  /// them in every locale ('general purpose' still hits
  /// 'general-purpose' via substring matching).
  final _matchBlobCache = <int, String>{};

  String _matchBlob(String scope, Set<String> tags) =>
      _matchBlobCache.putIfAbsent(
        Object.hash(scope, Object.hashAllUnordered(tags)),
        () => [
          name,
          code,
          description ?? '',
          scope,
          ...tags,
        ].join(' ').toLowerCase(),
      );

  bool matchesCatalogue(
    String query,
    CatalogFilter filter, {
    String Function(String)? label,
  }) {
    final needles = query
        .toLowerCase()
        .split(RegExp(r'\s+'))
        .where((s) => s.isNotEmpty);
    bool matches(Set<String> tags, String scope) {
      if (!filter.matches(tags)) return false;
      final labels = [for (final id in tags) label?.call(id) ?? '']
          .join(' ')
          .toLowerCase();
      final text = '${_matchBlob(scope, tags)} $labels';
      return needles.every(text.contains);
    }

    return matches(tags, '') ||
        metadata.artifacts.any(
          (artifact) => matches(
            metadata.tagsFor(
              release: artifact.release,
              edition: artifact.edition,
              architecture: artifact.architecture,
            ),
            '${artifact.release} ${artifact.edition}',
          ),
        );
  }

  /// One-line description from the backend `quickget --show` catalogue
  /// (info.json upstream). Null when the backend does not report it.
  String? description;
}
