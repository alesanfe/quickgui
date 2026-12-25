/// Typed classification of quickget download failures (E10).
///
/// quickget prints human-readable diagnostics and exits non-zero; the
/// activity centre needs a stable machine code plus a retry policy
/// instead of the raw exit code (`download.exit_22`) and a 64 KB blob
/// of output. Patterns mirror what `tools/quickget-vm` actually emits
/// (`fetch.go`, `main.go`) — keep them in sync when backend messages
/// change.
library;

/// A classified download failure: stable code, retry policy and a
/// short human summary for the activity history.
class DownloadFailure {
  const DownloadFailure({
    required this.code,
    required this.retryable,
    required this.summary,
  });

  /// Stable machine code, e.g. `DOWNLOAD_HTTP_404`.
  final String code;

  /// Whether re-running the same quickget command is likely to
  /// succeed. quickget resumes the `.part` staging file on re-run,
  /// so transient failures are cheap to retry; permanent ones
  /// (gone artifact, no space, bad arguments) are not.
  final bool retryable;

  /// One-line summary stored as the history entry message — English
  /// like the backend output it replaces, never the raw blob.
  final String summary;
}

final _httpRe = RegExp(r'download failed: HTTP (\d{3})');
final _checksumRe = RegExp("doesn't match");
final _badPayloadRe = RegExp(
  'is not an ISO 9660 image|too small to be an ISO image',
  caseSensitive: false,
);
final _urlRe = RegExp('url resolution failed');
final _spaceRe = RegExp('no space left on device|ENOSPC', caseSensitive: false);
final _permRe = RegExp('permission denied', caseSensitive: false);
final _schemeRe = RegExp('unsupported URL scheme', caseSensitive: false);
final _unsupportedOsRe = RegExp('is not a supported os', caseSensitive: false);
final _usageRe = RegExp('get: <os>|unsupported argument|required');
final _networkRe = RegExp(
  'dial tcp|connection refused|connection reset|TLS handshake|'
  'no such host|i/o timeout|EOF|temporary failure|network is unreachable|'
  'certificate|x509',
  caseSensitive: false,
);

/// Classify a failed download from its exit code and captured output
/// (stdout+stderr tail, same buffer the activity tile shows).
DownloadFailure classifyDownloadFailure({
  required int exitCode,
  required String output,
}) {
  final out = output.toLowerCase();

  final http = _httpRe.firstMatch(output);
  if (http != null) {
    final status = int.parse(http.group(1)!);
    // Gone/forbidden artifacts stay gone; throttling and server-side
    // faults are worth another attempt.
    final retryable = status == 408 || status == 429 || status >= 500;
    return DownloadFailure(
      code: 'DOWNLOAD_HTTP_$status',
      retryable: retryable,
      summary: 'The download server returned HTTP $status.',
    );
  }
  if (_checksumRe.hasMatch(out)) {
    return const DownloadFailure(
      code: 'DOWNLOAD_CHECKSUM_MISMATCH',
      retryable: true,
      summary:
          'The downloaded file failed its checksum — the mirror may '
          'have served corrupt data.',
    );
  }
  if (_badPayloadRe.hasMatch(out)) {
    return const DownloadFailure(
      code: 'DOWNLOAD_BAD_PAYLOAD',
      retryable: true,
      summary: 'The server returned an invalid image file.',
    );
  }
  if (_urlRe.hasMatch(out)) {
    return const DownloadFailure(
      code: 'DOWNLOAD_URL_UNRESOLVED',
      retryable: false,
      summary:
          'The catalogue could not resolve a download URL for this '
          'image.',
    );
  }
  if (_spaceRe.hasMatch(out)) {
    return const DownloadFailure(
      code: 'DOWNLOAD_NO_SPACE',
      retryable: false,
      summary: 'Not enough disk space for the download.',
    );
  }
  if (_permRe.hasMatch(out)) {
    return const DownloadFailure(
      code: 'DOWNLOAD_PERMISSION',
      retryable: false,
      summary: 'Permission denied while writing the download.',
    );
  }
  if (_unsupportedOsRe.hasMatch(out)) {
    // `quickget nonsense-os` — permanent by definition: the catalogue
    // entry (or its corruption) will not fix itself on a retry.
    return const DownloadFailure(
      code: 'DOWNLOAD_UNSUPPORTED_OS',
      retryable: false,
      summary: 'quickget does not support this operating system.',
    );
  }
  if (_schemeRe.hasMatch(out)) {
    return const DownloadFailure(
      code: 'DOWNLOAD_UNSUPPORTED_URL',
      retryable: false,
      summary: 'The image URL uses an unsupported scheme.',
    );
  }
  if (_usageRe.hasMatch(out) || exitCode == 2) {
    return const DownloadFailure(
      code: 'DOWNLOAD_USAGE',
      retryable: false,
      summary: 'quickget rejected the download arguments.',
    );
  }
  if (_networkRe.hasMatch(out)) {
    return const DownloadFailure(
      code: 'DOWNLOAD_NETWORK',
      retryable: true,
      summary: 'A network error interrupted the download.',
    );
  }
  // quickget already retries transient faults internally (3 attempts
  // + Range resume); an unclassified exit 1 is still cheap to retry
  // because the .part staging file is reused. Other exits are not.
  return DownloadFailure(
    code: exitCode == 1 ? 'DOWNLOAD_FAILED' : 'DOWNLOAD_EXIT_$exitCode',
    retryable: exitCode == 1,
    summary: 'The download failed.',
  );
}

/// Builds the history message for a failed download: the classified
/// summary plus the last meaningful output line (bounded) so the
/// diagnostic tail survives without storing the whole 64 KB buffer.
String downloadFailureMessage(DownloadFailure failure, String output) {
  String? tail;
  for (final line in output.split('\n').reversed) {
    final trimmed = line.trim();
    if (trimmed.isNotEmpty) {
      tail = trimmed.length > 200 ? '${trimmed.substring(0, 200)}…' : trimmed;
      break;
    }
  }
  if (tail == null || tail == failure.summary) return failure.summary;
  return '${failure.summary}\n$tail';
}
