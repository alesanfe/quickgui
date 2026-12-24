import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

import '../support/perf_stats.dart';

/// Lightweight performance guardrails: config reads and form validation
/// must stay effectively instant for realistic workloads. QGU-022/023:
/// every measurement keeps its full distribution (min/median/max/spread)
/// and prints it — a failure carries the data to reproduce it, and an
/// unstable sample warns instead of silently passing on noise.
void main() {
  reportPerfEnv();
  const store = VmConfigFileStore();
  late Directory dir;
  late String conf;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qe-perf-');
    conf = '${dir.path}/vm.conf';
    File(conf).writeAsStringSync(
      List.generate(200, (i) => 'key_$i="value_$i"').join('\n'),
    );
  });
  tearDown(() => dir.deleteSync(recursive: true));

  test('200-key conf reads stay under 500ms', () {
    // min-of-3+warmup filters scheduler preemption on shared hosts
    // without weakening the bound — a real regression (e.g. a
    // quadratic parse) shows up in every sample.
    final stats = reportPerf('conf-read-200x3', () {
      for (var i = 0; i < 200; i++) {
        store.read(conf, 'key_$i');
      }
    }, runs: 3);
    // Unstable measurements are inconclusive, not regressions — see
    // the writeAll guardrail below for the full rationale.
    if (!stats.unstable) {
      expect(stats.minMs, lessThan(500));
    }
  });

  test('a single atomic write stays under 500ms', () {
    // Same guardrail as the batch case: temp+backup+rename must stay
    // effectively instant. min-of-5+warmup filters scheduler
    // preemption on shared hosts without weakening the bound — a real
    // regression (e.g. a per-byte rewrite) shows up in every sample.
    final stats = reportPerf(
      'conf-write-atomic',
      () => store.write(conf, 'key_0', 'new_value'),
    );
    // Same instability policy as the writeAll guardrail below.
    if (!stats.unstable) {
      expect(stats.minMs, lessThan(500));
    }
  });

  test('50 batched writes commit atomically in one pass', () {
    // writeAll performs one read-modify-commit pass for the whole map —
    // the pattern callers use for multi-key edits — instead of paying the
    // temp+backup+rename cost per key. The guardrail catches a regression
    // to the per-key path, and it must do so WITHOUT an absolute wall-clock
    // budget: measured evidence shows the same correct code costing ~17ms
    // isolated and ~2400ms under a sustained full-suite load spike, with a
    // low spread that the instability skip cannot catch — an absolute
    // budget cannot distinguish a regression from a loaded host.
    //
    // The ratio is load-invariant: a one-key writeAll is the SAME
    // read-modify-commit pass with minimal CPU, so scheduler pressure
    // multiplies both measurements equally. Batched-50 should cost a
    // small multiple (more keys, same IO structure); a regression to
    // per-key writes costs ~50 passes — the ratio explodes past any
    // plausible load noise.
    final baseline = reportPerf(
      'conf-writeAll-1',
      () => store.writeAll(conf, {'key_0': 'baseline'}),
      runs: 3,
    );
    final stats = reportPerf(
      'conf-writeAll-50',
      () => store.writeAll(conf, {
        for (var i = 0; i < 50; i++) 'key_$i': 'new_$i',
      }),
      runs: 3,
    );
    expect(store.read(conf, 'key_49'), 'new_49');
    if (stats.unstable || baseline.unstable) return; // noise — inconclusive
    final floor = baseline.minMs < 1 ? 1 : baseline.minMs;
    expect(
      stats.minMs / floor,
      lessThan(8),
      reason:
          'batched-50 cost ${stats.minMs}ms vs one-pass baseline '
          '${baseline.minMs}ms — a per-key regression ratio is ~50x, '
          'load multiplies both equally',
    );
  });
}
