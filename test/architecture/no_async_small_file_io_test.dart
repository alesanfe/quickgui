import 'dart:io';

import 'package:test/test.dart';

/// FakeAsync guard, file edition: feature code (presentation,
/// application, providers) must not use the async `File.readAs*` /
/// `File.writeAs*` methods on small files. Real async file IO never
/// drains inside `testWidgets`/FakeAsync — every such call is a
/// widget-test dead zone: the path cannot be exercised by any widget
/// test, which is exactly how the conf editor spent years untestable
/// (and hiding a non-atomic write that could tear user confs).
///
/// Small files in a desktop manager are KB-scale to single-digit MB —
/// the sync variants cost microseconds on the UI thread and make the
/// path deterministic everywhere. Genuinely large payloads (VM disks,
/// downloads) never use these methods anyway — they stream.
///
/// Deliberate exceptions opt out with a line comment carrying
/// `asyncfile:deliberate` on the match line or within three lines
/// above it — currently the file_picker XFile reads, whose API is
/// async-only and whose platform channel already makes the flow
/// undrivable in widget tests regardless of IO style.
///
/// Scope is lib/features: infrastructure keeps case-by-case judgment
/// (update downloads, video encoding are legitimately async there).
void main() {
  // The async method names without `Sync` before the paren — matches
  // awaited, unawaited and fire-and-forget uses alike.
  final banned = RegExp(
    r'\.(readAsString|readAsLines|readAsBytes|writeAsString|writeAsBytes)\(',
  );
  const optOut = 'asyncfile:deliberate';

  test('no async small-file IO in lib/features/', () {
    final offenders = <String>[];
    for (final f
        in Directory('lib/features')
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
          'Async small-file IO starves inside FakeAsync and makes the\n'
          'path a widget-test dead zone — use the Sync variants, or mark\n'
          'the deliberate exception with // $optOut.\n'
          '${offenders.join('\n')}',
    );
  });

  test('guard detects its own banned patterns', () {
    // Self-check: the regex must fire on the shapes it bans, or the
    // guard is decorative.
    expect(banned.hasMatch('final x = await f.readAsString();'), isTrue);
    expect(banned.hasMatch('await file.writeAsBytes(bytes);'), isTrue);
    expect(banned.hasMatch('unawaited(f.writeAsString(s));'), isTrue);
    // …and must not fire on the sync variants it promotes.
    expect(banned.hasMatch('final x = f.readAsStringSync();'), isFalse);
    expect(banned.hasMatch('f.writeAsBytesSync(bytes, flush: true);'), isFalse);
  });
}
