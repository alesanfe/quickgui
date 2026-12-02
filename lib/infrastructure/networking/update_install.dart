import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:quickgui/infrastructure/networking/minisign_verify.dart';
import 'package:quickgui/infrastructure/networking/quickgui_releases.dart';
import 'package:quickgui/infrastructure/process/host_platform.dart';

/// How the running build was installed — decides which release asset
/// fits and how the update is delegated (PLAT-04).
enum InstallChannel {
  /// Sandboxed Flatpak — `flatpak update` owns the lifecycle.
  flatpak,

  /// Self-contained AppImage — download the new image next to the old.
  appimage,

  /// System .deb package — download and hand to the OS installer.
  deb,

  /// System .rpm package — download and hand to the OS installer.
  rpm,

  /// Zip/dev-tree build — download the archive, install is manual.
  portable,
}

/// Detects the install channel from runtime facts. Parameters default
/// to the real platform values so the function is pure in tests.
InstallChannel detectInstallChannel({
  bool? flatpak,
  String? appImagePath,
  String? executablePath,
  bool Function(String path)? fileExists,
}) {
  final exists =
      fileExists ??
      (String path) =>
          FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound;
  if (flatpak ?? HostPlatform.isFlatpak) return InstallChannel.flatpak;
  final appImage = appImagePath ?? Platform.environment['APPIMAGE'] ?? '';
  if (appImage.isNotEmpty) return InstallChannel.appimage;
  final exe = executablePath ?? Platform.resolvedExecutable;
  if (exe.startsWith('/usr/') ||
      exe.startsWith('/opt/') ||
      exe.startsWith('/snap/')) {
    if (exists('/usr/bin/dpkg')) return InstallChannel.deb;
    if (exists('/usr/bin/rpm')) return InstallChannel.rpm;
  }
  return InstallChannel.portable;
}

/// Picks the release asset matching [channel]; flatpak has no
/// downloadable artifact (the store manages it).
ReleaseAsset? pickAssetForChannel(
  List<ReleaseAsset> assets,
  InstallChannel channel,
) {
  final suffix = switch (channel) {
    InstallChannel.flatpak => null,
    InstallChannel.appimage => '.appimage',
    InstallChannel.deb => '.deb',
    InstallChannel.rpm => '.rpm',
    InstallChannel.portable => '.zip',
  };
  if (suffix == null) return null;
  for (final a in assets) {
    if (a.name.toLowerCase().endsWith(suffix)) return a;
  }
  return null;
}

/// Magic-byte signatures for each published artifact type. Upstream
/// releases publish no checksums or signatures, so a download is
/// verified by byte count against the API size plus this signature —
/// honest verification the dialog states plainly.
List<int> _expectedMagic(InstallChannel channel, String name) {
  final lower = name.toLowerCase();
  if (lower.endsWith('.appimage')) return [0x7f, 0x45, 0x4c, 0x46]; // ELF
  if (lower.endsWith('.deb')) return [0x21, 0x3c, 0x61, 0x72]; // !<ar
  if (lower.endsWith('.rpm')) return [0xed, 0xab, 0xee, 0xdb]; // RPM lead
  if (lower.endsWith('.zip')) return [0x50, 0x4b, 0x03, 0x04]; // PK..
  return const [];
}

/// Checksums resolved from the release's manifests, plus whether the
/// manifest itself was signature-verified against the embedded release
/// key — `signed` distinguishes "hash-checked" from "authenticated".
typedef ReleaseChecksums = ({Map<String, String> sums, bool signed});

