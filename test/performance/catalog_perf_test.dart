import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/application/catalog_artifact_metadata.dart';
import 'package:quickgui/features/catalog/presentation/selection_chrome.dart';

import '../support/perf_stats.dart';

/// E12 catalogue-scale guardrails: the E4/E9 hot paths must stay
/// linear at real catalogue size (~2,700 artifact rows in the
/// committed `--list-json` snapshot). Bounds are deliberately wide —
/// they catch quadratic blowups (per-row rescans, repeated regex
/// compilation in loops) without flaking on shared CI hosts.
void main() {
  reportPerfEnv();

  late List<Map<String, dynamic>> rows;

  setUpAll(() {
    final raw = File('docs/quality/baselines/catalog-snapshot.json.gz')
        .readAsBytesSync();
    rows = (jsonDecode(utf8.decode(gzip.decode(raw))) as List<dynamic>)
        .cast<Map<String, dynamic>>();
  });

  test('snapshot decodes and every row maps to an artifact', () {
    // ignore: avoid_print
    print('snapshot rows: ${rows.length}');
    expect(rows.length, greaterThan(2000));

    final stats = reportPerf('catalog-map-all-rows', () {
      for (final row in rows) {
        catalogArtifactFromRow(
          '${row['Release']}',
          '${row['Option']}',
          data: (row['Metadata'] as Map?)?.cast<String, dynamic>() ?? const {},
        );
      }
    }, runs: 3);
    // ~2,700 rows measured at ~40 ms — 500 ms leaves ~12× headroom
    // for slow CI while a quadratic path blows past it easily.
    expect(stats.minMs, lessThan(500));
  });

  test('facet grouping + matching over every artifact tag set', () {
    // The E9 selection path groups each option's tags by facet
    // category and intersects against the active selection. Build the
    // per-row tag sets once, then measure the full pass.
    final tagSets = <Set<String>>[
      for (final row in rows)
        catalogArtifactFromRow(
          '${row['Release']}',
          '${row['Option']}',
          data: (row['Metadata'] as Map?)?.cast<String, dynamic>() ?? const {},
        ).claims.map((c) => c.tag).toSet(),
    ];

    final stats = reportPerf('catalog-facet-pass', () {
      final values = facetValuesFor(tagSets);
      final selected = <String, Set<String>>{
        for (final e in values.entries) e.key: e.value.take(2).toSet(),
      };
      for (final tags in tagSets) {
        tagsMatchFacets(tags, selected);
      }
    }, runs: 3);
    expect(stats.minMs, lessThan(200));
  });

  test('natural version sort stays near-linear at catalogue scale', () {
    // 2,000 realistic version strings — release trains mix digits,
    // dashes, LTS suffixes and point releases.
    final versions = List.generate(
      2000,
      (i) => '${i % 24}.${(i * 7) % 13}${i % 5 == 0 ? '-LTS' : ''}',
    );
    final stats = reportPerf(
      'version-sort-2000',
      () => versions..sort(compareVersionStrings),
    );
    // 2,000 versions measured at ~25 ms — 250 ms leaves ~10×
    // headroom; a non-total-order or quadratic path exceeds it.
    expect(stats.minMs, lessThan(250));
  });
}
