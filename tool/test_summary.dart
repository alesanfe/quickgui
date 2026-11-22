// Test-report summarizer (QA backlog QGU-043, QGU-034).
//
// Reads the JSONL emitted by `flutter test --file-reporter json:<file>`
// and prints per-suite counts of executed / skipped / failed tests,
// a breakdown of skip reasons by canonical `[kind]` tag
// (test/support/skip_reasons.dart), and wall-time per top-level test
// category (unit/widget/golden/capture/…). Skips are coverage loss —
// this makes them visible instead of hiding in the `+N ~M` tail; the
// category timings publish what each lane actually costs so the fast
// suite and the capture/golden lanes stay honestly separated.
//
// Usage: dart run tool/test_summary.dart <report.json>
import 'dart:convert';
import 'dart:io';

void main(List<String> args) {
  if (args.length != 1) {
    stderr.writeln('usage: dart run tool/test_summary.dart <report.json>');
    exitCode = 64;
    return;
  }
  final file = File(args[0]);
  if (!file.existsSync()) {
    stderr.writeln('report not found: ${args[0]}');
    exitCode = 66;
    return;
  }

  final suitePaths = <int, String>{};
  final testSuite = <int, int>{};
  final testName = <int, String>{};
  final declaredSkipReason = <int, String?>{};
  // suiteID -> {'pass': n, 'fail': n, 'skip': n, 'error': n}
  final counts = <int, Map<String, int>>{};
  final skipReasons = <String, int>{};
  // suiteID -> [firstDoneMs, lastDoneMs] — the reporter stamps each
  // testDone with ms since suite load, so the span approximates the
  // file's wall time (tests inside a file run sequentially).
  final suiteSpan = <int, List<int>>{};
  final testStartAt = <int, int>{};
  // (suitePath, testName, durationMs) — exact per-test wall time from
  // testStart/testDone stamps; feeds the slowest-tests report.
  final testDurations = <(String, String, int)>[];
  final skipTag = RegExp(r'^\[([a-zA-Z/]+)\]');

  void bump(int suiteID, String key) {
    final c = counts.putIfAbsent(
      suiteID,
      () => {'pass': 0, 'fail': 0, 'skip': 0, 'error': 0},
    );
    c[key] = (c[key] ?? 0) + 1;
  }

  for (final line in file.readAsLinesSync()) {
    if (line.trim().isEmpty) continue;
    final Map<String, dynamic> ev;
    try {
      ev = jsonDecode(line) as Map<String, dynamic>;
    } catch (_) {
      continue; // non-JSON noise — reporter mixes plain prints
    }
    switch (ev['type']) {
      case 'suite':
        final s = ev['suite'] as Map<String, dynamic>;
        suitePaths[s['id'] as int] = s['path'] as String;
      case 'testStart':
        final t = ev['test'] as Map<String, dynamic>;
        final id = t['id'] as int;
        testSuite[id] = t['suiteID'] as int;
        testName[id] = t['name'] as String;
        final startMs = ev['time'] as int?;
        if (startMs != null) testStartAt[id] = startMs;
        final meta = t['metadata'] as Map<String, dynamic>?;
        if (meta?['skip'] == true) {
          declaredSkipReason[id] = meta?['skipReason'] as String?;
        }
      case 'testDone':
        if (ev['hidden'] == true) break; // "loading …" pseudo-test
        final id = ev['testID'] as int;
        final suiteID = testSuite[id];
        if (suiteID == null) break;
        final doneMs = ev['time'] as int?;
        if (doneMs != null) {
          final span = suiteSpan.putIfAbsent(suiteID, () => [doneMs, doneMs]);
          if (doneMs < span[0]) span[0] = doneMs;
          if (doneMs > span[1]) span[1] = doneMs;
          final startMs = testStartAt[id];
          if (startMs != null && doneMs >= startMs) {
            testDurations.add((
              suitePaths[suiteID] ?? '?#$suiteID',
              testName[id] ?? '?#$id',
              doneMs - startMs,
            ));
          }
        }
        final result = ev['result'] as String?;
        final skipped = ev['skipped'] == true || result == 'skipped';
        if (skipped) {
          bump(suiteID, 'skip');
          final reason = declaredSkipReason[id];
          final tag = reason == null ? null : skipTag.firstMatch(reason)?[1];
          final key = tag == null ? 'un tagged' : '[$tag]';
          skipReasons[key] = (skipReasons[key] ?? 0) + 1;
        } else if (result == 'success') {
          bump(suiteID, 'pass');
        } else if (result == 'failure' || result == 'error') {
          bump(suiteID, 'fail');
        }
    }
  }

  if (counts.isEmpty) {
    stdout.writeln('no test results in ${args[0]}');
    return;
  }

  var pass = 0;
  var fail = 0;
  var skip = 0;
  final rows = <String>[];
  final suiteIds = counts.keys.toList()
    ..sort((a, b) => (suitePaths[a] ?? '').compareTo(suitePaths[b] ?? ''));
  for (final id in suiteIds) {
    final c = counts[id]!;
    pass += c['pass']!;
    fail += c['fail']! + c['error']!;
    skip += c['skip']!;
    rows.add(
      '  ${suitePaths[id] ?? "?#$id"}: '
      '${c['pass']} pass, ${c['fail']! + c['error']!} fail, '
      '${c['skip']} skip',
    );
  }
  stdout.writeln('${'suite'.padRight(72)}result');
  stdout.writeln('-' * 90);
  rows.forEach(stdout.writeln);
  stdout.writeln('-' * 90);
  stdout.writeln(
    'TOTAL: $pass pass, $fail fail, $skip skip '
    '(${suiteIds.length} suites)',
  );
  if (skipReasons.isNotEmpty) {
    stdout.writeln('skip reasons by kind:');
    final keys = skipReasons.keys.toList()..sort();
    for (final k in keys) {
      stdout.writeln('  $k: ${skipReasons[k]}');
    }
    final untagged = skipReasons['un tagged'] ?? 0;
    if (untagged > 0) {
      stdout.writeln(
        '  WARNING: $untagged skips without a canonical [kind] tag '
        '(test/support/skip_reasons.dart)',
      );
    }
  }

  // Wall time per top-level category — the first path segment under
  // test/ or integration_test/ (unit, widget, golden, capture, flows…).
  // Suite files run in parallel, so this sums per-file spans: it
  // reports test-time cost per category, not runner wall clock.
  String categoryOf(String path) {
    final norm = path.replaceAll(r'\', '/');
    final m = RegExp('(?:^|/)(test|integration_test)/([^/]+)/')
        .firstMatch(norm);
    if (m != null) return '${m[1]}/${m[2]}';
    final flat = RegExp(r'(?:^|/)(test|integration_test)/[^/]+\.dart')
        .firstMatch(norm);
    return flat != null ? '${flat[1]}/(root)' : '(other)';
  }

  final catMs = <String, int>{};
  final catSuites = <String, int>{};
  for (final entry in suiteSpan.entries) {
    final path = suitePaths[entry.key] ?? '';
    final cat = categoryOf(path);
    catMs[cat] = (catMs[cat] ?? 0) + (entry.value[1] - entry.value[0]);
    catSuites[cat] = (catSuites[cat] ?? 0) + 1;
  }
  if (catMs.isNotEmpty) {
    stdout.writeln('time by category (summed per-file spans):');
    final cats = catMs.keys.toList()
      ..sort((a, b) => catMs[b]!.compareTo(catMs[a]!));
    for (final c in cats) {
      final ms = catMs[c]!;
      stdout.writeln(
        '  ${c.padRight(28)} ${ms}ms '
        '(${(ms / 1000).toStringAsFixed(1)}s, '
        '${catSuites[c]} suite${catSuites[c] == 1 ? '' : 's'})',
      );
    }
  }

  // Slowest individual tests — exact durations, not spans: the top of
  // this list is where flakiness and lane-cost regressions show up
  // first. Wall-clock total is the widest suite span (suites overlap).
  if (testDurations.isNotEmpty) {
    testDurations.sort((a, b) => b.$3.compareTo(a.$3));
    stdout.writeln('slowest tests:');
    for (final (path, name, ms) in testDurations.take(10)) {
      final short = path.split('/').last;
      stdout.writeln('  ${ms}ms  $short :: $name');
    }
    var wallMs = 0;
    for (final span in suiteSpan.values) {
      final s = span[1] - span[0];
      if (s > wallMs) wallMs = s;
    }
    if (wallMs > 0) {
      stdout.writeln(
        'runner wall estimate: ${(wallMs / 1000).toStringAsFixed(1)}s '
        '(widest suite span; suites run in parallel)',
      );
    }
  }
}
