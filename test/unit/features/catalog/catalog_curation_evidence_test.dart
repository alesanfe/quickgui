import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/domain/catalog_curation.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';

/// E8 — editorial claims must carry dated, non-expired evidence. The
/// curation audit fails when an editorial claim lacks `observedAt` or
/// `reviewAfter`, or when `reviewAfter` has already passed (the claim
/// must be re-curated, not silently kept).
void main() {
  test('every editorial claim in the real catalogue has fresh evidence', () {
    final snapshot = File('docs/quality/baselines/catalog-snapshot.json.gz');
    if (!snapshot.existsSync()) {
      // Standalone checkout without the committed capture — the audit
      // gate covers this in CI where the snapshot exists.
      return;
    }
    final rows = jsonDecode(
      utf8.decode(gzip.decode(snapshot.readAsBytesSync())),
    ) as List;
    final codes = <String>{
      for (final r in rows.whereType<Map<String, dynamic>>())
        if (r['OS'] is String) r['OS']! as String,
    };
    expect(codes, isNotEmpty);

    final now = DateTime.now();
    final missingDate = <String>[];
    final stale = <String>[];
    var editorialClaims = 0;

    for (final code in codes) {
      for (final claim in curatedCatalogMetadata(
        code,
      ).claims.where((c) => c.evidence.kind == CatalogEvidenceKind.editorial)) {
        editorialClaims++;
        final ev = claim.evidence;
        if (ev.observedAt == null || ev.reviewAfter == null) {
          missingDate.add('$code:${claim.tag}');
        } else {
          if (ev.observedAt!.isAfter(ev.reviewAfter!)) {
            missingDate.add('$code:${claim.tag} (observed>review)');
          }
          if (ev.isStaleAt(now)) stale.add('$code:${claim.tag}');
        }
      }
    }

    expect(
      editorialClaims,
      greaterThan(0),
      reason: 'no editorial claims found — curation pipeline regressed',
    );
    expect(
      missingDate,
      isEmpty,
      reason:
          'editorial claims without observedAt/reviewAfter: '
          '${missingDate.take(10)}',
    );
    expect(
      stale,
      isEmpty,
      reason:
          'stale editorial claims past reviewAfter — re-curate: '
          '${stale.take(10)}',
    );
  });

  test('isStaleAt honours the review horizon', () {
    const ev = CatalogEvidence(
      source: 'test',
      kind: CatalogEvidenceKind.editorial,
    );
    // reviewAfter unset → never stale (backend/test evidence shape).
    expect(ev.isStaleAt(DateTime(2030)), isFalse);

    final dated = CatalogEvidence(
      source: 'test',
      kind: CatalogEvidenceKind.editorial,
      reviewAfter: DateTime.utc(2026, 5, 19),
    );
    expect(dated.isStaleAt(DateTime.utc(2026, 5, 18)), isFalse);
    expect(dated.isStaleAt(DateTime.utc(2026, 5, 19)), isTrue);
    expect(dated.isStaleAt(DateTime.utc(2027)), isTrue);
  });
}
