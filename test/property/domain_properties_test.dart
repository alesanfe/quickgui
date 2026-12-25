import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/catalog/application/catalog_artifact_metadata.dart';
import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/domain/os_family.dart';
import 'package:quickgui/features/catalog/presentation/selection_chrome.dart';
import 'package:quickgui/features/downloads/domain/download_failure.dart';

import '../support/property_testing.dart';

/// E11 property tests: pure domain functions must be total,
/// deterministic and satisfy their invariants for arbitrary inputs —
/// not just the hand-picked cases in the unit suites.
void main() {
  group('osFamilyFor', () {
    propertyTest('never throws and is deterministic', (g) {
      final input = g.boolean() ? g.kebabId() : g.string(maxLen: 40);
      expectTotal(g, () {
        final a = osFamilyFor(input);
        final b = osFamilyFor(input);
        expect(a, b, reason: 'non-deterministic for "$input"');
        expect(OsFamily.values, contains(a));
      }, 'osFamilyFor("$input")');
    });

    propertyTest('known special codes map to their declared family', (g) {
      // Special-table members must never fall through to linux/other.
      const special = {
        '9front': OsFamily.plan9,
        'haiku': OsFamily.haiku,
        'reactos': OsFamily.reactos,
        'openindiana': OsFamily.illumos,
        'gnu-hurd': OsFamily.hurd,
        'redoxos': OsFamily.redox,
        'hirens': OsFamily.windows,
      };
      for (final e in special.entries) {
        expect(osFamilyFor(e.key), e.value, reason: e.key);
      }
    });
  });

  group('classifyDownloadFailure', () {
    propertyTest('always yields a stable, bounded classification', (g) {
      final exit = exitCodeLike(g);
      final output = g.boolean() ? g.downloadOutput() : g.string(maxLen: 200);
      expectTotal(g, () {
        final f = classifyDownloadFailure(exitCode: exit, output: output);
        expect(f.code, startsWith('DOWNLOAD_'), reason: f.code);
        expect(f.code, isNotEmpty);
        expect(f.summary.trim(), isNotEmpty);
        expectLogSafeProp(f.summary, 'summary');
        // Determinism: same input → same classification.
        final again = classifyDownloadFailure(exitCode: exit, output: output);
        expect(again.code, f.code);
        expect(again.retryable, f.retryable);
        expect(again.summary, f.summary);
      }, 'exit=$exit output=${propRepr(output)}');
    });

    propertyTest('HTTP retry policy follows the status rule', (g) {
      final status = g.pick(kHttpCorpus);
      final output = 'download failed: HTTP $status\n';
      final f = classifyDownloadFailure(exitCode: 1, output: output);
      expect(f.code, 'DOWNLOAD_HTTP_$status');
      final expectedRetryable = status == 408 || status == 429 || status >= 500;
      expect(
        f.retryable,
        expectedRetryable,
        reason: 'HTTP $status retryable=${f.retryable}',
      );
    });

    for (final (output, code, retryable) in [
      (
        "file.iso doesn't match deadbeef. Try again.\n",
        'DOWNLOAD_CHECKSUM_MISMATCH',
        true,
      ),
      (
        'x.iso is not an ISO 9660 image (no CD001)\n',
        'DOWNLOAD_BAD_PAYLOAD',
        true,
      ),
      ('url resolution failed: unknown os\n', 'DOWNLOAD_URL_UNRESOLVED', false),
      ('no space left on device\n', 'DOWNLOAD_NO_SPACE', false),
      ('open x.part: permission denied\n', 'DOWNLOAD_PERMISSION', false),
      ('unsupported URL scheme: gopher\n', 'DOWNLOAD_UNSUPPORTED_URL', false),
      ('dial tcp: connection refused\n', 'DOWNLOAD_NETWORK', true),
      ('get: <os> [release]\n', 'DOWNLOAD_USAGE', false),
      // Captured verbatim from the quickget binary — permanent by
      // definition, must not burn retry budget on catalogue skew.
      (
        'ERROR! nonsense-os is not a supported OS.\n',
        'DOWNLOAD_UNSUPPORTED_OS',
        false,
      ),
    ]) {
      test('corpus: ${code.substring(9)}', () {
        final f = classifyDownloadFailure(exitCode: 1, output: output);
        expect(f.code, code);
        expect(f.retryable, retryable);
      });
    }
  });

  group('downloadFailureMessage', () {
    propertyTest('bounded, summary-prefixed, deterministic', (g) {
      final exit = exitCodeLike(g);
      final output = g.downloadOutput();
      final f = classifyDownloadFailure(exitCode: exit, output: output);
      expectTotal(g, () {
        final msg = downloadFailureMessage(f, output);
        expect(msg, startsWith(f.summary));
        // summary + optional '\n' + ≤200-char tail + ellipsis.
        expect(msg.length, lessThanOrEqualTo(f.summary.length + 210));
        expectLogSafeProp(msg, 'message');
        expect(downloadFailureMessage(f, output), msg);
      }, 'exit=$exit');
    });
  });

  group('compareVersionStrings', () {
    propertyTest('antisymmetric, reflexive, transitive on generated input', (
      g,
    ) {
      final items = [for (var i = 0; i < 40; i++) g.versionLike()];
      expectAntisymmetricProp(items, compareVersionStrings, 'version cmp');
      expectReflexiveProp(items, compareVersionStrings, 'version cmp');
      expectTransitiveProp(g, items, compareVersionStrings, 'version cmp');
      expectSortPreservesProp(items, compareVersionStrings, 'version sort');
      expectSortIdempotentProp(items, compareVersionStrings, 'version sort');
    });

    test('holds on the hand-picked corpus', () {
      expectAntisymmetricProp(
        kVersionCorpus,
        compareVersionStrings,
        'version corpus',
      );
      expectReflexiveProp(
        kVersionCorpus,
        compareVersionStrings,
        'version corpus',
      );
      expectTransitiveProp(
        PropGen(kPropertySeed),
        kVersionCorpus,
        compareVersionStrings,
        'version corpus',
      );
      // The motivating case: natural order beats lexicographic.
      expect(compareVersionStrings('9.7', '10.0'), lessThan(0));
      expect(compareVersionStrings('10.0', '9.7'), greaterThan(0));
    });
  });

  group('compareOptionStrings', () {
    propertyTest('case-insensitive total order', (g) {
      final items = [for (var i = 0; i < 40; i++) g.kebabId()];
      expectAntisymmetricProp(items, compareOptionStrings, 'option cmp');
      expectReflexiveProp(items, compareOptionStrings, 'option cmp');
      expectTransitiveProp(g, items, compareOptionStrings, 'option cmp');
      expectSortPreservesProp(items, compareOptionStrings, 'option sort');
      expectSortIdempotentProp(items, compareOptionStrings, 'option sort');
    });
  });

  group('groupTagsByFacetCategory', () {
    propertyTest('keys limited to facet categories, deterministic', (g) {
      final tags = [for (var i = 0; i < g.intIn(0, 12); i++) g.kebabId()];
      expectTotal(g, () {
        final a = groupTagsByFacetCategory(tags);
        final b = groupTagsByFacetCategory(tags);
        expect(a.keys.toSet(), b.keys.toSet());
        for (final e in a.entries) {
          expect(
            selectionFacetCategories,
            contains(e.key),
            reason: 'non-facet key ${e.key}',
          );
          for (final id in e.value) {
            expect(tags, contains(id));
          }
        }
      }, 'tags=${propRepr(tags)}');
    });
  });

  group('tagsMatchFacets', () {
    propertyTest('monotone: adding tags never un-matches', (g) {
      final base = {for (var i = 0; i < g.intIn(0, 8); i++) g.kebabId()};
      final extra = {for (var i = 0; i < g.intIn(0, 8); i++) g.kebabId()};
      final selection = facetSelectionForTest(g);
      final before = tagsMatchFacets(base, selection);
      final after = tagsMatchFacets({...base, ...extra}, selection);
      expect(after || !before, isTrue, reason: 'non-monotone');
    });

    propertyTest('empty selection always matches', (g) {
      final tags = {for (var i = 0; i < g.intIn(0, 8); i++) g.kebabId()};
      expect(tagsMatchFacets(tags, const {}), isTrue);
      expect(tagsMatchFacets(tags, {'desktop': {}, 'purpose': {}}), isTrue);
    });
  });

  group('facetValuesFor', () {
    propertyTest('sorted, deduplicated, deterministic', (g) {
      final sets = [
        for (var i = 0; i < g.intIn(0, 6); i++)
          {for (var j = 0; j < g.intIn(0, 8); j++) g.kebabId()},
      ];
      expectTotal(g, () {
        final a = facetValuesFor(sets);
        final b = facetValuesFor(sets);
        expect(a.keys.toSet(), b.keys.toSet());
        for (final e in a.entries) {
          expect(
            e.value,
            orderedEquals([...e.value]..sort()),
            reason: '${e.key} unsorted',
          );
          expect(e.value.toSet().length, e.value.length);
        }
      }, 'sets=$sets');
    });
  });

  group('editionTagsFor', () {
    propertyTest('deterministic; results are known vocabulary ids', (g) {
      final edition = g.boolean() ? g.kebabId() : g.string();
      expectTotal(g, () {
        final a = editionTagsFor(edition);
        final b = editionTagsFor(edition);
        expect(a, b);
        for (final id in a) {
          expect(
            catalogTagCategories.containsKey(id),
            isTrue,
            reason: 'unknown tag id "$id" for edition "$edition"',
          );
        }
      }, 'edition="$edition"');
    });
  });

  group('catalogArtifactFromRow', () {
    propertyTest('total and deterministic over generated rows', (g) {
      final release = g.versionLike();
      final edition = g.kebabId();
      final data = g.jsonMap();
      expectTotal(g, () {
        final a = catalogArtifactFromRow(release, edition, data: data);
        final b = catalogArtifactFromRow(release, edition, data: data);
        // Claims are the observable output — same input, same claims.
        expect(
          a.claims.map((c) => (c.tag, c.release, c.edition)).toList(),
          b.claims.map((c) => (c.tag, c.release, c.edition)).toList(),
        );
        for (final c in a.claims) {
          expect(c.tag, isNotEmpty);
        }
      }, 'release=$release edition=$edition');
    });
  });
}

/// Local helper kept private — builds a random facet selection map in
/// the shape `tagsMatchFacets` expects.
Map<String, Set<String>> facetSelectionForTest(PropGen g) => {
  for (final cat in selectionFacetCategories)
    if (g.boolean()) cat: {for (var i = 0; i < g.intIn(1, 4); i++) g.kebabId()},
};
