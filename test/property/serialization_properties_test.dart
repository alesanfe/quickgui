import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';

import '../support/property_testing.dart';

/// E11 property tests: persisted operation/retry payloads must
/// round-trip losslessly and reject malformed input without throwing —
/// the activity journal survives app restarts through these codecs.
void main() {
  group('RetrySpec JSON round-trip', () {
    RetrySpec genSpec(PropGen g) => RetrySpec(
      command: g.kebabId(),
      arguments: [for (var i = 0; i < g.intIn(0, 6); i++) g.string(maxLen: 16)],
      parameters: g.boolean() ? g.jsonMap() : null,
      requiresConfirmation: g.boolean(),
      regeneratesPlan: g.boolean(),
      idempotent: g.boolean(),
    );

    propertyTest('toJson → encode → decode → fromJson preserves the spec', (g) {
      final spec = genSpec(g);
      final wire = jsonDecode(jsonEncode(spec.toJson()));
      final back = RetrySpec.fromJson(wire);
      expect(back, isNotNull, reason: 'valid spec rejected');
      // Deep equality on the re-encoded form — catches dropped or
      // mutated fields regardless of map ordering.
      expect(
        jsonEncode(back!.toJson()),
        jsonEncode(spec.toJson()),
        reason: 'round-trip drift for ${propRepr(spec.toJson())}',
      );
    });

    propertyTest('fromJson never throws on arbitrary JSON', (g) {
      final input = g.jsonValue();
      expectTotal(g, () {
        final spec = RetrySpec.fromJson(input);
        if (spec == null) return;
        // Well-formedness contract: command is a string, arguments a
        // list of strings, parameters (if present) a map.
        expect(spec.command, isA<String>());
        expect(spec.arguments, everyElement(isA<String>()));
        expect(spec.parameters == null || spec.parameters is Map, isTrue);
      }, 'input=${propRetrySpecInput(input)}');
    });

    propertyTest('download retry parameters survive the round-trip', (g) {
      // The E10 payload shape: os/release/edition/flags/directory —
      // must survive persistence byte-for-byte semantically.
      final spec = RetrySpec(
        command: 'download-image',
        arguments: [g.kebabId(), g.versionLike(), '--arch', 'x86_64'],
        parameters: {
          'os': g.kebabId(),
          'release': g.versionLike(),
          'edition': g.kebabId(),
          'flags': [for (var i = 0; i < g.intIn(0, 3); i++) '--${g.kebabId()}'],
          'directory': '/tmp/${g.kebabId()}',
          'configuration': {'ram': '4G', 'cpu': '4'},
        },
        idempotent: true,
      );
      final wire = jsonDecode(jsonEncode(spec.toJson()));
      final back = RetrySpec.fromJson(wire)!;
      final params = back.parameters!;
      expect(params['os'], spec.parameters!['os']);
      expect(params['release'], spec.parameters!['release']);
      expect(params['edition'], spec.parameters!['edition']);
      expect(params['flags'], spec.parameters!['flags']);
      expect(params['directory'], spec.parameters!['directory']);
      expect(params['configuration'], spec.parameters!['configuration']);
    });

    test('fromJson rejects non-map and missing-field inputs', () {
      for (final bad in [
        null,
        'string',
        42,
        <dynamic>[],
        <String, dynamic>{},
        {'command': 'x'},
        {'arguments': <dynamic>[]},
        {'command': 1, 'arguments': <dynamic>[]},
        {'command': 'x', 'arguments': 'notalist'},
      ]) {
        expect(RetrySpec.fromJson(bad), isNull, reason: '$bad');
      }
    });
  });

  group('OperationHistoryEntry JSON round-trip', () {
    OperationHistoryEntry genEntry(PropGen g) => OperationHistoryEntry(
      id: g.boolean() ? g.kebabId() : null,
      kind: OperationKind.values[g.intIn(0, OperationKind.values.length - 1)],
      target: g.string(maxLen: 30),
      startedAt: DateTime.fromMillisecondsSinceEpoch(
        g.intIn(0, 2000000000000),
        isUtc: true,
      ),
      completedAt: DateTime.fromMillisecondsSinceEpoch(
        g.intIn(0, 2000000000000),
        isUtc: true,
      ),
      status:
          OperationStatus.values[g.intIn(0, OperationStatus.values.length - 1)],
      message: g.string(maxLen: 60),
      failureCode: g.boolean() ? 'DOWNLOAD_${g.intIn(100, 999)}' : null,
      retryable: g.boolean(),
      retrySpec: g.boolean()
          ? RetrySpec(
              command: 'download-image',
              arguments: [g.kebabId()],
              parameters: <String, dynamic>{'os': g.kebabId()},
              idempotent: true,
            )
          : null,
      retryOf: g.boolean() ? g.kebabId() : null,
      backendOperationId: g.boolean() ? g.kebabId() : null,
    );

    propertyTest('entry survives encode/decode with identity fields', (g) {
      final entry = genEntry(g);
      final wire = jsonDecode(jsonEncode(entry.toJson()));
      final back = OperationHistoryEntry.fromJson(wire as Map<String, dynamic>);
      expect(back, isNotNull, reason: 'valid entry rejected');
      expect(back!.kind, entry.kind);
      expect(back.target, entry.target);
      expect(back.status, entry.status);
      expect(back.message, entry.message);
      expect(back.failureCode, entry.failureCode);
      expect(back.retryable, entry.retryable);
      expect(back.retryOf, entry.retryOf);
      expect(back.backendOperationId, entry.backendOperationId);
      expect(back.id, entry.id);
      expect(
        back.startedAt.toIso8601String(),
        entry.startedAt.toIso8601String(),
      );
      // Nested retrySpec round-trips too.
      if (entry.retrySpec != null) {
        expect(back.retrySpec, isNotNull);
        expect(
          jsonEncode(back.retrySpec!.toJson()),
          jsonEncode(entry.retrySpec!.toJson()),
        );
      }
    });

    propertyTest('fromJson tolerates arbitrary maps', (g) {
      final input = g.jsonMap();
      expectTotal(g, () {
        final entry = OperationHistoryEntry.fromJson(input);
        if (entry == null) return;
        // Whatever survives must have coherent terminal fields.
        expect(entry.target, isA<String>());
        expect(entry.message, isA<String>());
      }, 'input=${propRepr(input)}');
    });
  });
}

/// Compact input repr for failure messages.
String propRetrySpecInput(Object? v) {
  final s = propRepr(v);
  return s.length > 80 ? '${s.substring(0, 80)}…' : s;
}
