// Hardcoded-visible-string gate (QG-I18N-001).
//
// Every user-visible `Text('...')` literal must go through `context.t()`
// so the i18n extractor can ship it to the catalogs. This test scans
// lib/ for the failure mode that motivated it: sentence-style English
// literals starting with an uppercase letter (`Text('SPICE (spicy)')`,
// `Text('Quickgui')`) that bypass localization entirely.
//
// Scope, deliberately narrow: interpolations (`Text('$e')`,
// `Text('cpus ${n}')`) and lowercase technical tokens (`Text('passt')`)
// are out of scope — the former are dynamic content, the latter are
// justified proper nouns. Widening this gate is QG-I18N-003 work.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no capitalized hardcoded Text literals in lib/', () {
    final literal = RegExp(r"Text\(\s*'([A-Z][^']*)'");
    final offenders = <String>[];
    for (final entity in Directory('lib').listSync(recursive: true)) {
      if (entity is! File || !entity.path.endsWith('.dart')) continue;
      if (entity.path.contains('.g.dart') ||
          entity.path.contains('.freezed.dart') ||
          entity.path.contains('.gr.dart')) {
        continue;
      }
      for (final m in literal.allMatches(entity.readAsStringSync())) {
        offenders.add('${entity.path}: ${m.group(1)}');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'user-visible Text literals bypassing context.t() — wrap them '
          'and run `dart run tool/update_localizations.dart`:\n'
          '${offenders.join('\n')}',
    );
  });
}
