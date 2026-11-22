import 'dart:convert';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';

/// Deterministic property-testing harness (E11).
///
/// `glados` is unmaintained (last release 2023, SDK constraint predates
/// Dart 3), so the project carries a minimal seeded generator instead.
/// Every run is reproducible: a failure report names the case index and
/// the seed so the exact input can be replayed by bumping
/// [PropGen.caseIndex] inspection or re-running with the same seed.
class PropGen {
  PropGen(this.seed) : _r = Random(seed);

  /// Seed for this generator — reported on failure.
  final int seed;

  /// Index of the case currently being generated (0-based).
  int caseIndex = -1;

  final Random _r;

  /// Advance to the next case; call once per iteration before drawing.
  void nextCase() => caseIndex++;

  int intIn(int min, int max) {
    final span = max - min;
    // Random.nextInt tops out at 2^32 — wider ranges (epoch millis,
    // byte sizes) scale a 53-bit double instead of overflowing.
    if (span <= 0xFFFFFFFE) return min + _r.nextInt(span + 1);
    return min + (_r.nextDouble() * (span + 1)).floor();
  }

  bool boolean() => _r.nextBool();

  T pick<T>(List<T> values) => values[_r.nextInt(values.length)];

  /// Random string over [alphabet] with length 0..[maxLen]. The default
  /// alphabet mixes kebab-case id chars, digits, dots and whitespace so
  /// taxonomy/version inputs stay realistic while still hostile.
  String string({
    int maxLen = 24,
    String alphabet =
        'abcdefghijklmnopqrstuvwxyz'
        'ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_. \t',
  }) {
    final len = _r.nextInt(maxLen + 1);
    final buf = StringBuffer();
    for (var i = 0; i < len; i++) {
      buf.write(alphabet[_r.nextInt(alphabet.length)]);
    }
    return buf.toString();
  }

  /// Kebab-case-ish id: lowercase alnum runs joined by hyphens.
  String kebabId({int maxLen = 20}) {
    final parts = _r.nextInt(4) + 1;
    final buf = StringBuffer();
    for (var p = 0; p < parts; p++) {
      if (p > 0) buf.write('-');
      final len = _r.nextInt(6) + 1;
      for (var i = 0; i < len; i++) {
        buf.write(String.fromCharCode(0x61 + _r.nextInt(26)));
      }
    }
    final id = buf.toString();
    final end = maxLen.clamp(1, id.length);
    return id.substring(0, end);
  }

  /// Version-like string: digit/dot runs, occasionally letters.
  String versionLike({int maxLen = 16}) {
    final buf = StringBuffer();
    final len = _r.nextInt(maxLen) + 1;
    for (var i = 0; i < len; i++) {
      final pickDigit = _r.nextInt(10) < 7;
      buf.write(
        pickDigit
            ? String.fromCharCode(0x30 + _r.nextInt(10))
            : _r.nextBool()
            ? '.'
            : String.fromCharCode(0x61 + _r.nextInt(26)),
      );
    }
    return buf.toString();
  }

  /// quickget-flavoured output fragment: percent lines, HTTP errors,
  /// checksum noise — biased toward realistic failure text.
  String downloadOutput() {
    final fragments = [
      'Downloading ${kebabId()}...\n',
      '${_r.nextInt(101)}%\n',
      'download failed: HTTP ${pick([404, 408, 429, 500, 503, 200])}\n',
      "doesn't match expected sha256\n",
      'no space left on device\n',
      'permission denied\n',
      'url resolution failed\n',
      'unsupported URL scheme\n',
      'dial tcp: connection refused\n',
      'is not an ISO 9660 image\n',
      'too small to be an ISO image\n',
      'get: <os> [release] [edition]\n',
      'signal: killed\n',
      '${string(maxLen: 40)}\n',
    ];
    final lines = _r.nextInt(6);
    final buf = StringBuffer();
    for (var i = 0; i < lines; i++) {
      buf.write(fragments[_r.nextInt(fragments.length)]);
    }
    return buf.toString();
  }

  /// JSON-safe scalar for RetrySpec.parameters fuzzing.
  dynamic jsonScalar() => switch (_r.nextInt(6)) {
    0 => null,
    1 => boolean(),
    2 => intIn(-1000, 1000),
    3 => string(maxLen: 12),
    4 => _r.nextDouble() * 100,
    _ => kebabId(),
  };

  /// JSON-safe value (scalar, list or map) for RetrySpec.parameters.
  dynamic jsonValue({int depth = 0}) {
    if (depth > 2) return jsonScalar();
    return switch (_r.nextInt(8)) {
      0 || 1 || 2 || 3 => jsonScalar(),
      4 => [for (var i = 0; i < _r.nextInt(4); i++) jsonScalar()],
      5 => {
        for (var i = 0; i < _r.nextInt(4); i++)
          kebabId(maxLen: 10): jsonValue(depth: depth + 1),
      },
      _ => jsonScalar(),
    };
  }

  /// Random `--flag`-shaped argument.
  String flag() => flagLike(this);

  /// JSON-safe map for parameters/catalog-row fuzzing.
  Map<String, dynamic> jsonMap({int depth = 0}) {
    if (depth > 2) return {'k': jsonScalar()};
    return {
      for (var i = 0; i < _r.nextInt(5); i++)
        kebabId(maxLen: 10): depth > 1
            ? jsonScalar()
            : jsonValue(depth: depth + 1),
    };
  }
}

/// Runs [body] once per generated case. [iterations] defaults to a
/// count that keeps the fast lane quick while still covering the
/// input space densely for small domains.
void propertyTest(
  String description,
  void Function(PropGen g) body, {
  int iterations = 500,
  int seed = 0x51EED,
}) {
  test(description, () {
    final g = PropGen(seed);
    for (var i = 0; i < iterations; i++) {
      g.nextCase();
      try {
        body(g);
      } on TestFailure {
        fail(
          'property failed at case ${g.caseIndex} (seed $seed):\n'
          '$description',
        );
      }
    }
  });
}

