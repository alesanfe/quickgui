/// QGUI-P1-023: classification of a VM's suspend-to-disk image.
///
/// The backend (quickemu-cli suspend.go) streams vmstate to
/// `<vm>.state.gz` and writes the compatibility sidecar
/// `<vm>.state.gz.meta` only as the very last step of a completed
/// suspend. That ordering makes the sidecar the completion marker:
/// an image without a parseable sidecar is the remnant of an
/// interrupted migrate — partial gzip streams QEMU cannot resume
/// from — and a zero-length image is the same story before the first
/// write flush.
library;

enum SuspendImageState {
  /// No state image exists — nothing to resume or discard.
  absent,

  /// Image and sidecar both present — resume is plausible (the
  /// backend still re-validates guest/arch at resume time).
  valid,

  /// The image exists but the completion marker does not — an
  /// interrupted suspend. Unrecoverable: the only honest action is
  /// to discard it so the VM stops advertising a resume that will
  /// never boot.
  corrupt,
}

/// Pure classification over probed facts — the caller does the file
/// IO so this stays testable without a filesystem.
SuspendImageState classifySuspendImage({
  required bool imageExists,
  required int? imageBytes,
  required bool metaParseable,
}) {
  if (!imageExists) return SuspendImageState.absent;
  // Zero bytes is the truncate-then-die remnant — corrupt even with a
  // sidecar. A null size means the probe itself failed (race or
  // permissions), which says nothing about the content: the sidecar
  // decides alone in that case.
  if (imageBytes == 0) return SuspendImageState.corrupt;
  return metaParseable ? SuspendImageState.valid : SuspendImageState.corrupt;
}

/// The meta record is only inspected for parseability here — the
/// compatibility check itself (guest/arch) is the backend's job at
/// resume time.
bool suspendMetaParseable(String raw) {
  if (!raw.trim().startsWith('{')) return false;
  // The backend writes a single flat JSON object; a truncated write
  // either fails to parse or loses the closing brace — both surface
  // here without pulling a JSON decoder into the probe path.
  return raw.trim().endsWith('}');
}
