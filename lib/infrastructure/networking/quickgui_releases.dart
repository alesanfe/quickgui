import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Classified update-check outcome (QGUI-UPD-101): the dialog tells
/// apart "no connection" from "service returned something unusable"
/// instead of one generic network blame.
typedef ReleaseCheck = ({
  String version,
  String? errorKind,
  // Machine-readable context for the failure — e.g. 'HTTP 503' — shown
  // under the friendly error text in the updates dialog.
  String? errorDetail,
  // Markdown release notes shown in the dialog when a newer version
  // exists (PLAT-04).
  String notes,
  // Downloadable artifacts published with the release.
  List<ReleaseAsset> assets,
  // GitHub prerelease flag — beta-channel results are labelled in
  // the dialog so nobody mistakes a testing build for stable.
  bool prerelease,
});

/// One downloadable artifact attached to a GitHub release.
typedef ReleaseAsset = ({String name, String url, int size});

ReleaseCheck _error(String kind, [String? detail]) => (
  version: '',
  errorKind: kind,
  errorDetail: detail,
  notes: '',
  assets: const <ReleaseAsset>[],
  prerelease: false,
);

/// Returns the latest released quickgui version tag from the upstream
/// GitHub repository; on failure `errorKind` names the
/// category ('connection' | 'timeout' | 'tls' | 'service' | 'response'
/// | 'unknown').
///
/// [includePrerelease] selects the beta channel: the `/releases`
/// listing (which `/latest` skips) is scanned for the newest
/// non-draft release — that may itself be stable when nothing newer
/// is in flight.
Future<ReleaseCheck> fetchLatestQuickguiRelease({
  bool includePrerelease = false,
  Duration bodyTimeout = const Duration(seconds: 15),
}) async {
  final client = HttpClient();
  try {
    final req = await client
        .getUrl(
          Uri.parse(
            includePrerelease
                ? 'https://api.github.com/repos/quickemu-project/quickgui/releases?per_page=10'
                : 'https://api.github.com/repos/quickemu-project/quickgui/releases/latest',
          ),
        )
        .timeout(const Duration(seconds: 10));
    req.headers.add('User-Agent', 'quickgui');
    final res = await req.close().timeout(const Duration(seconds: 10));
    if (res.statusCode != 200) {
      // 4xx is a rejected request (API change, rate limit, bad client
      // state) — not a temporary outage like a 5xx or a socket error.
      return _error(
        res.statusCode >= 400 && res.statusCode < 500 ? 'rejected' : 'service',
        'HTTP ${res.statusCode} — api.github.com',
      );
    }
    // The header timeouts above do not cover the body — a peer that
    // sends headers then stalls must not pend the update check
    // forever (same contract as the API client and update downloads).
    final body = await res.transform(utf8.decoder).join().timeout(bodyTimeout);
    return includePrerelease
        ? parseReleaseListJson(body)
        : parseReleaseJson(body);
  } on TimeoutException {
    return _error('timeout');
  } on HandshakeException {
    return _error('tls');
  } on SocketException catch (e) {
    return _error('connection', e.message);
  } catch (_) {
    return _error('unknown');
  } finally {
    // Every return above (success, non-200, error kind) must release
    // the client — it owns keep-alive sockets.
    client.close();
  }
}

/// Decodes the GitHub releases/latest payload — separated from the
/// HTTP fetch so the parser is unit-testable.
ReleaseCheck parseReleaseJson(String body) {
  final decoded = _decode(body);
  if (decoded is! Map) return _error('response');
  return _parseReleaseMap(decoded);
}

/// Decodes the `/releases` listing used by the beta channel —
/// returns the newest non-draft entry (the API lists newest first).
ReleaseCheck parseReleaseListJson(String body) {
  final decoded = _decode(body);
  if (decoded is! List) return _error('response');
  for (final entry in decoded) {
    if (entry is Map && entry['draft'] != true) {
      return _parseReleaseMap(entry);
    }
  }
  return _error('response');
}

Object? _decode(String body) {
  try {
    return json.decode(body);
  } on FormatException {
    return null;
  }
}

ReleaseCheck _parseReleaseMap(Map<dynamic, dynamic> decoded) {
  final tag = decoded['tag_name'];
  final notes = decoded['body'];
  final rawAssets = decoded['assets'];
  final assets = <ReleaseAsset>[
    if (rawAssets is List)
      for (final a in rawAssets)
        if (a is Map &&
            a['name'] is String &&
            a['browser_download_url'] is String)
          (
            name: a['name'] as String,
            url: a['browser_download_url'] as String,
            size: a['size'] is int ? a['size'] as int : 0,
          ),
  ];
  final version = tag is String ? tag : '';
  return (
    version: version,
    errorKind: version.isEmpty ? 'response' : null,
    errorDetail: null,
    notes: notes is String ? notes : '',
    assets: assets,
    prerelease: decoded['prerelease'] == true,
  );
}
