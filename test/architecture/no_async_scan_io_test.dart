import 'dart:io';

import 'package:test/test.dart';

/// FakeAsync guard: no production scan path may consume a directory
/// listing through the async stream (`await for` over `.list(`).
/// Real async IO never drains inside `testWidgets`/FakeAsync — a
/// provider that awaits the stream stays in perpetual loading, the
/// loading UI animates forever, and every `pumpAndSettle` in a widget
/// test mounting the shell times out. Scan paths must use `listSync`
/// (as the manager's own scanner and the library scan do).
///
/// Deliberate exceptions opt out with a line comment carrying
/// `asyncscan:deliberate` on the match line or within three lines
/// above it — the automation discovery scans (AUT-DISC-004,
/// AUT-PERF-001) chose async for huge workdirs behind user-triggered
/// flows that no widget test pumps.
void main() {
  final banned = RegExp(r'await\s+for\s*\(.*\.list\(');
  const optOut = 'asyncscan:deliberate';

  test('no async directory-stream scans in lib/', () {
    final offenders = <String>[];
    for (final f
        in Directory('lib')
            .listSync(recursive: true)
            .whereType<File>()
            .where(
              (f) => f.path.endsWith('.dart') && !f.path.endsWith('.g.dart'),
            )) {
      final lines = f.readAsStringSync().split('\n');
      for (var i = 0; i < lines.length; i++) {
        if (!banned.hasMatch(lines[i])) continue;
        final window = lines.sublist(i - 3 < 0 ? 0 : i - 3, i + 1).join('\n');
        if (window.contains(optOut)) continue;
        offenders.add('${f.path}:${i + 1}: ${lines[i].trim()}');
      }
    }
    expect(
      offenders,
      isEmpty,
      reason:
          'Async directory streams starve inside FakeAsync — use '
          'listSync, or mark the deliberate exception with '
          '// $optOut.\n${offenders.join('\n')}',
    );
  });

  test('guard detects its own banned pattern', () {
    // Self-check: the regex must fire on the shape it bans, or the
    // guard is decorative.
    expect(
      banned.hasMatch(
        'await for (final e in Directory(x).list(followLinks: false)) {',
      ),
      isTrue,
      reason: 'guard failed to match the await-for-list shape',
    );
    expect(banned.hasMatch('for (final e in dir.listSync()) {'), isFalse);
    expect(banned.hasMatch('await stream.first'), isFalse);
  });
}