/// Like [propertyTest] but the body returns the offending input's
/// description so failures are diagnosable without a debugger.
void propertyTestDescribed(
  String description,
  String Function(PropGen g) input,
  void Function(PropGen g, String inputDesc) body,
) {
  propertyTest(description, (g) {
    final desc = input(g);
    body(g, desc);
  });
}

/// Runs [check] over a fixed corpus plus generated cases — for
/// invariants that also need hand-picked edge inputs.
void propertyCorpus(
  String description,
  Iterable<Object?> corpus,
  void Function(Object? input, int index) check, {
  int seed = 0x51EED,
  int iterations = 500,
}) {
  test(description, () {
    var i = 0;
    for (final input in corpus) {
      check(input, i++);
    }
    final g = PropGen(seed);
    for (var n = 0; n < iterations; n++) {
      g.nextCase();
      try {
        check(g.jsonValue(), i++);
      } on TestFailure {
        fail(
          'property failed at generated case ${g.caseIndex} '
          '(seed $seed):\n$description',
        );
      }
    }
  });
}

/// Deterministic pseudo-random byte string for parser fuzzing.
String fuzzBytes(PropGen g, {int maxLen = 512}) {
  final len = g.intIn(0, maxLen);
  final buf = StringBuffer();
  for (var i = 0; i < len; i++) {
    // Bias toward JSON/structural chars so mutations stay interesting.
    final r = g.intIn(0, 99);
    if (r < 40) {
      buf.write(String.fromCharCode(g.intIn(0x20, 0x7E)));
    } else if (r < 55) {
      buf.writeCharCode(g.pick([0x00, 0x01, 0x09, 0x0A, 0x0D, 0xFF]));
    } else {
      buf.writeCharCode(g.intIn(0x80, 0x2FF));
    }
  }
  return buf.toString();
}

/// Mutates [base] by splicing, truncating or byte-flipping — the
/// classic fuzz shape for "parser must not crash" properties.
String mutateString(PropGen g, String base) {
  if (base.isEmpty) return fuzzBytes(g, maxLen: 64);
  var s = base;
  final ops = g.intIn(1, 4);
  for (var i = 0; i < ops; i++) {
    switch (g.intIn(0, 3)) {
      case 0: // truncate
        return s.substring(0, g.intIn(0, s.length));
      case 1: // splice a random chunk
        final pos = g.intIn(0, s.length);
        s = s.substring(0, pos) + fuzzBytes(g, maxLen: 32) + s.substring(pos);
      case 2: // flip one char
        final pos = g.intIn(0, s.length - 1);
        s =
            s.substring(0, pos) +
            String.fromCharCode(g.intIn(0, 0x2FF)) +
            s.substring(pos + 1);
      case 3: // duplicate a slice
        final a = g.intIn(0, s.length - 1);
        final b = g.intIn(a, s.length);
        s = s.substring(0, b) + s.substring(a, b) + s.substring(b);
    }
  }
  return s;
}

/// Byte-level mutation of UTF-8 input — covers invalid-encoding paths.
List<int> mutateBytes(PropGen g, List<int> base) {
  final out = List<int>.of(base);
  final ops = g.intIn(1, 4);
  for (var i = 0; i < ops && out.isNotEmpty; i++) {
    switch (g.intIn(0, 3)) {
      case 0:
        out[g.intIn(0, out.length - 1)] = g.intIn(0, 255);
      case 1:
        out.insert(g.intIn(0, out.length), g.intIn(0, 255));
      case 2:
        out.removeAt(g.intIn(0, out.length - 1));
      case 3:
        final pos = g.intIn(0, out.length - 1);
        out.insert(pos, out[pos]);
    }
  }
  return out;
}

/// Decodes [bytes] tolerantly — Latin-1 never throws, keeping fuzz
/// inputs total while still exercising high-byte paths.
String latin1(List<int> bytes) =>
    String.fromCharCodes(bytes.map((b) => b & 0xFF));

/// Seed used across the property suite — bump per-file if a failure
/// needs a fresh search space.
const kPropertySeed = 0x51EED;

/// Cases per property — dense enough for small domains, still fast.
const kPropertyIterations = 500;

/// Fewer cases for heavier bodies (file IO, widget pumps).
const kPropertyIterationsHeavy = 100;

/// Asserts [actual] equals [expected] with property context.
void expectProp(Object? actual, Object? expected, String what) {
  expect(actual, equals(expected), reason: what);
}

/// Asserts [condition] with property context.
void expectTrueProp(bool condition, String what) {
  expect(condition, isTrue, reason: what);
}

/// Throws [TestFailure] with a descriptive message — use inside
/// property bodies where `expect` matchers are overkill.
Never failProp(String message) => fail(message);

/// Silence unused-import lint when only generators are used.
// ignore: unused_element
Random _unused(Random r) => r;

/// Re-export for tests that want the raw RNG.
Random propRandom(int seed) => Random(seed);

/// Unused helper kept for symmetry with mutate helpers.
// ignore: unused_element
Object? _unusedValue(Object? v) => v;

/// Format a value for failure messages without dumping megabytes.
String propRepr(Object? v) {
  final s = '$v';
  return s.length > 120 ? '${s.substring(0, 120)}…' : s;
}

/// Wraps a property body so any non-TestFailure exception is rethrown
/// with case context — TestFailure already carries the reason.
void runPropCase(void Function() body, PropGen g) {
  try {
    body();
  } on TestFailure {
    rethrow;
  } catch (e) {
    fail('threw at case ${g.caseIndex} (seed ${g.seed}): $e');
  }
}

