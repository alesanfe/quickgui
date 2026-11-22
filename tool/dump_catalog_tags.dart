// dump_catalog_tags.dart — audit helper: replays the real catalogue
// pipeline (parseOsCatalogueJson → per-OS mergeCatalogMetadata →
// per-row catalogArtifactFromRow → tagsFor) against a
// `quickget --list-json` capture and emits one JSON object per OS code:
// family, every unscoped tag with its category, the union of
// artifact-scoped tags, and the artifact count. Usage:
//   dart run tool/dump_catalog_tags.dart /tmp/qg-list.json > /tmp/os_tags.json
import 'dart:convert';
import 'dart:io';

import 'package:quickgui/features/catalog/application/catalog_artifact_metadata.dart';
import 'package:quickgui/features/catalog/application/load_catalog.dart';
import 'package:quickgui/features/catalog/domain/catalog_curation.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_parser.dart';

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dump_catalog_tags.dart <list-json file>');
    exit(2);
  }
  // The committed CI snapshot is gzipped to keep the repo small;
  // detect by magic bytes so either form works.
  final bytes = File(args[0]).readAsBytesSync();
  final text = (bytes.length > 2 && bytes[0] == 0x1f && bytes[1] == 0x8b)
      ? utf8.decode(gzip.decode(bytes))
      : utf8.decode(bytes);
  final rows = parseOsCatalogueJson(text);
  if (rows == null) {
    stderr.writeln('could not parse ${args[0]}');
    exit(1);
  }

  // Same grouping as loadOperatingSystems: first row of each OS code
  // carries the Metadata blob merged once into the curated baseline;
  // every row contributes a (release, edition) artifact.
  final metas = <String, CatalogSystemMetadata>{};
  final order = <String>[];
  for (final chunks in rows) {
    final code = chunks[1];
    var meta = metas[code];
    if (meta == null) {
      meta = mergeCatalogMetadata(
        curatedCatalogMetadata(code),
        chunks.length > 5 ? chunks[5] : '',
      );
      metas[code] = meta;
      order.add(code);
    }
    final release = chunks[2];
    final edition = chunks[3];
    if (!meta.artifacts.any(
      (a) => a.release == release && a.edition == edition,
    )) {
      meta = CatalogSystemMetadata(
        family: meta.family,
        claims: meta.claims,
        ranking: meta.ranking,
        artifacts: List.unmodifiable([
          ...meta.artifacts,
          catalogArtifactFromRow(release, edition),
        ]),
      );
      metas[code] = meta;
    }
  }

  final out = <Map<String, Object?>>[];
  for (final code in order) {
    final meta = metas[code]!;
    final tags = meta.tagsFor();
    final tagRows = <Map<String, Object?>>[
      for (final id in tags.toList()..sort())
        {
          'id': id,
          'categories': [
            for (final c
                in catalogTagCategories[id] ?? const <CatalogTagCategory>{})
              c.name,
          ]..sort(),
        },
    ];
    // Artifact-scoped union: what the user sees when a release/edition
    // row is evaluated (edition-derived desktops, formats, lts…).
    final artifactTags = <String>{};
    for (final a in meta.artifacts) {
      artifactTags.addAll(meta.tagsFor(release: a.release, edition: a.edition));
    }
    out.add({
      'code': code,
      'name': rows.firstWhere((r) => r[1] == code)[0],
      'family': meta.family.tagId,
      'tags': tagRows,
      'artifactTags': artifactTags.toList()..sort(),
      'artifactCount': meta.artifacts.length,
    });
  }
  stdout.writeln(const JsonEncoder.withIndent('  ').convert(out));
}
