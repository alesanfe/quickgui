import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/application/ports/automation_backend.dart';

/// AUT-EVI-003/AUT-STA-004: parsing of the new port payloads —
/// verify-artifacts verdicts and list summaries carrying opId.
void main() {
  group('AutomationIntegrityResult', () {
    test('parses a full verdict', () {
      final r = AutomationIntegrityResult.fromJson({
        'checked': 6,
        'ok': 6,
        'bad': 0,
        'results': [
          {'path': 'serial.log', 'status': 'ok'},
          {'path': 'SHA256SUMS', 'status': 'ok'},
        ],
      })!;
      expect(r.checked, 6);
      expect(r.ok, 6);
      expect(r.bad, 0);
      expect(r.isValid, isTrue);
      expect(r.results['serial.log'], 'ok');
    });

    test('flags mismatches and missing files', () {
      final r = AutomationIntegrityResult.fromJson({
        'checked': 3,
        'ok': 1,
        'bad': 2,
        'results': [
          {'path': 'a.log', 'status': 'ok'},
          {'path': 'b.log', 'status': 'mismatch'},
          {'path': 'c.log', 'status': 'missing'},
        ],
      })!;
      expect(r.isValid, isFalse);
      expect(r.results['b.log'], 'mismatch');
      expect(r.results['c.log'], 'missing');
    });

    test('rejects non-map payloads and error envelopes', () {
      expect(AutomationIntegrityResult.fromJson('nope'), isNull);
      expect(AutomationIntegrityResult.fromJson([1, 2]), isNull);
      expect(AutomationIntegrityResult.fromJson(null), isNull);
      // v1 error envelope from an old engine / missing manifest.
      expect(
        AutomationIntegrityResult.fromJson({
          'error': {'code': 'NO_MANIFEST', 'message': 'no SHA256SUMS'},
        }),
        isNull,
      );
      expect(AutomationIntegrityResult.fromJson({'checked': 3}), isNull);
    });
  });

  group('AutomationRunSummary.opId', () {
    test('parses opId for status polling', () {
      final s = AutomationRunSummary.fromJson({
        'runId': 'run-1',
        'vmDir': '/tmp/vm',
        'status': 'running',
        'opId': 'op-42',
      })!;
      expect(s.opId, 'op-42');
      expect(s.isTerminal, isFalse);
    });

    test('missing opId stays empty (legacy state files)', () {
      final s = AutomationRunSummary.fromJson({
        'runId': 'run-2',
        'vmDir': '/tmp/vm',
        'status': 'completed',
      })!;
      expect(s.opId, isEmpty);
      expect(s.isTerminal, isTrue);
    });
  });
}