/// Version string corpus shared by comparator properties.
const kVersionCorpus = <String>[
  '1.0',
  '9.7',
  '10.0',
  '10.0.1',
  '2.4.37',
  'v2024.11',
  '22.04',
  '12',
  '12.15.0',
  '3.24',
  '0.1',
  '1',
  '11',
  '1.10',
  '1.9',
  'a1',
  'beta',
  'RC1',
  '2024-11-18',
  '',
  '.',
  '...',
  '1..2',
  '01.02',
  '1.02',
  '9.10',
  '9.9',
];

/// Kebab-id corpus shared by taxonomy properties.
const kIdCorpus = <String>[
  'linux',
  'ubuntu-based',
  'kde-plasma',
  'network-installer',
  'live',
  'x86-64',
  'aarch64',
  '9front',
  'haiku',
  'openindiana',
  'gnu-hurd',
  'redoxos',
  'plan9',
  '',
  '-',
  '--',
  'UPPER-Case',
  'with space',
  'emoji-🔥',
  'very-long-kebab-case-identifier-that-keeps-going',
];

/// HTTP status codes relevant to download retry policy.
const kHttpCorpus = <int>[
  200,
  206,
  301,
  302,
  304,
  400,
  401,
  403,
  404,
  408,
  410,
  416,
  429,
  500,
  502,
  503,
  504,
];

/// quickget output fragments for classifier corpus tests.
const kClassifierCorpus = <String>[
  'download failed: HTTP 404\n',
  'download failed: HTTP 503\n',
  "file.iso doesn't match abc123. Try running 'quickget' again.\n",
  'ERROR!\nfile.iso is not an ISO 9660 image (no CD001 volume descriptor)\n',
  'ERROR! file.iso too small to be an ISO image\n',
  'url resolution failed: no release\n',
  'no space left on device\n',
  'open /path/file.iso.part: permission denied\n',
  'unsupported URL scheme: ftp\n',
  'get: <os> [release] [edition] [arch]\n',
  'dial tcp 1.2.3.4:443: connect: connection refused\n',
  'read tcp: i/o timeout\n',
  'x509: certificate has expired\n',
  'signal: killed\n',
  'some unexpected failure\n',
  '',
];

/// Checksums/digests never appear in failure messages (secrets rule).
bool looksLikeSecret(String s) => RegExp(
  '(token|password|secret|api[_-]?key|bearer)',
  caseSensitive: false,
).hasMatch(s);

/// Truncates [s] for failure messages.
String shortRepr(String s) => s.length > 80 ? '${s.substring(0, 80)}…' : s;

/// Asserts every element of [items] is unique under [key].
void expectUnique<T>(Iterable<T> items, Object? Function(T) key, String what) {
  final seen = <Object?>{};
  for (final item in items) {
    final k = key(item);
    if (!seen.add(k)) failProp('$what: duplicate key ${propRepr(k)}');
  }
}

/// Runs [body] once per generated case WITHOUT the test wrapper — for
/// use inside setUp-level harnesses that manage their own test().
void forEachPropCase(PropGen g, int iterations, void Function() body) {
  for (var i = 0; i < iterations; i++) {
    g.nextCase();
    body();
  }
}

/// Throws with case context — companion to [runPropCase] for direct use.
void propContext(PropGen g, void Function() body) => runPropCase(body, g);

/// Generates a random JSON document (safe subset).
dynamic jsonDoc(PropGen g, {int depth = 0}) => g.jsonValue(depth: depth);

/// Generates a random map with string keys — JSON object shape.
Map<String, dynamic> jsonMap(PropGen g, {int depth = 0}) {
  final v = g.jsonValue(depth: depth);
  if (v is Map) return {for (final e in v.entries) '${e.key}': e.value};
  return {'k': v};
}

/// Generates a random list.
List<dynamic> jsonList(PropGen g, {int depth = 0}) {
  final v = g.jsonValue(depth: depth);
  if (v is List) return List<dynamic>.of(v);
  return [v];
}

/// Escape hatch for lint: mark intentionally-unused helpers.
// ignore: unused_element
void _keepAlive() {}

/// Alias kept for readability in test files.
typedef PropCheck = void Function(PropGen g);

/// Runs a list of named properties under one test — groups related
/// invariants without multiplying test count.
void propertyGroup(String name, Map<String, PropCheck> properties) {
  group(name, () {
    for (final e in properties.entries) {
      propertyTest(e.key, e.value);
    }
  });
}

/// Runs one property per entry, each with its own seed offset —
/// independent failure domains within a group.
void propertyGroupSeeded(
  String name,
  Map<String, ({PropCheck body, int seed})> properties,
) {
  group(name, () {
    for (final e in properties.entries) {
      propertyTest(e.key, e.value.body, seed: e.value.seed);
    }
  });
}

/// Asserts [body] does not throw for the generated input — the "total
/// function" property shape.
/// Runs [body] under case context — the "must not throw" shape used by
/// fuzz-style properties; [what] labels the input in failure reports.
void expectTotal(PropGen g, void Function() body, String what) {
  runPropCase(body, g);
}

/// Compares two values for property assertions with context.
void expectEqProp<T>(T actual, T expected, String what) {
  expect(actual, expected, reason: what);
}

/// Asserts a string is non-empty after trim.
void expectNonEmptyProp(String s, String what) {
  expect(s.trim(), isNotEmpty, reason: what);
}

/// Asserts a value is within [min]..[max] inclusive.
void expectInRangeProp(num v, num min, num max, String what) {
  expect(v, inInclusiveRange(min, max), reason: what);
}

/// Returns true when [s] contains only ASCII printable + common
/// whitespace — used to assert messages stay log-safe.
bool isLogSafe(String s) =>
    s.runes.every((r) => r == 0x09 || r == 0x0A || (r >= 0x20 && r <= 0x7E));

