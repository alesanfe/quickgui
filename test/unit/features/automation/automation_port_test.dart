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

  group('AutomationRunSummary.copyWith (AUT-MODEL)', () {
    AutomationRunSummary full() => const AutomationRunSummary(
      runId: 'run-1',
      vmDir: '/tmp/vm',
      status: 'running',
      profile: 'p.toml',
      workdir: '/tmp/wd',
      artifactsDir: '/tmp/wd/vm/.quickprovision/run-1/artifacts',
      opId: 'op-9',
      origin: 'gui',
      profileHash: 'abc123',
      journalState: 'running',
      sshPort: 2222,
      completedIndex: 3,
      currentStep: 'verify',
      lastError: 'boom',
      resumable: true,
      external: false,
      createdAt: '2026-11-22T10:00:00Z',
      updatedAt: '2026-11-22T10:05:00Z',
      provider: 'nocloud-image',
    );

    test('modifying one field preserves every other field', () {
      final s = full();
      final c = s.copyWith(journalState: 'completed');
      expect(c.journalState, 'completed');
      expect(c, isNot(same(s)));
      // Round-trip equality: every untouched field must match —
      // this is the regression guard for the workdir/provider loss.
      expect(
        c,
        AutomationRunSummary(
          runId: s.runId,
          vmDir: s.vmDir,
          status: s.status,
          profile: s.profile,
          workdir: s.workdir,
          artifactsDir: s.artifactsDir,
          opId: s.opId,
          origin: s.origin,
          profileHash: s.profileHash,
          journalState: 'completed',
          sshPort: s.sshPort,
          completedIndex: s.completedIndex,
          currentStep: s.currentStep,
          lastError: s.lastError,
          resumable: s.resumable,
          external: s.external,
          createdAt: s.createdAt,
          updatedAt: s.updatedAt,
          provider: s.provider,
        ),
      );
      // Explicitly pin the fields that were silently dropped before.
      expect(c.workdir, '/tmp/wd');
      expect(c.provider, 'nocloud-image');
    });

    test('copyWith can clear a field to its empty default', () {
      final c = full().copyWith(lastError: '', opId: '');
      expect(c.lastError, isEmpty);
      expect(c.opId, isEmpty);
      expect(c.workdir, '/tmp/wd');
    });

    test('equality distinguishes summaries that differ in any field', () {
      final s = full();
      expect(s, full());
      expect(s.hashCode, full().hashCode);
      expect(s == s.copyWith(provider: 'other'), isFalse);
      expect(s == s.copyWith(workdir: '/elsewhere'), isFalse);
      expect(
        s ==
            const AutomationRunSummary(
              runId: 'run-1',
              vmDir: '/v',
              status: 'running',
            ),
        isFalse,
      );
    });
  });
}
