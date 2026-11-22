import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/machines/domain/vm_config_value.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_parser.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_response.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

import '../support/property_testing.dart';

/// E11 fuzz properties: parsers and stores must degrade gracefully on
/// arbitrary/mutated input — never crash with an unexpected error type,
/// never silently accept garbage as valid.
void main() {
  group('QuickemuResponse.parse', () {
    propertyTest('only AppFailure or a valid response — never other throws', (
      g,
    ) {
      final input = g.boolean()
          ? mutateString(g, _validEnvelope())
          : fuzzBytes(g, maxLen: 2048);
      expectTotal(g, () {
        try {
          final r = QuickemuResponse.parse(
            input,
            command: 'probe',
            exitCode: 1,
          );
          // A returned response must be coherent.
          expect(r.command, isA<String>());
          expect(r.warnings, isA<List<dynamic>>());
          expect(r.errors, isA<List<dynamic>>());
        } on AppFailure {
          // Typed contract failure — the expected rejection path.
        }
      }, 'input=${propRepr(input)}');
    });

    test('valid v1 envelope parses with fields intact', () {
      final r = QuickemuResponse.parse(
        _validEnvelope(),
        command: 'probe',
        exitCode: 0,
      );
      expect(r.success, isTrue);
      expect(r.command, 'status');
      expect(r.quickemuVersion, '9.9.9');
    });

    test('envelope with hostile field types still parses', () {
      final hostile = jsonEncode({
        'schemaVersion': 1,
        'command': 42,
        'success': 'yes',
        'data': [
          1,
          2,
          {'x': null},
        ],
        'warnings': 'notalist',
        'errors': [
          42,
          'str',
          {'code': 'X'},
        ],
        'meta': 'notamap',
      });
      final r = QuickemuResponse.parse(hostile, command: 'probe');
      expect(r.command, 'probe'); // falls back to requested command
      expect(r.success, isFalse); // 'yes' != true
      expect(r.errors, hasLength(1)); // only the Map item survives
    });
  });

  group('catalogue parsers', () {
    propertyTest('parseOsCatalogueJson never throws', (g) {
      final input = g.boolean()
          ? mutateString(g, _validCatalogueJson())
          : fuzzBytes(g, maxLen: 4096);
      expectTotal(g, () {
        final rows = parseOsCatalogueJson(input);
        if (rows == null) return;
        for (final row in rows) {
          expect(row.length, greaterThanOrEqualTo(5));
          expect(row[0], isA<String>());
        }
      }, 'input=${propRepr(input)}');
    });

    propertyTest('parseCheckJsonResults never throws', (g) {
      final input = g.boolean()
          ? mutateString(g, _validCheckJson())
          : fuzzBytes(g, maxLen: 4096);
      expectTotal(g, () {
        final probes = parseCheckJsonResults(input);
        if (probes == null) return;
        for (final p in probes) {
          expect(p.os, isA<String>());
          expect(p.status, isA<String>());
        }
      }, 'input=${propRepr(input)}');
    });

    test('check-json envelope yields per-combination probes', () {
      final probes = parseCheckJsonResults(_validCheckJson())!;
      expect(probes, hasLength(2));
      expect(probes.first.os, 'alpine');
      expect(probes.first.status, 'pass');
      expect(probes.last.status, 'fail');
      expect(probes.last.reason, isNotEmpty);
    });

    test('check-json without results returns null', () {
      expect(parseCheckJsonResults('{"data":{}}'), isNull);
      expect(parseCheckJsonResults('not json'), isNull);
      expect(parseCheckJsonResults(''), isNull);
      expect(parseCheckJsonResults('{"data":{"results":"x"}}'), isNull);
    });

    propertyTest('parseOsCatalogueCsv is total', (g) {
      final input = fuzzBytes(g, maxLen: 2048);
      expectTotal(g, () {
        final rows = parseOsCatalogueCsv(input);
        expect(rows, isA<List<List<String>>>());
      }, 'input=${propRepr(input)}');
    });
  });

  group('VmConfigFileStore under mutation', () {
    const store = VmConfigFileStore();
    late Directory dir;
    late String conf;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('qe-prop-');
      conf = '${dir.path}/vm.conf';
    });
    tearDown(() => dir.deleteSync(recursive: true));

    propertyTest('read/write survive arbitrary key-value payloads', (g) {
      final pairs = g.jsonMap();
      expectTotal(g, () {
        for (final e in pairs.entries) {
          store.write(conf, e.key, '${e.value}');
        }
        // Every written key must read back literally — conf format
        // stores values verbatim, escaping only the syntax.
        for (final e in pairs.entries) {
          expect(
            store.read(conf, e.key),
            '${e.value}',
            reason: 'key=${e.key} value=${propRepr(e.value)}',
          );
        }
      }, 'pairs=$pairs');
    }, iterations: kPropertyIterationsHeavy);

    propertyTest('loadRaw/read tolerate mutated file bytes', (g) {
      const base = 'guest_os="linux"\nram="4G"\ncpu="4"\ndisk="50G"\n';
      late String mutated;
      expectTotal(g, () {
        mutated = mutateString(g, base);
        File(conf).writeAsStringSync(mutated);
        // Must not throw — corrupt confs degrade to partial reads.
        store.read(conf, 'ram');
        store.read(conf, 'guest_os');
      }, 'mutated');
    }, iterations: kPropertyIterationsHeavy);

    propertyTest('write/read honours the encode/decode codec contract', (g) {
      final value = g.string(
        maxLen: 40,
        alphabet: 'abcXYZ019 \t"\\=;#\$`{}[]()\n\r\x00\x01é🔥',
      );
      expectTotal(g, () {
        try {
          store.write(conf, 'test_key', value);
        } on VmConfigWriteException {
          // Fail-closed is a valid outcome: staged-content
          // verification refuses payloads that cannot round-trip
          // (e.g. lone surrogates when the generator splits an
          // astral char). Never a silent corruption.
          return;
        }
        // The store sanitizes through encodeVmValue: read-back equals
        // the codec round-trip, never the raw input when it carried
        // newlines (stripped by design — line-injection defence).
        expect(
          store.read(conf, 'test_key'),
          decodeVmValue(encodeVmValue(value)),
        );
      }, 'value=${propRepr(value)}');
    }, iterations: kPropertyIterationsHeavy);

    propertyTest('encodeVmValue output is line-safe (no CR/LF)', (g) {
      final value = g.string(
        maxLen: 60,
        alphabet: 'abcXYZ019 \t"\\=;#\$`{}[]()\n\r\x00\x01é🔥\n\r',
      );
      final encoded = encodeVmValue(value);
      expect(encoded.contains('\n'), isFalse, reason: 'newline leaked');
      expect(encoded.contains('\r'), isFalse, reason: 'CR leaked');
      // And the codec is injective modulo stripped newlines.
      if (!value.contains('\n') && !value.contains('\r')) {
        expect(decodeVmValue(encoded), value);
      }
    }, iterations: kPropertyIterationsHeavy);
  });
}

