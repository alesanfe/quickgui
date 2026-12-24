import 'dart:io';

import 'package:test/test.dart';

/// ERR-004 guard: no widget may interpolate a caught exception
/// (`$e`, `$error`, `${e}`, `e.toString()`) directly into user-visible
/// text. Errors must go through `AppFailurePresenter` /
/// `showAppFailureSnackBar` / `AppFailureView` so they are localized,
/// actionable and keep technical detail out of the primary message.
///
/// The scan covers `lib/` only; test fixtures may build raw strings.
void main() {
  final dartFiles = Directory('lib')
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'));

  // Interpolating a catch-binding into a Text/SNACKBAR is the bug.
  // `\$e`/`\$error`/`\${e}` inside quotes is what we ban; `buf.toString()`
  // and similar non-error receivers are fine because the pattern
  // requires the interpolation to sit inside a string literal shown
  // to the user — approximated here by `Text(`/`content:` adjacency.
  final banned = RegExp(
    r"""(?:Text|content|title|subtitle|label|message|helperText)\s*\(\s*['"][^'"]*\$(?:e|error|err|exception|ex)\b""",
  );

  // Direct `e.toString()` / `error.toString()` inside a Text is the
  // same leak with a different syntax.
  final bannedToString = RegExp(
    r"""Text\s*\(\s*[^)]*\b(?:e|error|err|exception|ex)\.toString\(\)""",
  );

  // Nested-quote and args-array shapes escape the adjacency regex:
  // `Text('${context.t('Error')}: $e')` hides the interpolation behind
  // the inner quotes of the nested call, and `args: ['$e']` bakes the
  // raw exception into a translated template. The invariant that
  // actually matters: an error variable is never interpolated on a
  // line that builds translated user-facing text. `$errorCount` and
  // `$emuName` are safe — the word boundary excludes them.
  final errorVar = RegExp(r"""\$(?:e|error|err|exception|ex)\b""");
  bool buildsUserText(String line) {
    final t = line.trimLeft();
    return line.contains('context.t(') ||
        t.startsWith('args:') ||
        t.startsWith('Text(');
  }

  test('no raw exception interpolation reaches widget text', () {
    final offenders = <String>[];
    for (final f in dartFiles) {
      final src = f.readAsStringSync();
      final lines = src.split('\n');
      for (var i = 0; i < lines.length; i++) {
        final line = lines[i];
        if (banned.hasMatch(line) ||
            bannedToString.hasMatch(line) ||
            (errorVar.hasMatch(line) && buildsUserText(line))) {
          offenders.add('${f.path}:${i + 1}: ${line.trim()}');
        }
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Raw exception text in UI — route through '
          'AppFailurePresenter/showAppFailureSnackBar.\n'
          '${offenders.join('\n')}',
    );
  });

  test('guard detects its own banned patterns', () {
    // Self-check: the regex must fire on the shapes it bans, or the
    // guard is decorative.
    expect(
      banned.hasMatch(r"Text('$e')"),
      isTrue,
      reason: r"guard failed to match Text('$e')",
    );
    expect(
      banned.hasMatch(r'Text("$error")'),
      isTrue,
      reason: r'guard failed to match Text("$error")',
    );
    expect(
      bannedToString.hasMatch('Text(error.toString())'),
      isTrue,
      reason: 'guard failed to match Text(error.toString())',
    );
    // …and must not fire on safe shapes.
    expect(banned.hasMatch(r"Text('$name')"), isFalse);
    expect(banned.hasMatch("Text(context.t('Failed'))"), isFalse);
    // The nested-quote/args invariant fires on the shapes that escaped
    // the adjacency regex, and stays silent on presented messages and
    // non-error lookalikes.
    expect(
      errorVar.hasMatch(r"Text('${context.t('Error')}: $error')") &&
          buildsUserText(r"Text('${context.t('Error')}: $error')"),
      isTrue,
      reason: 'guard failed to match the nested-quote shape',
    );
    expect(
      errorVar.hasMatch(r"args: ['$e']") && buildsUserText(r"args: ['$e']"),
      isTrue,
      reason: 'guard failed to match the args-array shape',
    );
    expect(
      errorVar.hasMatch(r"context.t('{0} invalid', args: ['$errorCount'])"),
      isFalse,
      reason: 'guard false-positives on errorCount interpolation',
    );
    expect(
      errorVar.hasMatch('args: [presentedFailureMessage(context, error)]'),
      isFalse,
      reason: 'guard false-positives on presented messages',
    );
  });

  /// TEST-001: `markTestSkipped` only annotates — it does NOT abort the
  /// test body. Every call must be followed by `return`, `fail(` or
  /// `throw` within a few lines or the test keeps executing against a
  /// missing fixture (the ui_backend_battery crash).
  test('every markTestSkipped aborts the test body', () {
    final offenders = <String>[];
    for (final f
        in Directory('test')
            .listSync(recursive: true)
            .whereType<File>()
            .where((f) => f.path.endsWith('_test.dart'))) {
      final lines = f.readAsStringSync().split('\n');
      // `(?<![\w'"])` rejects the token inside string/regex literals
      // (this file's own `'markTestSkipped('` probe, the taxonomy
      // test's RegExp source) while matching real call sites.
      final callRe = RegExp(r"""(?<![\w'"`])markTestSkipped\s*\(""");
      for (var i = 0; i < lines.length; i++) {
        if (!callRe.hasMatch(lines[i])) continue;
        // Look ahead up to 14 lines for an abort statement — the call
        // may span several lines (reason: skipReason(...)).
        var aborted = false;
        for (var j = i; j < lines.length && j < i + 14; j++) {
          if (RegExp(r'^\s*(return;|fail\(|throw\b)').hasMatch(lines[j])) {
            aborted = true;
            break;
          }
        }
        if (!aborted) offenders.add('${f.path}:${i + 1}');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'markTestSkipped without a following return/fail/throw — the '
          'test body keeps running on a missing fixture.\n'
          '${offenders.join('\n')}',
    );
  });
}
