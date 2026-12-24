/// QGUI-P0-034/P0-030: failure-origin taxonomy over the stable machine
/// codes the system actually emits — activity entries carry
/// `failureCode` strings from three sources with different shapes:
///
///  - download classifications (`DOWNLOAD_*` — download_failure.dart)
///  - backend envelope codes (`vm.start_blocked`, `no_qmp`, ...)
///  - GUI-side codes (`download.exit_N` fallbacks, gate blocks)
///
/// The classifier is deliberately conservative: a code it cannot place
/// lands in [FailureOrigin.unknown] rather than being guessed into a
/// wrong bucket — a wrong filter result is worse than an honest one.
library;

enum FailureOrigin {
  validation,
  configuration,
  filesystem,
  permission,
  network,
  upstream,
  download,
  checksum,
  extraction,
  conversion,
  unsupportedFormat,
  resourceExhaustion,
  portConflict,
  backend,
  qemu,
  firmware,
  guest,
  timeout,
  cancelled,
  unknown,
}

/// Maps a failure code to its origin. Pure — unit-tested without a
/// widget tree.
FailureOrigin classifyFailureOrigin(String? code) {
  if (code == null || code.isEmpty) return FailureOrigin.unknown;
  final c = code.toLowerCase();

  // Cancelled is a cause, not a fault — but the taxonomy gives it its
  // own bucket so the filter can exclude user-aborted operations from
  // genuine-failure triage.
  if (c.contains('cancel')) return FailureOrigin.cancelled;
  if (c.contains('timeout') || c.contains('timed_out')) {
    return FailureOrigin.timeout;
  }

  // Download classifications — the most structured family.
  if (c.startsWith('download_http_')) {
    // Gone artifacts and catalog-side faults are upstream; throttling
    // and server errors are transient network conditions in practice,
    // but their origin is still the server — upstream either way.
    return FailureOrigin.upstream;
  }
  if (c.startsWith('download_checksum')) return FailureOrigin.checksum;
  if (c.startsWith('download_bad_payload') ||
      c.startsWith('download_url') ||
      c.startsWith('download_unsupported_url')) {
    return FailureOrigin.upstream;
  }
  if (c.startsWith('download_no_space')) {
    return FailureOrigin.resourceExhaustion;
  }
  if (c.startsWith('download_permission')) return FailureOrigin.permission;
  if (c.startsWith('download_network')) return FailureOrigin.network;
  if (c.startsWith('download_usage')) return FailureOrigin.validation;
  if (c.startsWith('download_extract')) return FailureOrigin.extraction;
  if (c.startsWith('download_convert')) return FailureOrigin.conversion;
  if (c.startsWith('download')) return FailureOrigin.download;

  // Backend envelope codes — machine-scoped snake/dotted codes.
  if (c.contains('start_blocked') || c.contains('usage')) {
    return FailureOrigin.validation;
  }
  if (c.contains('port') &&
      (c.contains('conflict') || c.contains('in_use') || c.contains('busy'))) {
    return FailureOrigin.portConflict;
  }
  if (c.contains('permission') || c.contains('denied')) {
    return FailureOrigin.permission;
  }
  if (c.contains('no_space') || c.contains('enospc')) {
    return FailureOrigin.resourceExhaustion;
  }
  if (c.contains('firmware') || c.contains('ovmf') || c.contains('efi')) {
    return FailureOrigin.firmware;
  }
  if (c.contains('guest')) return FailureOrigin.guest;
  if (c.contains('network') ||
      c.contains('dial tcp') ||
      c.contains('connection')) {
    return FailureOrigin.network;
  }
  if (c.contains('not_found') ||
      c.contains('missing') ||
      c.contains('filesystem') ||
      c.contains('read_only')) {
    return FailureOrigin.filesystem;
  }
  if (c.contains('config') || c.contains('conf')) {
    return FailureOrigin.configuration;
  }
  if (c.contains('qemu')) return FailureOrigin.qemu;

  // Backend catch-all: machine-prefixed envelope codes that matched
  // nothing above are still backend-reported failures.
  if (c.startsWith('vm.') || c.startsWith('quickemu')) {
    return FailureOrigin.backend;
  }
  return FailureOrigin.unknown;
}
