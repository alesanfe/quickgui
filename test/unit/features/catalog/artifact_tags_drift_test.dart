import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/application/catalog_artifact_metadata.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';

/// E4 — backend-declared artifact tags (`metadata.artifacts[].tags` in
/// catalog.json → `--list-json` Metadata.artifacts) must stay inside
/// the Quickgui tag vocabulary, and the `editionTagsFor` fallback must
/// only fire when no declaration exists.
void main() {
  group('declared artifact tags vs vocabulary (drift guard)', () {
    test('every tag declared in the committed catalogue snapshot is valid', () {
      final snapshot = File('docs/quality/baselines/catalog-snapshot.json.gz');
      if (!snapshot.existsSync()) {
        // Standalone checkout without the sibling capture — the audit
        // gate covers this in CI where the snapshot is committed.
        return;
      }
      final rows = jsonDecode(
        utf8.decode(gzip.decode(snapshot.readAsBytesSync())),
      ) as List;
      final declared = <String>{};
      var artifacts = 0;
      for (final row in rows.whereType<Map<String, dynamic>>()) {
        final meta = row['Metadata'];
        if (meta is! Map) continue;
        final arts = meta['artifacts'];
        if (arts is! List) continue;
        for (final a in arts.whereType<Map<String, dynamic>>()) {
          artifacts++;
          for (final t
              in (a['tags'] as List? ?? const []).whereType<String>()) {
            declared.add(t);
          }
        }
      }
      expect(
        artifacts,
        greaterThan(0),
        reason:
            'snapshot carries no artifact declarations — '
            'E4 seed data missing or backend regressed',
      );
      final unknown = declared
          .where((t) => !catalogTagCategories.containsKey(t))
          .toList();
      expect(
        unknown,
        isEmpty,
        reason:
            'backend declared tags outside the GUI vocabulary: '
            '$unknown',
      );
    });
  });

  group('editionTagsFor fallback discipline', () {
    test('declared tags win and mark the artifact declared', () {
      final a = catalogArtifactFromRow(
        '24.04',
        'GNOME',
        data: {
          'tags': ['gnome', 'ubuntu'],
        },
      );
      expect(a.editionTagsDeclared, isTrue);
      final ids = a.claims.map((c) => c.tag).toSet();
      expect(ids, containsAll(['gnome', 'ubuntu']));
    });

    test('missing tags key falls back to edition-name heuristics', () {
      final a = catalogArtifactFromRow('24.04', 'GNOME');
      expect(a.editionTagsDeclared, isFalse);
      expect(a.claims.map((c) => c.tag), contains('gnome'));
    });

    test('explicit empty tags suppress the fallback', () {
      final a = catalogArtifactFromRow(
        '1',
        'GNOME',
        data: {'tags': <String>[]},
      );
      expect(a.editionTagsDeclared, isTrue);
      expect(a.claims.map((c) => c.tag), isNot(contains('gnome')));
    });
  });
}