/// Checks that a produced message contains no raw control bytes other
/// than newline/tab — failure summaries must stay readable in logs.
void expectLogSafeProp(String s, String what) {
  final bad = s.runes.where((r) => r < 0x20 && r != 0x09 && r != 0x0A);
  expect(bad, isEmpty, reason: '$what: control chars in ${propRepr(s)}');
}

/// Strips ANSI escapes — defensive for messages that may embed them.
String stripAnsi(String s) => s.replaceAll(RegExp(r'\x1B\[[0-9;]*m'), '');

/// Normalizes whitespace for comparison in properties.
String normWs(String s) => s.replaceAll(RegExp(r'\s+'), ' ').trim();

/// Hashes a string deterministically (FNV-1a) — for equality checks
/// without storing big payloads.
int fnv1a(String s) {
  var h = 0x811c9dc5;
  for (final unit in s.codeUnits) {
    h ^= unit;
    h = (h * 0x01000193) & 0xFFFFFFFF;
  }
  return h;
}

/// Splits [s] into lines, trimming each — for output-parsing helpers.
List<String> linesOf(String s) =>
    s.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty).toList();

/// First [n] chars of [s] with ellipsis — compact failure context.
String headRepr(String s, [int n = 60]) =>
    s.length <= n ? s : '${s.substring(0, n)}…';

/// Pads [s] to width [w] for aligned failure output.
String padRepr(String s, [int w = 40]) =>
    s.padRight(w).length > w ? '${s.substring(0, w)}…' : s.padRight(w);

/// Groups generated cases by a key — for coverage assertions.
Map<K, int> coverage<K>(Iterable<(K, Object?)> pairs) {
  final out = <K, int>{};
  for (final (k, _) in pairs) {
    out[k] = (out[k] ?? 0) + 1;
  }
  return out;
}

/// Asserts [map] has at least [min] distinct keys.
void expectCoverage<K>(Map<K, int> map, int min, String what) {
  expect(map.length, greaterThanOrEqualTo(min), reason: what);
}

/// Flattens nested iterables one level — test convenience.
List<T> flatten<T>(Iterable<Iterable<T>> nested) => [
  for (final inner in nested) ...inner,
];

/// Cartesian product of two lists — small, test-only.
List<(A, B)> product<A, B>(List<A> as, List<B> bs) => [
  for (final a in as)
    for (final b in bs) (a, b),
];

/// Asserts every element satisfies [pred].
void expectAll<T>(
  Iterable<T> items,
  bool Function(T) pred,
  String Function(T) describe,
  String what,
) {
  for (final item in items) {
    if (!pred(item)) {
      failProp('$what: ${describe(item)} violates property');
    }
  }
}

/// Runs [body] and returns the thrown error, or null — for
/// "must not throw" inverted checks in debugging only.
Object? captureThrow(void Function() body) {
  try {
    body();
    return null;
  } catch (e) {
    return e;
  }
}

/// Asserts [body] throws — rare in properties (totality preferred).
void expectThrowsProp(void Function() body, String what) {
  expect(() => body(), throwsA(anything), reason: what);
}

/// Marks a slow property — pairs with [kPropertyIterationsHeavy].
const kSlowProperty = 'slow';

/// Seed offsets per property index — decorrelates generators inside
/// a group so one bad input domain doesn't mask another.
int seedFor(int base, int index) => base + index * 0x9E3779B9;

/// Generates a random boolean-ish tri-state for nullable fields.
bool? triState(PropGen g) => switch (g.intIn(0, 2)) {
  0 => true,
  1 => false,
  _ => null,
};

/// Generates a small positive int — sizes, counts, exit codes.
int smallInt(PropGen g, [int max = 10]) => g.intIn(1, max);

/// Generates a random exit-code-like int (signals are negative).
int exitCodeLike(PropGen g) => switch (g.intIn(0, 9)) {
  0 || 1 || 2 => g.intIn(0, 2),
  3 => g.intIn(3, 125),
  4 => g.intIn(126, 255),
  5 => -g.intIn(1, 31), // signal death
  6 => 1 << g.intIn(0, 30), // large
  _ => g.intIn(-5, 300),
};

/// Asserts a list is sorted ascending per [compare].
void expectSortedProp<T>(
  List<T> items,
  int Function(T, T) compare,
  String what,
) {
  for (var i = 1; i < items.length; i++) {
    expect(
      compare(items[i - 1], items[i]),
      lessThanOrEqualTo(0),
      reason: '$what: ${propRepr(items[i - 1])} > ${propRepr(items[i])}',
    );
  }
}

/// Asserts a map's keys are all present in [allowed].
void expectKeysWithinProp<K, V>(Map<K, V> map, Set<K> allowed, String what) {
  for (final k in map.keys) {
    expect(allowed.contains(k), isTrue, reason: '$what: unexpected key $k');
  }
}

/// Generates a random subset of [universe] — for set-property tests.
Set<T> subsetOf<T>(PropGen g, List<T> universe) => {
  for (final v in universe)
    if (g.boolean()) v,
};

/// Asserts set equality ignoring order.
void expectSetEqProp<T>(Set<T> a, Set<T> b, String what) {
  expect(a, equals(b), reason: what);
}

/// Generates a random permutation — for sort-idempotence checks.
List<T> shuffled<T>(PropGen g, List<T> items) {
  final out = List<T>.of(items);
  for (var i = out.length - 1; i > 0; i--) {
    final j = g.intIn(0, i);
    final tmp = out[i];
    out[i] = out[j];
    out[j] = tmp;
  }
  return out;
}

