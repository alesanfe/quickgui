// Covers the library sorting contract (QGUI-P0-012): size/cpu parsing,
// deterministic tie-breaking on name, nulls-last for missing values and
// the per-key ordering semantics.
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/vm_sorting.dart';

void main() {
  group('parseSizeMb', () {
    test('parses the quickemu suffix grammar', () {
      expect(parseSizeMb('4G'), 4096);
      expect(parseSizeMb('512M'), 512);
      expect(parseSizeMb('64g'), 65536);
      expect(parseSizeMb('1T'), 1048576);
      expect(parseSizeMb('2048K'), 2);
      expect(parseSizeMb('2GB'), 2048);
    });

    test('bare numbers read as MiB', () {
      expect(parseSizeMb('2048'), 2048);
    });

    test('null, empty and garbage parse as unknown', () {
      expect(parseSizeMb(null), isNull);
      expect(parseSizeMb(''), isNull);
      expect(parseSizeMb('lots'), isNull);
      expect(parseSizeMb('G4'), isNull);
    });
  });

  group('parseCpuCores', () {
    test('positive integers only', () {
      expect(parseCpuCores('4'), 4);
      expect(parseCpuCores(' 2 '), 2);
      expect(parseCpuCores('0'), isNull);
      expect(parseCpuCores('-1'), isNull);
      expect(parseCpuCores('many'), isNull);
      expect(parseCpuCores(null), isNull);
    });
  });

  group('sortVmNames', () {
    bool neverRunning(String _) => false;
    Map<String, String?> noConf(String _) => const {};
    DateTime? noMtime(String _) => null;

    List<String> sorted(
      List<String> vms,
      String key, {
      bool Function(String)? isRunning,
      Map<String, String?> Function(String)? confOf,
      DateTime? Function(String)? modifiedOf,
      DateTime? Function(String)? createdOf,
      DateTime? Function(String)? lastUsedOf,
      DateTime? Function(String)? verifiedOf,
    }) {
      final copy = List.of(vms);
      sortVmNames(
        copy,
        key,
        isRunning: isRunning ?? neverRunning,
        confOf: confOf ?? noConf,
        modifiedOf: modifiedOf ?? noMtime,
        createdOf: createdOf,
        lastUsedOf: lastUsedOf,
        verifiedOf: verifiedOf,
      );
      return copy;
    }

    DateTime? Function(String) ts(Map<String, DateTime> map) =>
        (vm) => map[vm];
    final t1 = DateTime.utc(2024, 1, 1);
    final t2 = DateTime.utc(2024, 6, 1);
    final t3 = DateTime.utc(2024, 12, 1);

    test('created sorts newest-first with unknowns last', () {
      final result = sorted(
        ['old', 'newest', 'unknown', 'mid'],
        'created',
        createdOf: ts({'old': t1, 'mid': t2, 'newest': t3}),
      );
      expect(result, ['newest', 'mid', 'old', 'unknown']);
    });

    test('lastused sorts newest-first and falls back to name on ties', () {
      final result = sorted(
        ['beta', 'alpha', 'never'],
        'lastused',
        lastUsedOf: ts({'beta': t2, 'alpha': t2}),
      );
      expect(result, ['alpha', 'beta', 'never']);
    });

    test('verified sorts by test instant with untested last', () {
      final result = sorted(
        ['untested', 'recent', 'old'],
        'verified',
        verifiedOf: ts({'recent': t3, 'old': t1}),
      );
      expect(result, ['recent', 'old', 'untested']);
    });

    test('name sort is case-insensitive and explicit', () {
      expect(sorted(['beta', 'Alpha', 'gamma'], 'name'), [
        'Alpha',
        'beta',
        'gamma',
      ]);
    });

    test('running first keeps name order inside both groups', () {
      final result = sorted(
        ['alpha', 'beta', 'gamma', 'delta'],
        'running',
        isRunning: (vm) => vm == 'gamma' || vm == 'alpha',
      );
      expect(result, ['alpha', 'gamma', 'beta', 'delta']);
    });

    test('os sorts by guest_os then name', () {
      final result = sorted(
        ['zulu', 'mike', 'alpha'],
        'os',
        confOf: (vm) =>
            {
              'zulu': {'guest_os': 'windows'},
              'mike': {'guest_os': 'linux'},
              'alpha': {'guest_os': 'linux'},
            }[vm] ??
            const {},
      );
      expect(result, ['alpha', 'mike', 'zulu']);
    });

    test('ram sorts ascending with unknowns last', () {
      final result = sorted(
        ['big', 'small', 'mystery', 'mid'],
        'ram',
        confOf: (vm) =>
            {
              'big': {'ram': '8G'},
              'small': {'ram': '512M'},
              'mid': {'ram': '2G'},
            }[vm] ??
            const {},
      );
      expect(result, ['small', 'mid', 'big', 'mystery']);
    });

    test('cpu sorts ascending with unparseable last', () {
      final result = sorted(
        ['quad', 'single', 'weird'],
        'cpu',
        confOf: (vm) =>
            {
              'quad': {'cpu_cores': '4'},
              'single': {'cpu_cores': '1'},
              'weird': {'cpu_cores': 'lots'},
            }[vm] ??
            const {},
      );
      expect(result, ['single', 'quad', 'weird']);
    });

    test('disk sorts by disk_size ascending', () {
      final result = sorted(
        ['huge', 'tiny'],
        'disk',
        confOf: (vm) =>
            {
              'huge': {'disk_size': '128G'},
              'tiny': {'disk_size': '20G'},
            }[vm] ??
            const {},
      );
      expect(result, ['tiny', 'huge']);
    });

    test('modified sorts newest first, unknown mtime last', () {
      final now = DateTime.now();
      final result = sorted(
        ['old', 'new', 'nostat'],
        'modified',
        modifiedOf: (vm) =>
            {'old': now.subtract(const Duration(days: 9)), 'new': now}[vm],
      );
      expect(result, ['new', 'old', 'nostat']);
    });

    test('ties fall back to the name ordering deterministically', () {
      // Two machines with identical ram must order by name regardless
      // of input order — List.sort is not stable, so the comparator
      // itself carries the tie-breaker.
      Map<String, String?> confOf(String vm) => {
        'a': {'ram': '4G'},
        'b': {'ram': '4G'},
      }[vm]!;
      expect(sorted(['b', 'a'], 'ram', confOf: confOf), ['a', 'b']);
      expect(sorted(['a', 'b'], 'ram', confOf: confOf), ['a', 'b']);
    });

    test('unknown keys degrade to name order', () {
      expect(sorted(['b', 'a'], 'nonsense'), ['a', 'b']);
    });
  });
}
