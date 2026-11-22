import 'dart:io';

/// QGU-022/023 — performance sampling that keeps the DISTRIBUTION, not
/// just the minimum. Min-of-N hides regressions that only show under
/// load; spread% exposes scheduler noise vs real drift. Results are
/// always printed (diagnostic mode) so a CI failure carries the data
/// needed to reproduce it — thresholds stay in the tests themselves.
class PerfStats {
  PerfStats(this.name, this.samplesMs)
    : assert(samplesMs.isNotEmpty, 'at least one sample required');

  final String name;
  final List<int> samplesMs; // elapsed milliseconds, warm-up excluded

  int get minMs => samplesMs.reduce((a, b) => a < b ? a : b);
  int get maxMs => samplesMs.reduce((a, b) => a > b ? a : b);

  int get medianMs {
    final s = List.of(samplesMs)..sort();
    final mid = s.length ~/ 2;
    return s.length.isOdd ? s[mid] : (s[mid - 1] + s[mid]) ~/ 2;
  }

  /// (max - min) / median as a percentage — 0 means perfectly stable.
  /// High spread on a "fast" op is scheduler noise, not a regression;
  /// high spread on a slow op is worth investigating before touching
  /// thresholds.
  double get spreadPct =>
      medianMs == 0 ? 0 : (maxMs - minMs) * 100.0 / medianMs;

  /// True when samples disagree enough that the MINIMUM is not a
  /// trustworthy signal — callers should treat a borderline assert as
  /// inconclusive rather than a regression.
  bool get unstable => spreadPct > 50;

  /// One-line diagnostic record: name, distribution, verdict.
  String describe() {
    final s = List.of(samplesMs)..sort();
    return '$name: min=${minMs}ms median=${medianMs}ms max=${maxMs}ms '
        'spread=${spreadPct.toStringAsFixed(1)}% '
        'samples=[${s.join(',')}]${unstable ? ' UNSTABLE' : ''}';
  }
}

/// Runs [fn] `warmup` + `runs` times, discarding warm-up samples, and
/// returns the collected distribution. [fn] must be idempotent.
PerfStats measure(
  String name,
  void Function() fn, {
  int warmup = 1,
  int runs = 5,
}) {
  for (var i = 0; i < warmup; i++) {
    fn();
  }
  final samples = <int>[];
  for (var i = 0; i < runs; i++) {
    final sw = Stopwatch()..start();
    fn();
    sw.stop();
    samples.add(sw.elapsedMilliseconds);
  }
  return PerfStats(name, samples);
}

/// Prints the runner environment once per suite so numbers are
/// comparable across machines: OS, CPU count, Dart/Flutter version.
void reportPerfEnv() {
  // ignore: avoid_print
  print(
    'perf env: ${Platform.operatingSystem} ${Platform.operatingSystemVersion} '
    '| cpus=${Platform.numberOfProcessors} | dart=${Platform.version.split(' ').first}',
  );
}

/// Emits the diagnostic line and returns the stats for assertions.
/// An unstable measurement prints a WARNING — it never fails by
/// itself; the test's own threshold decides.
PerfStats reportPerf(
  String name,
  void Function() fn, {
  int warmup = 1,
  int runs = 5,
}) {
  final stats = measure(name, fn, warmup: warmup, runs: runs);
  // ignore: avoid_print
  print(stats.describe());
  if (stats.unstable) {
    // ignore: avoid_print
    print(
      'PERF WARNING: $name spread=${stats.spreadPct.toStringAsFixed(1)}% — '
      'measurement unstable, min=${stats.minMs}ms may be noise',
    );
  }
  return stats;
}
