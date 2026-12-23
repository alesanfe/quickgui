/// QGUI-P0-011/P0-012 — unified boot evidence for filtering and
/// sorting. Two producers write verdict files next to the VM payload:
///
/// - `.vom-probe.json` — the catalog-side probe (`quickget-vm
///     vom-probe`), parsed by `vom_probe.dart`.
/// - `verification/verdict.json` — the user-initiated verification
///   boot (QGUI-P0-020), written by the runner only once the
///   observation completes.
///
/// The library should not care which producer measured the machine:
/// this module folds both into one coarse summary with honest
/// semantics — the newest evidence wins, unknown wire values degrade
/// instead of throwing, and "no evidence" is a first-class answer
/// rather than an error. Pure domain: no flutter, no dart:io — the
/// scan supplies file contents and timestamps.
library;

import 'package:quickgui/features/machines/domain/boot_verification.dart';
import 'package:quickgui/features/machines/domain/vom_probe.dart';

/// Coarse boot outcome a filter can reason about without knowing
/// which producer ran the test.
enum BootEvidenceVerdict {
  /// Demonstrably boots to userspace: catalog `os-booted`/
  /// `guest-active`, or a verification boot that reached the
  /// installer, a login prompt or the desktop.
  verified,

  /// Evidence exists but the boot never passed the firmware/
  /// bootloader stage — catalog `bios-only`, or a verification boot
  /// whose furthest milestone is firmware or bootloader.
  firmwareOnly,

  /// Evidence exists and the outcome was negative or inconclusive
  /// without being firmware-specific (guest error, host failure,
  /// kernel-only, timeout with nothing detected...).
  otherOutcome,
}

/// Which producer the winning evidence came from — surfaced in
/// tooltips so a catalog probe is never mistaken for a user-run
/// verification of this exact machine copy.
enum BootEvidenceSource { catalogProbe, verificationBoot }

/// The newest boot evidence for one machine, or null when neither
/// producer ever measured it ("no boot test on record").
class BootEvidenceSummary {
  const BootEvidenceSummary({
    required this.verdict,
    required this.testedAt,
    required this.source,
  });

  final BootEvidenceVerdict verdict;

  /// When the evidence was produced — the probe's own timestamp when
  /// it carries one, the file mtime otherwise (supplied by the
  /// caller). Null only when neither is knowable.
  final DateTime? testedAt;

  final BootEvidenceSource source;

  /// A verdict is stale when the machine configuration changed after
  /// the test: the evidence describes a machine that no longer
  /// exists exactly as measured. [confModified] is the conf/toml
  /// mtime the scan already captures.
  bool isStale(DateTime? confModified) {
    final tested = testedAt;
    if (tested == null || confModified == null) return false;
    return tested.isBefore(confModified);
  }
}

/// Maps a catalog probe verdict to the coarse enum. Unknown wire
/// values — including ones a newer quickget-vm invents — land on
/// [BootEvidenceVerdict.otherOutcome]: forward compatibility means
/// degrading precision, never throwing (QGUI-P0-004).
BootEvidenceVerdict verdictFromProbe(String probeVerdict) =>
    switch (probeVerdict) {
      'os-booted' || 'guest-active' => BootEvidenceVerdict.verified,
      'bios-only' => BootEvidenceVerdict.firmwareOnly,
      _ => BootEvidenceVerdict.otherOutcome,
    };

/// Maps a verification-boot verdict to the coarse enum. Only a
/// *completed* observation counts as verified — a cancelled or
/// timed-out boot that happened to reach userspace still proves the
/// machine boots, but a boot cut short before any userspace milestone
/// proves nothing beyond what it saw.
BootEvidenceVerdict verdictFromVerification(BootVerdict v) {
  final furthest = v.furthest;
  if (furthest == null) return BootEvidenceVerdict.otherOutcome;
  if (furthest.index >= BootMilestone.installer.index) {
    return BootEvidenceVerdict.verified;
  }
  if (furthest.index <= BootMilestone.bootloader.index) {
    return BootEvidenceVerdict.firmwareOnly;
  }
  // kernel reached but no userspace milestone.
  return BootEvidenceVerdict.otherOutcome;
}

/// Folds the two evidence sources into one summary — newest wins.
/// Either input may be null (file absent/corrupt); both null means
/// no evidence, which the caller represents as "never tested".
///
/// [probeTestedAt] / [verificationTestedAt] are the caller-resolved
/// timestamps (report field or file mtime). When only one source is
/// present it wins regardless of timestamps; when both are present
/// but neither timestamp is knowable, the verification boot wins —
/// it measured *this* machine copy rather than the catalog payload.
BootEvidenceSummary? mergeBootEvidence({
  VomProbeReport? probe,
  DateTime? probeTestedAt,
  BootVerdict? verification,
  DateTime? verificationTestedAt,
}) {
  if (probe == null && verification == null) return null;
  if (probe == null) {
    return BootEvidenceSummary(
      verdict: verdictFromVerification(verification!),
      testedAt: verificationTestedAt,
      source: BootEvidenceSource.verificationBoot,
    );
  }
  if (verification == null) {
    return BootEvidenceSummary(
      verdict: verdictFromProbe(probe.verdict),
      testedAt: probeTestedAt ?? probe.testedAt,
      source: BootEvidenceSource.catalogProbe,
    );
  }
  final probeAt = probeTestedAt ?? probe.testedAt;
  final verAt = verificationTestedAt;
  final probeWins = probeAt != null && verAt != null && probeAt.isAfter(verAt);
  return probeWins
      ? BootEvidenceSummary(
          verdict: verdictFromProbe(probe.verdict),
          testedAt: probeAt,
          source: BootEvidenceSource.catalogProbe,
        )
      : BootEvidenceSummary(
          verdict: verdictFromVerification(verification),
          testedAt: verAt,
          source: BootEvidenceSource.verificationBoot,
        );
}