/// A minimal valid v1 envelope for mutation seeding.
String _validEnvelope() => jsonEncode({
  'schemaVersion': 1,
  'command': 'status',
  'success': true,
  'data': {'state': 'running'},
  'warnings': <dynamic>[],
  'errors': <dynamic>[],
  'meta': {
    'quickemuVersion': '9.9.9',
    'timestamp': '2026-11-19T00:00:00Z',
    'operationId': 'op-1',
  },
});

/// A minimal valid catalogue JSON array for mutation seeding.
String _validCatalogueJson() => jsonEncode([
  {
    'Display Name': 'Alpine Linux',
    'OS': 'alpine',
    'Release': '3.24',
    'Option': 'Standard',
    'Downloader': 'quickget',
    'Metadata': {
      'tags': ['linux'],
    },
  },
]);

/// A minimal valid --check-json envelope for mutation seeding.
String _validCheckJson() => jsonEncode({
  'schemaVersion': 1,
  'success': true,
  'data': {
    'results': [
      {
        'os': 'alpine',
        'release': '3.24',
        'edition': '',
        'arch': 'x86_64',
        'status': 'pass',
        'url': 'https://example.com/alpine.iso',
        'reason': '',
      },
      {
        'os': 'alpine',
        'release': '3.23',
        'edition': '',
        'arch': 'x86_64',
        'status': 'fail',
        'url': '',
        'reason': 'http 404',
      },
    ],
    'summary': {'pass': 1, 'fail': 1},
  },
});