/// Asserts sorting is idempotent: sort(sort(x)) == sort(x).
void expectSortIdempotentProp<T>(
  List<T> items,
  int Function(T, T) compare,
  String what,
) {
  final once = List<T>.of(items)..sort(compare);
  final twice = List<T>.of(once)..sort(compare);
  expect(twice, equals(once), reason: what);
}

/// Asserts sorting preserves the multiset of elements.
void expectSortPreservesProp<T>(
  List<T> items,
  int Function(T, T) compare,
  String what,
) {
  final sorted = List<T>.of(items)..sort(compare);
  expect(sorted, unorderedEquals(items), reason: what);
}

/// Asserts a comparator is antisymmetric on the given pairs.
void expectAntisymmetricProp<T>(
  List<T> items,
  int Function(T, T) compare,
  String what,
) {
  for (final a in items) {
    for (final b in items) {
      expect(
        compare(a, b),
        -compare(b, a),
        reason: '$what: compare($a,$b) != -compare($b,$a)',
      );
    }
  }
}

/// Asserts a comparator is transitive on random triples.
void expectTransitiveProp<T>(
  PropGen g,
  List<T> items,
  int Function(T, T) compare,
  String what, {
  int triples = 200,
}) {
  for (var i = 0; i < triples; i++) {
    final a = g.pick(items);
    final b = g.pick(items);
    final c = g.pick(items);
    if (compare(a, b) <= 0 && compare(b, c) <= 0) {
      expect(
        compare(a, c),
        lessThanOrEqualTo(0),
        reason: '$what: $a <= $b <= $c but compare($a,$c) > 0',
      );
    }
  }
}

/// Asserts compare(x,x) == 0 for all items (reflexivity of equality).
void expectReflexiveProp<T>(
  List<T> items,
  int Function(T, T) compare,
  String what,
) {
  for (final a in items) {
    expect(compare(a, a), 0, reason: '$what: compare($a,$a) != 0');
  }
}

/// Generates a random HTTP status from the corpus + noise.
int httpStatus(PropGen g) =>
    g.boolean() ? g.pick(kHttpCorpus) : g.intIn(100, 599);

/// Wraps [f] result — captures the produced value for multi-assert
/// properties without recomputing.
T capture<T>(T Function() f) => f();

/// Asserts two independently-computed results are identical —
/// determinism property.
void expectDeterministicProp<T>(
  T Function() f,
  bool Function(T, T) eq,
  String what,
) {
  final a = f();
  final b = f();
  expect(eq(a, b), isTrue, reason: what);
}

/// Equality for RetrySpec-like values via JSON encoding.
bool jsonEq(Object? a, Object? b) =>
    jsonEncodeForTest(a) == jsonEncodeForTest(b);

/// JSON-encodes with sorted keys for stable comparison.
String jsonEncodeForTest(Object? v) {
  // dart:convert is imported lazily to keep this file import-light.
  return _jsonEncode(v);
}

String _jsonEncode(Object? v) {
  // Local import to avoid a top-level dart:convert dependency in a
  // file most tests only use for generators.
  return const JsonEncoder.withIndent(null).convert(_sortJson(v));
}

/// Sorts map keys recursively for canonical JSON.
Object? _sortJson(Object? v) => switch (v) {
  Map() => {
    for (final e
        in v.entries.toList()..sort((a, b) => '${a.key}'.compareTo('${b.key}')))
      '${e.key}': _sortJson(e.value),
  },
  List() => [for (final e in v) _sortJson(e)],
  _ => v,
};

/// Re-export PropGen for test files that import only this file.
// (already public)

/// Marks the file's helpers as used by the analyzer.
// ignore: unused_element
const int _kKeepAlive = kPropertySeed;

/// Version of the harness — bump when generator semantics change so
/// recorded failure seeds stay interpretable.
const kPropertyHarnessVersion = 1;

/// Doc anchor for the property suite — referenced by scorecard.
const kPropertySuiteDoc = 'test/property/';

/// Whether to run the heavy iteration count — env override for CI
/// debugging; defaults to the fast count.
int propertyIterations({bool heavy = false}) =>
    heavy ? kPropertyIterationsHeavy : kPropertyIterations;

/// Runs [body] with a fresh generator at [seed] — manual replay of a
/// recorded failure: `PropGen(seed)..nextCase()..caseIndex = N`.
void replayCase(int seed, int caseIndex, void Function(PropGen) body) {
  final g = PropGen(seed)..caseIndex = caseIndex - 1;
  g.nextCase();
  body(g);
}

/// Asserts [items] contains no duplicates under [key].
void expectNoDuplicatesProp<T>(
  List<T> items,
  Object? Function(T) key,
  String what,
) {
  expectUnique(items, key, what);
}

/// Generates a random tag id list — for set/facet properties.
List<String> tagIds(PropGen g, {int max = 8}) => [
  for (var i = 0; i < g.intIn(0, max); i++) g.kebabId(),
];

/// Generates a random map category→set for facet selection.
Map<String, Set<String>> facetSelection(PropGen g) {
  const cats = ['desktop', 'purpose', 'installation'];
  return {
    for (final c in cats)
      if (g.boolean()) c: {for (var i = 0; i < g.intIn(1, 4); i++) g.kebabId()},
  };
}

/// Asserts facet matching is monotone: adding tags never un-matches.
void expectFacetMonotoneProp(
  Set<String> base,
  Set<String> extra,
  Map<String, Set<String>> selection,
  String what,
) {
  final before = tagsMatchFacetsForTest(base, selection);
  final after = tagsMatchFacetsForTest({...base, ...extra}, selection);
  expect(after || !before, isTrue, reason: what);
}

/// Indirection so this file needn't import feature code — tests wire
/// the real function in.
bool tagsMatchFacetsForTest(Set<String> tags, Map<String, Set<String>> sel) =>
    _tagsMatch(tags, sel);

