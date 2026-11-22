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
      final text = [
        name,
        code,
        description ?? '',
        scope,
        for (final id in tags) '$id ${label?.call(id) ?? ''}',
      ].join(' ').toLowerCase();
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
