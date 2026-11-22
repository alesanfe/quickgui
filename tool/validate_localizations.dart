// Validates the translation catalogs (QA backlog QGU-021).
//
// Checks, against assets/translations/quickgui.pot:
//   * every .po msgid exists in the .pot (orphans are rejected);
//   * the maintained locales (en, es) contain every .pot msgid;
//   * every catalog decodes as UTF-8;
//   * per-locale coverage is reported so translation lag stays visible.
//
// Community locales legitimately lag the .pot — their coverage is
// reported, not enforced (see test/i18n/locales_test.dart floors).
// Header/Language correctness and plural-form rules live in the test
// suite; this tool owns catalog integrity for local/CI use.
//
// Run: dart run tool/validate_localizations.dart
// Exit: 0 clean, 65 catalog violations, 66 usage/IO error.
import 'dart:io';

import 'i18n_catalog.dart';

/// Locales maintained at full .pot coverage — missing entries here are
/// a pipeline failure, not translation lag.
const _completeLocales = {'en', 'es'};

void main() {
  final dir = Directory('assets/translations');
  if (!dir.existsSync()) {
    stderr.writeln('assets/translations not found — run from package root');
    exitCode = 66;
    return;
  }
  final potFile = File('${dir.path}/quickgui.pot');
  if (!potFile.existsSync()) {
    stderr.writeln('quickgui.pot missing');
    exitCode = 66;
    return;
  }

  final Set<String> pot;
  try {
    pot = poMsgids(potFile.readAsStringSync());
  } on FileSystemException catch (e) {
    stderr.writeln('cannot read quickgui.pot: $e');
    exitCode = 66;
    return;
  }
  if (pot.isEmpty) {
    stderr.writeln('quickgui.pot has no msgids');
    exitCode = 65;
    return;
  }

  final violations = <String>[];
  final poFiles =
      dir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.po'))
          .toList()
        ..sort((a, b) => a.path.compareTo(b.path));

  stdout.writeln('pot msgids: ${pot.length}');
  stdout.writeln(
    '${'locale'.padRight(8)}${'entries'.padRight(10)}'
    '${'coverage'.padRight(10)}status',
  );
  for (final f in poFiles) {
    final locale = f.uri.pathSegments.last.replaceAll('.po', '');
    String content;
    try {
      content = f.readAsStringSync();
    } on FileSystemException catch (e) {
      violations.add('$locale: unreadable ($e)');
      continue;
    } on FormatException {
      violations.add('$locale: not valid UTF-8');
      continue;
    }
    final ids = poMsgids(content);
    final orphans = ids.difference(pot).toList()..sort();
    for (final o in orphans.take(5)) {
      violations.add(
        '$locale: msgid absent from .pot: "${o.length > 60 ? '${o.substring(0, 60)}…' : o}"',
      );
    }
    if (orphans.length > 5) {
      violations.add('$locale: …and ${orphans.length - 5} more orphans');
    }
    final coverage = ids.intersection(pot).length / pot.length;
    var status = '${(coverage * 100).toStringAsFixed(1)}%';
    if (_completeLocales.contains(locale)) {
      final missing = pot.difference(ids);
      if (missing.isNotEmpty) {
        status = 'INCOMPLETE';
        violations.add(
          '$locale: missing ${missing.length} .pot msgids '
          '(e.g. "${missing.first.length > 50 ? '${missing.first.substring(0, 50)}…' : missing.first}")',
        );
      }
    }
    stdout.writeln(
      '${locale.padRight(8)}${'${ids.length}'.padRight(10)}'
      '${status.padRight(10)}${orphans.isEmpty ? 'ok' : '${orphans.length} orphans'}',
    );
  }

  if (violations.isNotEmpty) {
    stderr.writeln('\nviolations:');
    for (final v in violations) {
      stderr.writeln('  $v');
    }
    exitCode = 65;
    return;
  }
  stdout.writeln('\ncatalogs consistent with quickgui.pot');
}