bool _tagsMatch(Set<String> tags, Map<String, Set<String>> sel) {
  for (final e in sel.entries) {
    if (e.value.isEmpty) continue;
    if (tags.intersection(e.value).isEmpty) return false;
  }
  return true;
}

/// Asserts map values are all non-empty collections.
void expectValuesNonEmptyProp<V>(
  Map<String, V> map,
  bool Function(V) nonEmpty,
  String what,
) {
  for (final e in map.entries) {
    expect(nonEmpty(e.value), isTrue, reason: '$what: ${e.key} empty');
  }
}

/// Asserts every string in [items] round-trips through [f] unchanged
/// when [f] is expected to be identity on valid inputs.
void expectIdentityProp<T>(
  List<T> items,
  T Function(T) f,
  bool Function(T, T) eq,
  String what,
) {
  for (final item in items) {
    expect(eq(f(item), item), isTrue, reason: '$what: ${propRepr(item)}');
  }
}

/// Generates a random enum value — requires the enum's values list.
T randomEnum<T extends Enum>(PropGen g, List<T> values) =>
    values[g.intIn(0, values.length - 1)];

/// Asserts [value] resolves to a member of [values] — enum totality.
void expectEnumMemberProp<T extends Enum>(
  T value,
  List<T> values,
  String what,
) {
  expect(values, contains(value), reason: what);
}

/// Generates a random ISO-ish date string.
String isoDate(PropGen g) =>
    '${g.intIn(1970, 2030)}-${g.intIn(1, 12).toString().padLeft(2, '0')}-'
    '${g.intIn(1, 28).toString().padLeft(2, '0')}';

/// Generates random bytes as a UTF-8 string (may contain invalid
/// sequences when decoded strictly — parsers must cope).
String utf8Fuzz(PropGen g, {int maxLen = 256}) {
  final bytes = <int>[];
  final len = g.intIn(0, maxLen);
  for (var i = 0; i < len; i++) {
    bytes.add(g.intIn(0, 255));
  }
  return latin1(bytes);
}

/// Asserts a duration-like int is non-negative.
void expectNonNegativeProp(num v, String what) {
  expect(v, greaterThanOrEqualTo(0), reason: what);
}

/// Counts how many generated cases satisfy [pred] — coverage check.
int countWhere<T>(
  PropGen g,
  int iterations,
  T Function() gen,
  bool Function(T) pred,
) {
  var n = 0;
  for (var i = 0; i < iterations; i++) {
    g.nextCase();
    if (pred(gen())) n++;
  }
  return n;
}

/// Asserts at least [min] of [iterations] generated cases satisfy
/// [pred] — ensures the generator reaches interesting regions.
void expectReachable<T>(
  PropGen g,
  int iterations,
  T Function() gen,
  bool Function(T) pred,
  int min,
  String what,
) {
  final n = countWhere(g, iterations, gen, pred);
  expect(n, greaterThanOrEqualTo(min), reason: '$what: only $n cases');
}

/// Asserts a generated value is JSON-encodable — round-trip safety.
void expectJsonSafeProp(Object? v, String what) {
  Object? roundTrip;
  try {
    roundTrip = jsonDecode(jsonEncodeForTest(_sortJson(v)));
  } catch (e) {
    failProp('$what: not JSON-encodable: $e');
  }
  expect(roundTrip, isNotNull, reason: what);
}

/// A tiny wrapper bundling seed+iterations for repeated property runs.
class Property {
  const Property({
    this.seed = kPropertySeed,
    this.iterations = kPropertyIterations,
  });
  final int seed;
  final int iterations;

  /// Runs [body] as a flutter test with this config.
  void run(String description, void Function(PropGen g) body) {
    propertyTest(description, body, seed: seed, iterations: iterations);
  }

  /// Runs [body] inside an existing test (manual loop control).
  void forEach(void Function(PropGen g) body) {
    final g = PropGen(seed);
    forEachPropCase(g, iterations, () => body(g));
  }
}

/// Common property configurations.
const kFastProperty = Property();
const kHeavyProperty = Property(iterations: kPropertyIterationsHeavy);

/// Checks that a string looks like a plausible tag/id (non-empty,
/// no whitespace-only) — loose invariant for label inputs.
bool plausibleId(String s) =>
    s.trim().isNotEmpty && !s.contains(RegExp(r'\s{2,}'));

/// Generates plausible ids biased toward the real vocabulary shape.
String plausibleIdGen(PropGen g) =>
    g.boolean() ? g.kebabId() : g.string(maxLen: 16);

/// Asserts all strings in [items] are plausible ids.
void expectPlausibleIdsProp(Iterable<String> items, String what) {
  for (final s in items) {
    expect(plausibleId(s), isTrue, reason: '$what: ${propRepr(s)}');
  }
}

/// Returns the most frequent element — for mode checks.
T? mode<T>(Iterable<T> items) {
  final counts = <T, int>{};
  T? best;
  var bestN = 0;
  for (final item in items) {
    final n = (counts[item] ?? 0) + 1;
    counts[item] = n;
    if (n > bestN) {
      bestN = n;
      best = item;
    }
  }
  return best;
}

/// Asserts [items] has at least [min] distinct values.
void expectMinDistinct<T>(Iterable<T> items, int min, String what) {
  expect(items.toSet().length, greaterThanOrEqualTo(min), reason: what);
}

/// Asserts a numeric value is finite (not NaN/Infinity).
void expectFiniteProp(num v, String what) {
  expect(v.isFinite, isTrue, reason: what);
}

/// Generates a random duration in ms — for timeout properties.
int durationMs(PropGen g, {int max = 60000}) => g.intIn(0, max);

