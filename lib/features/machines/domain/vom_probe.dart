/// Boot-probe verdict written by `quickget-vm vom-probe` next to the
/// VM payload: `<vmDir>/.vom-probe.json`. The file is evidence, not
/// configuration — a missing or corrupt report simply means "no boot
/// test on record" and must never break the library.
library;

/// Coarse severity for icon/colour decisions. The presentation layer
/// owns visuals; the domain only ranks how noteworthy a verdict is.
enum VomProbeLevel { ok, info, warn, bad }

/// Parsed `.vom-probe.json`. [verdict] stays the raw wire string —
/// a verdict added by a newer quickget-vm must parse cleanly instead
/// of failing deserialization (QGUI-P0-004).
class VomProbeReport {
  const VomProbeReport({
    required this.slug,
    required this.verdict,
    this.detail = '',
    this.bootScript,
    this.testedAt,
    this.qemuVersion,
  });

  /// Catalog slug the probe ran against (e.g. `ms-dos-8-fd`).
  final String slug;

  /// Raw verdict: `os-booted`, `guest-active`, `guest-error`,
  /// `bios-only`, `inconclusive`, `qemu-error`, `shutdown`,
  /// `no-media`, `not-downloaded` — or anything a newer producer
  /// invents.
  final String verdict;

  /// Producer-supplied explanation (English prose, may be empty).
  final String detail;

  /// quickemu launch profile used for the probe (`qemu_fd`, …).
  final String? bootScript;

  /// When the probe ran, when the producer recorded it.
  final DateTime? testedAt;

  /// QEMU version that produced the verdict, for provenance.
  final String? qemuVersion;

  /// Severity ranking: confirmed boots are good news, firmware-only
  /// screens warn, guest/host fatal outcomes are bad. Unknown verdicts
  /// land on [VomProbeLevel.info] — never an exception.
  VomProbeLevel get level => switch (verdict) {
    'os-booted' => VomProbeLevel.ok,
    'guest-active' || 'inconclusive' => VomProbeLevel.info,
    'bios-only' || 'no-media' || 'not-downloaded' => VomProbeLevel.warn,
    'guest-error' || 'qemu-error' || 'shutdown' => VomProbeLevel.bad,
    _ => VomProbeLevel.info,
  };
}

/// Tolerant parser: returns null on anything that is not a JSON
/// object carrying at least a string `verdict`. Unknown fields are
/// ignored so producer additions don't break older QuickGUI builds.
VomProbeReport? vomProbeReportFromMap(Map<String, dynamic> json) {
  final verdict = json['verdict'];
  if (verdict is! String || verdict.isEmpty) return null;
  final slug = json['slug'];
  final detail = json['detail'];
  final bootScript = json['boot_script'];
  final qemuVersion = json['qemu_version'];
  return VomProbeReport(
    slug: slug is String ? slug : '',
    verdict: verdict,
    detail: detail is String ? detail : '',
    bootScript: bootScript is String && bootScript.isNotEmpty
        ? bootScript
        : null,
    testedAt: DateTime.tryParse('${json['tested_at']}'),
    qemuVersion: qemuVersion is String && qemuVersion.isNotEmpty
        ? qemuVersion
        : null,
  );
}