/// Fetches the release's `SHA256SUMS*` manifests and merges them into a
/// name→digest map. Upstream publishes one manifest per artifact group
/// (`SHA256SUMS`, `SHA256SUMS-linux-arm64`) — an unreachable or absent
/// manifest yields an empty map and the caller falls back to size+magic
/// verification (stated honestly, never silently "verified"). When a
/// `<manifest>.minisig` sibling asset exists the manifest bytes are
/// verified against the embedded release key first — a bad or
/// unverifiable signature discards that manifest's entries rather than
/// trusting tampered sums.
Future<ReleaseChecksums> fetchReleaseChecksums(
  List<ReleaseAsset> assets, {
  Duration idleTimeout = const Duration(seconds: 15),
}) async {
  final sums = <String, String>{};
  var anySigned = false;
  for (final asset in assets) {
    if (!asset.name.toUpperCase().startsWith('SHA256SUMS')) continue;
    final client = HttpClient();
    try {
      final req = await client
          .getUrl(Uri.parse(asset.url))
          .timeout(const Duration(seconds: 15));
      req.headers.add('User-Agent', 'quickgui');
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) {
        continue;
      }
      // Idle bound on the body too — headers arriving says nothing
      // about a peer that stalls mid-manifest; without it the update
      // check hangs forever.
      final bodyBytes = await res
          .timeout(idleTimeout)
          .fold<List<int>>(<int>[], (acc, chunk) => acc..addAll(chunk));
      // Signature sibling `<name>.minisig` — when present the manifest
      // must verify or its sums are discarded entirely.
      final sigAsset = assets
          .where((a) => a.name == '${asset.name}.minisig')
          .firstOrNull;
      if (sigAsset != null) {
        final sigText = await _fetchText(
          sigAsset.url,
          idleTimeout: idleTimeout,
        );
        final key = parseMinisignPubkey(
          'untrusted comment:\n$releaseSigningPubkey',
        );
        if (key == null ||
            sigText == null ||
            !await verifyMinisign(
              key: key,
              sigFileText: sigText,
              bytes: bodyBytes,
            )) {
          continue; // Untrusted manifest — discard its sums.
        }
        anySigned = true;
      }
      for (final line in utf8.decode(bodyBytes).split('\n')) {
        // `<64-hex> *<name>` or `<64-hex>  <name>` (coreutils format).
        final m = RegExp(r'^([0-9a-fA-F]{64}) [ *](.+)$')
            .firstMatch(line.trim());
        if (m != null) {
          sums[m.group(2)!.trim()] = m.group(1)!.toLowerCase();
        }
      }
    } catch (_) {
      // A failed manifest fetch degrades to size+magic, never blocks.
    } finally {
      // Every path above — early continue, throw into catch — must
      // still release the client for this manifest iteration.
      client.close();
    }
  }
  return (sums: sums, signed: anySigned);
}

/// Fetches a small text asset; null on any failure.
Future<String?> _fetchText(String url, {required Duration idleTimeout}) async {
  final client = HttpClient();
  try {
    final req = await client
        .getUrl(Uri.parse(url))
        .timeout(const Duration(seconds: 15));
    req.headers.add('User-Agent', 'quickgui');
    final res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      return null;
    }
    return await utf8.decodeStream(res.timeout(idleTimeout));
  } catch (_) {
    return null;
  } finally {
    client.close();
  }
}

/// Streams the asset URL into `$destPath.part`, verifies byte count,
/// file signature and — when [expectedSha256] is known — the digest,
/// then renames onto [destPath]. A failed download or a verification
/// mismatch leaves no half-installed artifact behind — the `.part`
/// file is deleted (PLAT-04 acceptance).
///
/// Returns `null` on success or an error kind: 'connection' |
/// 'http' | 'mismatch' | 'io'.
Future<String?> downloadReleaseAsset(
  ReleaseAsset asset,
  String destPath,
  InstallChannel channel, {
  String? expectedSha256,
  Duration idleTimeout = const Duration(seconds: 30),
  void Function(int received, int total)? onProgress,
}) async {
  final partial = File('$destPath.part');
  final client = HttpClient();
  try {
    final req = await client
        .getUrl(Uri.parse(asset.url))
        .timeout(const Duration(seconds: 15));
    req.headers.add('User-Agent', 'quickgui');
    final res = await req.close().timeout(const Duration(seconds: 15));
    if (res.statusCode != 200) {
      return 'http';
    }
    final sink = partial.openWrite();
    var received = 0;
    try {
      await for (final chunk in res.timeout(idleTimeout)) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, asset.size);
      }
    } finally {
      // A mid-stream error must not leave the sink (or its buffered
      // bytes) hanging on an unclosed file handle.
      await sink.close();
    }
    client.close();
    if (asset.size > 0 && received != asset.size) {
      return 'mismatch';
    }
    if (expectedSha256 != null &&
        (await sha256.bind(partial.openRead()).first).toString() !=
            expectedSha256.toLowerCase()) {
      return 'mismatch';
    }
    final magic = _expectedMagic(channel, asset.name);
    if (magic.isNotEmpty) {
      // A body shorter than the signature (0 bytes when the manifest
      // gave no size) is a content mismatch — reading an empty range
      // would otherwise emit nothing and .first would throw.
      if (await partial.length() < magic.length) return 'mismatch';
      final head = await partial.openRead(0, magic.length).first;
      if (head.length < magic.length) return 'mismatch';
      for (var i = 0; i < magic.length; i++) {
        if (head[i] != magic[i]) return 'mismatch';
      }
    }
    await partial.rename(destPath);
    return null;
  } on SocketException {
    return 'connection';
  } on TimeoutException {
    return 'connection';
  } on HandshakeException {
    return 'connection';
  } on FileSystemException {
    return 'io';
  } catch (_) {
    return 'io';
  } finally {
    // Every early return above (http/mismatch/io) must still release
    // the client — close() is idempotent so the happy path is covered
    // too.
    client.close();
    // Any early return above leaves the .part file — delete it so a
    // failed download never masquerades as a finished one.
    if (partial.existsSync()) {
      try {
        partial.deleteSync();
      } catch (_) {}
    }
  }
}
