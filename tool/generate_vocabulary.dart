// generate_vocabulary.dart — emits lib/features/catalog/domain/
// tag_vocabulary.g.dart from assets/catalog/tag-vocabulary.json, the
// single source for the catalogue tag vocabulary (E3). The generated
// file carries the 17 runtime categories, the 9 audit dimensions,
// aliases and canonical architectures as const data; domain code
// consumes it instead of hand-maintained mirrors.
//
//   dart run tool/generate_vocabulary.dart          # write
//   dart run tool/generate_vocabulary.dart --check  # fail on drift
import 'dart:convert';
import 'dart:io';

const _jsonPath = 'assets/catalog/tag-vocabulary.json';
const _outPath = 'lib/features/catalog/domain/tag_vocabulary.g.dart';

String emit(Map<String, dynamic> vocab) {
  String listLiteral(Object? v) => v is List
      ? '[${v.map((e) => "'${_esc('$e')}'").join(', ')}]'
      : 'const []';

  String mapLiteral(Map<String, dynamic> m, String Function(Object?) valueFn) {
    final entries = m.entries
        .map((e) => "'${_esc(e.key)}': ${valueFn(e.value)}")
        .join(',\n  ');
    return '{\n  $entries,\n}';
  }

  final dims = vocab['dimensions'] as Map<String, dynamic>;
  final cats = vocab['categories'] as Map<String, dynamic>;
  final aliases = vocab['aliases'] as Map<String, dynamic>? ?? {};
  final canon = vocab['canonicalArchitectures'] as List? ?? const [];

  String scalarMapLiteral(Map<String, dynamic> m) {
    final entries = m.entries
        .map((e) => "'${_esc(e.key)}': '${_esc('${e.value}')}'")
        .join(', ');
    return '{$entries}';
  }

  final aliasMaps = aliases.entries
      .map(
        (e) =>
            "'${_esc(e.key)}': ${scalarMapLiteral(e.value as Map<String, dynamic>)},",
      )
      .join('\n  ');

  // E7 — curated English msgids per tag id; must stay consistent with
  // the explicit cases in catalog_labels.dart (drift test enforces).
  final labels = vocab['labels'] as Map<String, dynamic>? ?? {};
  final labelEntries = labels.entries
      .map((e) => "'${_esc(e.key)}': '${_esc('${e.value}')}'")
      .join(',\n  ');

  return '''
// GENERATED CODE — do not edit by hand.
// Source: assets/catalog/tag-vocabulary.json
// Regenerate: dart run tool/generate_vocabulary.dart
// Drift check: dart run tool/generate_vocabulary.dart --check

/// The 9 editorial audit dimensions → canonical tag ids.
const Map<String, List<String>> catalogDimensionVocabulary =
${mapLiteral(dims, listLiteral)};

/// The 17 runtime filter categories (CatalogTagCategory names) → ids.
const Map<String, List<String>> catalogCategoryVocabulary =
${mapLiteral(cats, listLiteral)};

/// Dimension/category → spelling aliases normalized at import time
/// (from → canonical).
const Map<String, Map<String, String>> catalogTagAliases = {
  $aliasMaps
};

/// Closed set of canonical architecture identifiers.
const List<String> catalogCanonicalArchitectures = ${listLiteral(canon)};

/// Curated English msgid per tag id (E7) — the machine-readable mirror
/// of the explicit cases in catalog_labels.dart.
const Map<String, String> catalogTagLabels = {
  $labelEntries
};
''';
}

String _esc(String s) => s.replaceAll(r'\', r'\\').replaceAll("'", r"\'");

Future<void> main(List<String> args) async {
  final check = args.contains('--check');
  final vocab =
      jsonDecode(File(_jsonPath).readAsStringSync()) as Map<String, dynamic>;
  final generated = emit(vocab);
  if (check) {
    // The committed file is dart-format clean; compare like-for-like by
    // formatting the fresh emission the same way CI does.
    final tmp = File('$_outPath.checktmp')..writeAsStringSync(generated);
    final fmt = await Process.run(Platform.resolvedExecutable, [
      'format',
      tmp.path,
    ]);
    final formatted = tmp.readAsStringSync();
    tmp.deleteSync();
    final current = File(_outPath).existsSync()
        ? File(_outPath).readAsStringSync()
        : '';
    if (fmt.exitCode != 0 || formatted.trimRight() != current.trimRight()) {
      stderr.writeln(
        '$_outPath is stale — run: dart run tool/generate_vocabulary.dart',
      );
      exitCode = 1;
      return;
    }
    stdout.writeln('vocabulary in sync');
    return;
  }
  File(_outPath).writeAsStringSync(generated);
  stdout.writeln('wrote $_outPath');
}
