import 'dart:convert';

import 'package:quickgui/features/catalog/domain/artifact_variant.dart';
import 'package:quickgui/features/create/domain/artifact_probe.dart';

/// Pure decoders for the quickget catalogue payloads (`--list-json` /
/// `--list-csv`, both still emitted by the Go quickget).

/// `quickget --list-json` payload; null when absent or malformed.
List<List<String>>? parseOsCatalogueJson(String stdout) {
  if (stdout.trim().isEmpty) return null;
  try {
    return [
      for (final e in jsonDecode(stdout) as List)
        [
          '${e['Display Name']}',
          '${e['OS']}',
          '${e['Release']}',
          '${e['Option']}',
          '${e['Downloader']}',
          if (e['Metadata'] is Map) jsonEncode(e['Metadata']),
        ],
    ];
  } catch (_) {
    return null;
  }
}

/// `quickget --variants <os>` envelope → availability matrix cells;
/// null when the payload is absent or `data.variants` is not a list.
List<ArtifactVariant>? parseVariantsJson(String stdout) {
  if (stdout.trim().isEmpty) return null;
  try {
    final root = jsonDecode(stdout);
    if (root is! Map) return null;
    final data = root['data'];
    if (data is! Map) return null;
    final variants = data['variants'];
    if (variants is! List) return null;
    return [
      for (final e in variants)
        if (e is Map)
          ArtifactVariant(
            os: '${e['os'] ?? ''}',
            release: '${e['release'] ?? ''}',
            edition: '${e['edition'] ?? ''}',
            arch: '${e['arch'] ?? ''}',
            available: e['available'] == true,
            reason: '${e['reason'] ?? ''}',
            tags: [for (final t in (e['tags'] as List? ?? const [])) '$t'],
          ),
    ];
  } catch (_) {
    return null;
  }
}

/// Groups a variant list per release into a digest — used to badge
/// versions whose availability is arch- or edition-restricted.
Map<String, ReleaseAvailability> availabilityByRelease(
  Iterable<ArtifactVariant> variants,
) {
  final arches = <String, Set<String>>{};
  final reasons = <String, List<String>>{};
  for (final v in variants) {
    if (v.available) {
      arches.putIfAbsent(v.release, () => {}).add(v.arch);
    } else if (v.reason.isNotEmpty) {
      final list = reasons.putIfAbsent(v.release, () => []);
      if (!list.contains(v.reason)) list.add(v.reason);
    }
  }
  return {
    for (final rel in {...arches.keys, ...reasons.keys})
      rel: ReleaseAvailability(
        arches: arches[rel] ?? const {},
        reasons: reasons[rel] ?? const [],
      ),
  };
}

/// `quickget --check-json` envelope → per-artifact probes; null when the
/// payload is absent or `data.results` is not a list.
List<ArtifactProbe>? parseCheckJsonResults(String stdout) {
  if (stdout.trim().isEmpty) return null;
  try {
    final root = jsonDecode(stdout);
    if (root is! Map) return null;
    final data = root['data'];
    if (data is! Map) return null;
    final results = data['results'];
    if (results is! List) return null;
    return [
      for (final e in results)
        if (e is Map)
          ArtifactProbe(
            os: '${e['os'] ?? ''}',
            release: '${e['release'] ?? ''}',
            edition: '${e['edition'] ?? ''}',
            arch: '${e['arch'] ?? ''}',
            status: '${e['status'] ?? ''}',
            url: '${e['url'] ?? ''}',
            reason: '${e['reason'] ?? ''}',
            integrity: '${e['integrity'] ?? ''}',
          ),
    ];
  } catch (_) {
    return null;
  }
}

/// `quickget --list-csv` catalogue (header row skipped).
List<List<String>> parseOsCatalogueCsv(String stdout) => stdout
    .split('\n')
    .skip(1)
    .where((l) => l.isNotEmpty)
    .map((l) => l.trim().split(','))
    .toList();
