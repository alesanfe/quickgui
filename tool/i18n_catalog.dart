/// Shared catalog helpers for the i18n pipeline (QA backlog QGU-021).
///
/// Single source of truth for msgid extraction/parsing used by:
///   * tool/update_localizations.dart — appends new msgids to the
///     .pot/.po catalogs;
///   * tool/validate_localizations.dart — checks catalog integrity;
///   * test/i18n/pot_freshness_test.dart — fails when lib/ gains a
///     literal `context.t('...')` msgid that never reached the .pot.
///
/// Pipeline order (also documented in AGENTS.md):
///   1. `dart run tool/update_localizations.dart` — regenerate catalogs;
///   2. `dart run tool/validate_localizations.dart` — verify integrity;
///   3. `flutter test test/i18n` — the enforced gate.
library;

import 'dart:io';

// Adjacent string literals ('foo ' 'bar') are concatenated by Dart —
// capture the whole run so multi-line t() calls aren't truncated.
final _callRe = RegExp(r"""\.t\(\s*((?:'(?:[^'\\]|\\.)*'\s*)+)""");
final _litRe = RegExp(r"""'((?:[^'\\]|\\.)*)'""");

/// Every literal msgid passed to a `.t('...')` call under [root]
/// (typically `Directory('lib')`). Dynamic msgids — `context.t(key)`
/// with a non-literal argument — are invisible to static extraction
/// and must be kept in the catalogs by hand; the freshness test only
/// guards the literal surface.
Set<String> extractSourceMsgids(Directory root) {
  final used = <String>{};
  for (final entity in root.listSync(recursive: true)) {
    if (entity is! File || !entity.path.endsWith('.dart')) continue;
    for (final m in _callRe.allMatches(entity.readAsStringSync())) {
      used.add(
        _litRe
            .allMatches(m.group(1)!)
            .map((l) => unescapeDart(l.group(1)!))
            .join(),
      );
    }
  }
  return used;
}

/// Reverses the Dart escapes the source extractor can produce.
/// Single left-to-right pass — sequential replaceAll would collapse
/// `\\`→`\` first and then misread the result (`'\\n'` is a literal
/// backslash+n in Dart, not a newline).
String unescapeDart(String s) => s.replaceAllMapped(
  RegExp(
    r'\\(x[0-9a-fA-F]{2}|u\{[0-9a-fA-F]{1,6}\}|u[0-9a-fA-F]{4}|.)',
    dotAll: true,
  ),
  (m) {
    final e = m.group(1)!;
    return switch (e) {
      'n' => '\n',
      'r' => '\r',
      't' => '\t',
      'b' => '\b',
      'f' => '\f',
      'v' => '\v',
      r'\' => r'\',
      "'" => "'",
      '"' => '"',
      r'$' => r'$',
      _ when e.startsWith('x') => String.fromCharCode(
        int.parse(e.substring(1), radix: 16),
      ),
      _ when e.startsWith('u{') => String.fromCharCode(
        int.parse(e.substring(2, e.length - 1), radix: 16),
      ),
      _ when e.startsWith('u') => String.fromCharCode(
        int.parse(e.substring(1), radix: 16),
      ),
      _ => '\\$e',
    };
  },
);

/// Escapes a raw msgid/msgstr for embedding in a .po double-quoted
/// string.
String escapePo(String s) => s
    .replaceAll(r'\', r'\\')
    .replaceAll('"', r'\"')
    .replaceAll('\n', r'\n')
    .replaceAll('\t', r'\t');

/// Reverses .po escapes. Single left-to-right pass — sequential
/// replaceAll would match `\n` inside an escaped `\\` pair and turn a
/// literal backslash+n into a newline (same class as unescapeDart).
String unescapePo(String s) => s.replaceAllMapped(
  RegExp(r'\\(.)', dotAll: true),
  (m) => switch (m.group(1)) {
    'n' => '\n',
    'r' => '\r',
    't' => '\t',
    'b' => '\b',
    'f' => '\f',
    'v' => '\v',
    'a' => '\x07',
    '"' => '"',
    r'\' => r'\',
    _ => '\\${m.group(1)}',
  },
);

final _msgidStart = RegExp(r'^msgid "(.*)"\s*$');
final _continuation = RegExp(r'^"(.*)"\s*$');

/// msgid set of a .pot/.po catalog. Joins `"..."` continuation lines
/// the way gettext wraps long entries, unescapes the result and skips
/// the header entry (`msgid ""`). For plural entries the singular
/// msgid is what callers compare against source strings.
Set<String> poMsgids(String content) {
  final ids = <String>{};
  final lines = content.split('\n');
  for (var i = 0; i < lines.length; i++) {
    final m = _msgidStart.firstMatch(lines[i]);
    if (m == null) continue;
    var id = m.group(1)!;
    var j = i + 1;
    while (j < lines.length) {
      final c = _continuation.firstMatch(lines[j]);
      if (c == null) break;
      id += c.group(1)!;
      j++;
    }
    i = j - 1;
    if (id.isNotEmpty) ids.add(unescapePo(id));
  }
  return ids;
}
