import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// E7 — `tag-vocabulary.json`'s `labels` section is the machine-readable
/// declaration of which tag ids carry a curated display label. It must
/// stay byte-consistent with the explicit `context.t(...)` cases in
/// `catalog_labels.dart` (the i18n display path) so the audit's
/// label-quality metrics reflect reality.
void main() {
  test('vocabulary labels match the catalogTagLabel switch exactly', () {
    final vocab = jsonDecode(
      File('assets/catalog/tag-vocabulary.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final jsonLabels = (vocab['labels'] as Map).cast<String, dynamic>();

    // The label switch is partitioned across catalog_labels.dart and
    // its part files (a_f / g_l / m_r / s_z slices) — scan the whole
    // library, not just the entry file.
    final dir = Directory('lib/features/catalog/presentation');
    final src = dir
        .listSync()
        .whereType<File>()
        .where(
          (f) =>
              f.path
                  .split(Platform.pathSeparator)
                  .last
                  .startsWith('catalog_labels') &&
              f.path.endsWith('.dart'),
        )
        .map((f) => f.readAsStringSync())
        .join('\n');
    // Explicit cases only: `'id' => context.t('English label'`. The
    // category-label switch uses unquoted enum values and the bottom
    // humanizer uses `'id': 'Label'` pairs — neither matches.
    final caseRe = RegExp(
      r"'([a-zA-Z0-9_-]+)'\s*=>\s*context\.t\(\s*'((?:[^'\\]|\\.)*)'",
      dotAll: true,
    );
    final dartLabels = <String, String>{
      for (final m in caseRe.allMatches(src))
        m.group(1)!: m.group(2)!.replaceAll(r"\'", "'"),
    };

    expect(
      jsonLabels.keys.toSet(),
      dartLabels.keys.toSet(),
      reason:
          'labels section and catalogTagLabel cases diverged — '
          'regenerate via the E7 extraction or update both sides',
    );
    for (final e in dartLabels.entries) {
      expect(
        jsonLabels[e.key],
        e.value,
        reason: 'msgid mismatch for tag id ${e.key}',
      );
    }
  });

  test('every emitted catalogue tag id has a curated label', () {
    // The 314 emitted ids must never rely on the humanizer — the audit
    // gate watches the same invariant, this asserts it at unit level.
    final snapshot = File('docs/quality/baselines/catalog-snapshot.json.gz');
    if (!snapshot.existsSync()) return; // standalone checkout
    final dump = File('build/tmp/os_tags.json');
    if (!dump.existsSync()) return; // CI regenerates it before audit
    final rows = jsonDecode(dump.readAsStringSync()) as List;
    final vocab = jsonDecode(
      File('assets/catalog/tag-vocabulary.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final labels = (vocab['labels'] as Map).keys.toSet();
    final emitted = <String>{
      for (final s in rows.whereType<Map<String, dynamic>>())
        for (final t in (s['tags'] as List? ?? const []))
          if (t is Map) '${t['id']}',
    };
    final unlabeled = emitted.difference(labels).toList()..sort();
    expect(
      unlabeled,
      isEmpty,
      reason: 'emitted tag ids without curated labels: $unlabeled',
    );
  });
}