/// Asserts two strings share a common prefix of at least [n] chars —
/// prefix property for hierarchical ids.
void expectCommonPrefixProp(String a, String b, int n, String what) {
  var i = 0;
  while (i < n && i < a.length && i < b.length && a[i] == b[i]) {
    i++;
  }
  expect(i, greaterThanOrEqualTo(n), reason: what);
}

/// Splits a kebab id into segments — for hierarchical checks.
List<String> idSegments(String id) =>
    id.split('-').where((s) => s.isNotEmpty).toList();

/// Asserts every segment of [id] is non-empty lowercase alnum —
/// strict kebab-id shape.
void expectKebabShapeProp(String id, String what) {
  for (final seg in idSegments(id)) {
    expect(
      RegExp(r'^[a-z0-9]+$').hasMatch(seg),
      isTrue,
      reason: '$what: bad segment "$seg" in "$id"',
    );
  }
}

/// Generates a strictly-kebab id (guaranteed shape).
String strictKebab(PropGen g) {
  final parts = g.intIn(1, 4);
  final buf = StringBuffer();
  for (var p = 0; p < parts; p++) {
    if (p > 0) buf.write('-');
    final len = g.intIn(1, 8);
    for (var i = 0; i < len; i++) {
      buf.write(String.fromCharCode(0x61 + g.intIn(0, 25)));
    }
  }
  return buf.toString();
}

/// Asserts string [a] is a prefix of [b] or vice versa — for
/// hierarchical id containment.
void expectPrefixRelatedProp(String a, String b, String what) {
  expect(
    a.startsWith(b) || b.startsWith(a),
    isTrue,
    reason: '$what: "$a" and "$b" unrelated',
  );
}

/// Generates random whitespace-padded strings — trim invariance.
String paddedString(PropGen g) =>
    ' ${g.string(maxLen: 20)} ${g.pick(['', ' ', '\t', '\n'])}';

/// Asserts trimming is idempotent.
void expectTrimIdempotentProp(String s, String what) {
  expect(s.trim().trim(), s.trim(), reason: what);
}

/// Asserts case-folding is idempotent.
void expectCasefoldIdempotentProp(String s, String what) {
  expect(s.toLowerCase().toLowerCase(), s.toLowerCase(), reason: what);
}

/// Generates a random port number — for URL/endpoint properties.
int portLike(PropGen g) => g.pick([22, 80, 443, 5900, 8006, g.intIn(1, 65535)]);

/// Asserts a port is in valid TCP/UDP range.
void expectValidPortProp(int port, String what) {
  expect(port, inInclusiveRange(1, 65535), reason: what);
}

/// Generates a random file-size-like int (bytes).
int sizeLike(PropGen g) =>
    g.pick([0, 1, 512, 4096, 1 << 20, g.intIn(0, 1 << 40)]);

/// Asserts a size is non-negative.
void expectNonNegativeSizeProp(int size, String what) {
  expect(size, greaterThanOrEqualTo(0), reason: what);
}

/// Generates a random semver-ish triple.
String semverLike(PropGen g) =>
    '${g.intIn(0, 20)}.${g.intIn(0, 30)}.${g.intIn(0, 30)}';

/// Parses a semver-ish string into comparable ints — for ordering
/// properties (returns null on parse failure).
List<int>? parseSemver(String s) {
  final parts = s.split('.');
  if (parts.length != 3) return null;
  final out = <int>[];
  for (final p in parts) {
    final v = int.tryParse(p);
    if (v == null) return null;
    out.add(v);
  }
  return out;
}

/// Compares two semver triples lexicographically.
int compareSemver(List<int> a, List<int> b) {
  for (var i = 0; i < 3; i++) {
    final c = a[i].compareTo(b[i]);
    if (c != 0) return c;
  }
  return 0;
}

/// Asserts semver comparison is a valid total order on the corpus.
void expectSemverOrderProp(List<String> corpus, String what) {
  final parsed = <String, List<int>>{};
  for (final s in corpus) {
    final p = parseSemver(s);
    if (p != null) parsed[s] = p;
  }
  final keys = parsed.keys.toList();
  expectAntisymmetricProp(
    keys,
    (a, b) => compareSemver(parsed[a]!, parsed[b]!),
    what,
  );
  expectReflexiveProp(
    keys,
    (a, b) => compareSemver(parsed[a]!, parsed[b]!),
    what,
  );
  expectTransitiveProp(
    PropGen(kPropertySeed),
    keys,
    (a, b) => compareSemver(parsed[a]!, parsed[b]!),
    what,
  );
}

/// Generates a random boolean vector — for flag-combination tests.
List<bool> boolVector(PropGen g, int n) => [
  for (var i = 0; i < n; i++) g.boolean(),
];

/// Interprets a bool vector as a bitmask int.
int bitmask(List<bool> v) {
  var m = 0;
  for (var i = 0; i < v.length; i++) {
    if (v[i]) m |= 1 << i;
  }
  return m;
}

/// Asserts bitmask round-trips: bits set in mask match vector.
void expectBitmaskRoundTripProp(List<bool> v, String what) {
  final m = bitmask(v);
  for (var i = 0; i < v.length; i++) {
    expect(((m >> i) & 1) == 1, v[i], reason: what);
  }
}

/// Generates a random hex string — for checksum/digest properties.
String hexString(PropGen g, {int len = 64}) {
  const digits = '0123456789abcdef';
  return String.fromCharCodes(
    List.generate(len, (_) => digits.codeUnitAt(g.intIn(0, 15))),
  );
}

/// Asserts a hex string has valid charset and length.
void expectHexShapeProp(String s, int len, String what) {
  expect(s.length, len, reason: what);
  expect(RegExp(r'^[0-9a-f]+$').hasMatch(s), isTrue, reason: what);
}

