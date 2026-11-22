// Skip-taxonomy enforcement (QA backlog QGU-043).
//
// Every skip reason in the suite must carry a canonical `[<kind>]`
// prefix (see skip_reasons.dart) so coverage loss is greppable and
// attributable. This test scans the whole test tree — including
// integration_test/ — and fails on:
//   * string literals used as skip reasons without a `[tag]` prefix;
//   * skip expressions that don't come from a known canonical producer
//     (skipReason/SkipKind helpers or the backend probe).
// Non-literal producers are trusted because their output format is
// unit-tested below.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'skip_reasons.dart';

final _skipToken = RegExp(r'\bskip\s*:');
final _markSkipped = RegExp(r'\bmarkTestSkipped\s*\(');
final _sqString = RegExp(r"'((?:[^'\\]|\\.)*)'");
final _dqString = RegExp(r'"((?:[^"\\]|\\.)*)"');
final _canonical = RegExp(
  r'^\[(tool|platform|device|backend|kvm|fixture|n/a)\] ',
);

/// String literals inside [arg], in source order.
Iterable<String> _literals(String arg) sync* {
  final matches = <RegExpMatch>[
    ..._sqString.allMatches(arg),
    ..._dqString.allMatches(arg),
  ]..sort((a, b) => a.start.compareTo(b.start));
  for (final m in matches) {
    yield m[1] ?? m[2]!;
  }
}

/// Expressions allowed to produce a skip reason without an inline
/// literal — they resolve through the canonical helpers.
final _allowedProducer = RegExp(
  'skipReason|SkipKind|quickemuIntegrationSkip|skipMsg|skipReason|'
  'strictSkips|Platform[.]environment',
);

/// Extracts the `skip:` argument: from just after the colon to the
/// first top-level `,` or the `)` closing the enclosing call.
String _skipArgument(String src, int start) {
  var depth = 0;
  String? quote;
  var escaped = false;
  for (var i = start; i < src.length; i++) {
    final c = src[i];
    if (quote != null) {
      if (escaped) {
        escaped = false;
      } else if (c == r'\') {
        escaped = true;
      } else if (c == quote) {
        quote = null;
      }
      continue;
    }
    if (c == "'" || c == '"') {
      quote = c;
    } else if (c == '(' || c == '[' || c == '{') {
      depth++;
    } else if (c == ')' || c == ']' || c == '}') {
      if (depth == 0) return src.substring(start, i);
      depth--;
    } else if (c == ',' && depth == 0) {
      return src.substring(start, i);
    }
  }
  return src.substring(start);
}

/// All .dart files under [dir] that can contain test declarations.
List<File> _testFiles(Directory dir) {
  if (!dir.existsSync()) return const [];
  return dir
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'))
      .toList();
}

void main() {
  test('skipReason emits the canonical [kind] prefix', () {
    for (final kind in SkipKind.values) {
      expect(
        skipReason(kind, 'detail'),
        '[${kind.tag}] detail',
        reason: '${kind.name} must map to [${kind.tag}]',
      );
    }
  });

  test('every skip reason in the suite uses the canonical taxonomy', () {
    final violations = <String>[];
    final roots = [Directory('test'), Directory('integration_test')];
    final self = File.fromUri(Platform.script).path;

    for (final root in roots) {
      for (final f in _testFiles(root)) {
        if (f.path == self) continue; // this file's regexes aren't skips
        // Strip full-line comments so `// skip:` prose can't trip the scan.
        final src = f
            .readAsStringSync()
            .split('\n')
            .where((l) => !l.trimLeft().startsWith('//'))
            .join('\n');

        for (final m in _skipToken.allMatches(src)) {
          // `markTestSkipped(` contains "Skipped(" — the \bskip\s*: token
          // can't match it, but `skip:` inside other identifiers is
          // excluded by the word boundary already.
          final arg = _skipArgument(src, m.end);
          // A canonical producer (skipReason/SkipKind/probe helper)
          // composes the final reason itself — its string fragments
          // are detail text, not the reason, so they're exempt.
          if (_allowedProducer.hasMatch(arg)) continue;
          final literals = _literals(arg).toList();
          if (literals.isEmpty) {
            violations.add(
              '${f.path}: skip expression from unknown producer: '
              '${arg.trim().replaceAll('\n', ' ')}',
            );
          }
          for (final lit in literals) {
            if (!_canonical.hasMatch(lit)) {
              violations.add(
                '${f.path}: skip literal without [kind] prefix: '
                '"$lit"',
              );
            }
          }
        }

        for (final m in _markSkipped.allMatches(src)) {
          final arg = _skipArgument(src, m.end);
          if (_allowedProducer.hasMatch(arg)) continue;
          final lits = _literals(arg).toList();
          if (lits.isEmpty) {
            violations.add(
              '${f.path}: markTestSkipped arg from unknown producer: '
              '${arg.trim().replaceAll('\n', ' ')}',
            );
          }
          for (final lit in lits) {
            if (!_canonical.hasMatch(lit)) {
              violations.add(
                '${f.path}: markTestSkipped literal without [kind] '
                'prefix: "$lit"',
              );
            }
          }
        }
      }
    }

    expect(
      violations,
      isEmpty,
      reason:
          'non-canonical skip reasons found — prefix them with '
          '[tool|platform|device|backend|kvm|fixture|n/a] via '
          'skipReason() (test/support/skip_reasons.dart):\n'
          '${violations.join('\n')}',
    );
  });
}
