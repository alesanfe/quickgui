import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/boot_evidence.dart';
import 'package:quickgui/features/machines/domain/boot_verification.dart';
import 'package:quickgui/features/machines/domain/vom_probe.dart';

BootVerdict verification({
  BootMilestone? furthest,
  bool completed = true,
  bool cancelled = false,
  bool timedOut = false,
}) {
  return BootVerdict(
    furthest: furthest,
    hits: const [],
    completed: completed,
    cancelled: cancelled,
    timedOut: timedOut,
    firmwareRequested: 'efi',
  );
}

VomProbeReport probe(String verdict, {DateTime? testedAt}) =>
    VomProbeReport(slug: 'x', verdict: verdict, testedAt: testedAt);

void main() {
  group('verdictFromProbe', () {
    test('positive catalog verdicts are verified', () {
      expect(verdictFromProbe('os-booted'), BootEvidenceVerdict.verified);
      expect(verdictFromProbe('guest-active'), BootEvidenceVerdict.verified);
    });

    test('bios-only is firmware-only', () {
      expect(verdictFromProbe('bios-only'), BootEvidenceVerdict.firmwareOnly);
    });

    test('unknown wire values degrade to otherOutcome, never throw', () {
      expect(
        verdictFromProbe('teleported-to-outer-space'),
        BootEvidenceVerdict.otherOutcome,
      );
      expect(verdictFromProbe('qemu-error'), BootEvidenceVerdict.otherOutcome);
    });
  });

  group('verdictFromVerification', () {
    test('installer or beyond is verified', () {
      for (final m in [
        BootMilestone.installer,
        BootMilestone.login,
        BootMilestone.desktop,
      ]) {
        expect(
          verdictFromVerification(verification(furthest: m)),
          BootEvidenceVerdict.verified,
          reason: '$m should verify',
        );
      }
    });

    test('firmware/bootloader-only is firmwareOnly', () {
      for (final m in [BootMilestone.firmware, BootMilestone.bootloader]) {
        expect(
          verdictFromVerification(verification(furthest: m)),
          BootEvidenceVerdict.firmwareOnly,
          reason: '$m should be firmware-only',
        );
      }
    });

    test('kernel without userspace is otherOutcome', () {
      expect(
        verdictFromVerification(verification(furthest: BootMilestone.kernel)),
        BootEvidenceVerdict.otherOutcome,
      );
    });

    test('nothing detected is otherOutcome', () {
      expect(
        verdictFromVerification(verification()),
        BootEvidenceVerdict.otherOutcome,
      );
    });
  });

  group('mergeBootEvidence', () {
    final t1 = DateTime.utc(2024, 1, 1);
    final t2 = DateTime.utc(2024, 6, 1);

    test('no evidence at all returns null', () {
      expect(mergeBootEvidence(), isNull);
    });

    test('probe alone wins with probe source', () {
      final s = mergeBootEvidence(probe: probe('os-booted', testedAt: t1));
      expect(s, isNotNull);
      expect(s!.verdict, BootEvidenceVerdict.verified);
      expect(s.source, BootEvidenceSource.catalogProbe);
      expect(s.testedAt, t1);
    });

    test('verification alone wins with verification source', () {
      final s = mergeBootEvidence(
        verification: verification(furthest: BootMilestone.login),
        verificationTestedAt: t1,
      );
      expect(s!.verdict, BootEvidenceVerdict.verified);
      expect(s.source, BootEvidenceSource.verificationBoot);
    });

    test('newest evidence wins when both exist', () {
      final s = mergeBootEvidence(
        probe: probe('bios-only', testedAt: t1),
        probeTestedAt: t1,
        verification: verification(furthest: BootMilestone.login),
        verificationTestedAt: t2,
      );
      expect(s!.verdict, BootEvidenceVerdict.verified);
      expect(s.source, BootEvidenceSource.verificationBoot);

      final flipped = mergeBootEvidence(
        probe: probe('os-booted', testedAt: t2),
        probeTestedAt: t2,
        verification: verification(furthest: BootMilestone.firmware),
        verificationTestedAt: t1,
      );
      expect(flipped!.verdict, BootEvidenceVerdict.verified);
      expect(flipped.source, BootEvidenceSource.catalogProbe);
    });

    test('verification wins when timestamps are unknowable', () {
      final s = mergeBootEvidence(
        probe: probe('os-booted'),
        verification: verification(furthest: BootMilestone.login),
      );
      expect(s!.source, BootEvidenceSource.verificationBoot);
    });

    test('probe falls back to its own testedAt', () {
      final s = mergeBootEvidence(probe: probe('os-booted', testedAt: t1));
      expect(s!.testedAt, t1);
    });
  });

  group('isStale', () {
    test('evidence older than the conf mtime is stale', () {
      final s = BootEvidenceSummary(
        verdict: BootEvidenceVerdict.verified,
        testedAt: DateTime.utc(2024, 1, 1),
        source: BootEvidenceSource.verificationBoot,
      );
      expect(s.isStale(DateTime.utc(2024, 2, 1)), isTrue);
      expect(s.isStale(DateTime.utc(2023, 12, 1)), isFalse);
    });

    test('unknown timestamps are never stale', () {
      const s = BootEvidenceSummary(
        verdict: BootEvidenceVerdict.verified,
        testedAt: null,
        source: BootEvidenceSource.verificationBoot,
      );
      expect(s.isStale(DateTime.utc(2024, 2, 1)), isFalse);
      final s2 = BootEvidenceSummary(
        verdict: BootEvidenceVerdict.verified,
        testedAt: DateTime.utc(2024, 1, 1),
        source: BootEvidenceSource.verificationBoot,
      );
      expect(s2.isStale(null), isFalse);
    });
  });
}