/// Generates a random base64-ish string.
String base64Like(PropGen g, {int len = 32}) {
  const chars =
      'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/=';
  return String.fromCharCodes(
    List.generate(len, (_) => chars.codeUnitAt(g.intIn(0, chars.length - 1))),
  );
}

/// Asserts base64-ish string has valid charset.
void expectBase64ShapeProp(String s, String what) {
  expect(RegExp(r'^[A-Za-z0-9+/=]+$').hasMatch(s), isTrue, reason: what);
}

/// Generates a random URL path segment.
String urlSegment(PropGen g) =>
    g.string(maxLen: 16, alphabet: 'abcdefghijklmnopqrstuvwxyz0123456789-_.~');

/// Asserts a URL segment has no reserved chars.
void expectUrlSegmentSafeProp(String s, String what) {
  expect(RegExp(r'^[a-zA-Z0-9\-_.~]*$').hasMatch(s), isTrue, reason: what);
}

/// Generates a random mime-type-ish string.
String mimeLike(PropGen g) =>
    '${g.pick(['application', 'text', 'image', 'audio', 'video'])}/'
    '${g.pick(['json', 'xml', 'octet-stream', 'png', 'iso9660-image'])}';

/// Asserts mime type has type/subtype shape.
void expectMimeShapeProp(String s, String what) {
  expect(s.contains('/'), isTrue, reason: what);
  final parts = s.split('/');
  expect(parts.length, 2, reason: what);
  expect(parts.every((p) => p.isNotEmpty), isTrue, reason: what);
}

/// Generates a random log-level string.
String logLevel(PropGen g) =>
    g.pick(['INFO', 'WARNING', 'SEVERE', 'SHOUT', 'FINE', 'FINER']);

/// Asserts log level is a known value.
void expectLogLevelValidProp(String level, String what) {
  expect(
    [
      'INFO',
      'WARNING',
      'SEVERE',
      'SHOUT',
      'FINE',
      'FINER',
      'CONFIG',
      'FINEST',
    ].contains(level),
    isTrue,
    reason: what,
  );
}

/// Generates a random operation kind wire string.
String opKindWire(PropGen g) =>
    g.pick(['download', 'provision', 'delete', 'snapshot', 'start', 'stop']);

/// Asserts op kind wire is non-empty kebab.
void expectOpKindWireProp(String s, String what) {
  expectNonEmptyProp(s, what);
  expectKebabShapeProp(s, what);
}

/// Generates a random timestamp ISO string.
String isoTimestamp(PropGen g) =>
    '${isoDate(g)}T${g.intIn(0, 23).toString().padLeft(2, '0')}:'
    '${g.intIn(0, 59).toString().padLeft(2, '0')}:'
    '${g.intIn(0, 59).toString().padLeft(2, '0')}.000Z';

/// Parses an ISO timestamp — returns null on failure.
DateTime? parseIsoTimestamp(String s) {
  try {
    return DateTime.parse(s);
  } catch (_) {
    return null;
  }
}

/// Asserts generated ISO timestamps parse successfully.
void expectIsoTimestampParsesProp(String s, String what) {
  expect(parseIsoTimestamp(s), isNotNull, reason: what);
}

/// Generates a random percentage value 0-100+.
double percentLike(PropGen g) => g.intIn(-10, 150) + g.intIn(0, 99) / 100;

/// Asserts a percentage is finite.
void expectPercentFiniteProp(double p, String what) {
  expectFiniteProp(p, what);
}

/// Clamps a percentage to 0..1 — mirrors download progress handling.
double clampProgress(double p) => p.clamp(0.0, 1.0);

/// Asserts clamping is idempotent and bounds-respecting.
void expectClampProgressProp(double p, String what) {
  final c = clampProgress(p);
  expect(c, inInclusiveRange(0.0, 1.0), reason: what);
  expect(clampProgress(c), c, reason: what);
}

/// Generates a random byte size string like "1.5G".
String sizeString(PropGen g) {
  final num = g.intIn(1, 999);
  final unit = g.pick(['K', 'M', 'G', 'T', 'B']);
  return '$num$unit';
}

/// Parses a size string — returns bytes or null.
int? parseSizeString(String s) {
  final m = RegExp(r'^(\d+(?:\.\d+)?)([KMGT]?B?)$').firstMatch(s.trim());
  if (m == null) return null;
  final value = double.tryParse(m.group(1)!);
  if (value == null) return null;
  final mult = switch (m.group(2)!.toUpperCase()) {
    'K' || 'KB' => 1024,
    'M' || 'MB' => 1024 * 1024,
    'G' || 'GB' => 1024 * 1024 * 1024,
    'T' || 'TB' => 1024 * 1024 * 1024 * 1024,
    _ => 1,
  };
  return (value * mult).round();
}

/// Asserts generated size strings parse to non-negative ints.
void expectSizeParsesProp(String s, String what) {
  final v = parseSizeString(s);
  expect(v, isNotNull, reason: what);
  expectNonNegativeSizeProp(v!, what);
}

/// Generates a random flag-like arg.
String flagLike(PropGen g) => '--${g.kebabId(maxLen: 16)}';

/// Asserts a flag starts with -- and has no spaces.
void expectFlagShapeProp(String s, String what) {
  expect(s.startsWith('--'), isTrue, reason: what);
  expect(s.contains(' '), isFalse, reason: what);
}

/// Generates a random conf key=value line.
String confLine(PropGen g) =>
    '${g.pick(['ram', 'cpu', 'disk', 'guest_os', 'display'])}='
    '"${g.string(maxLen: 12, alphabet: 'abcdefghijklmnopqrstuvwxyz0123456789 -_.,')}"';

/// Asserts a conf line has `key="value"` shape.
void expectConfLineShapeProp(String s, String what) {
  expect(RegExp(r'^[a-z_]+="[^"]*"$').hasMatch(s), isTrue, reason: what);
}
