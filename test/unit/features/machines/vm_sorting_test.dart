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
    }) {
      final copy = List.of(vms);
      sortVmNames(
        copy,
        key,
        isRunning: isRunning ?? neverRunning,
        confOf: confOf ?? noConf,
        modifiedOf: modifiedOf ?? noMtime,
      );
      return copy;
    }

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
