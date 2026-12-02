import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/providers/vm_stats_sampler.dart';

void main() {
  late Directory dir;
  late File hist;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qg-hist-');
    hist = File('${dir.path}/vm.metrics.jsonl');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('leaves a small history untouched', () {
    hist.writeAsStringSync('{"a":1}\n{"a":2}\n');
    rotateSampleHistory(hist);
    expect(hist.readAsStringSync(), '{"a":1}\n{"a":2}\n');
  });

  // Regression: the old `lines.skip(lines.length - 2000)` threw a
  // RangeError when a >1 MB file held fewer than 2000 lines (huge
  // samples) — the catch swallowed it and the file grew forever.
  test('rotates a >1MB file with fewer than 2000 lines', () {
    // ~1500 lines × ~800 B ≈ 1.2 MB — under the 2000-line cap but
    // over the byte cap.
    final line = '{"v":"${'x' * 780}"}\n';
    hist.writeAsStringSync(List.filled(1500, line).join());
    expect(hist.lengthSync(), greaterThan(1024 * 1024));
    rotateSampleHistory(hist);
    final kept = hist.readAsLinesSync();
    expect(kept, isNotEmpty);
    expect(kept.last, line.trimRight());
    // Bounded: the rewrite must shrink the file well under the cap.
    expect(hist.lengthSync(), lessThan(1024 * 1024));
  });

  test('keeps the newest 2000 lines of a many-line history', () {
    final lines = [for (var i = 0; i < 3000; i++) '{"i":$i}\n'];
    // Pad to >1 MB so rotation triggers despite few bytes/line.
    final pad = ' ' * 400;
    hist.writeAsStringSync(lines.map((l) => '${l.trimRight()}$pad\n').join());
    expect(hist.lengthSync(), greaterThan(1024 * 1024));
    rotateSampleHistory(hist);
    final kept = hist.readAsLinesSync();
    expect(kept.length, lessThanOrEqualTo(2000));
    expect(kept.last, contains('"i":2999'));
  });
}
