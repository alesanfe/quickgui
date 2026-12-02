import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/networking/quickgui_releases.dart';
import 'package:crypto/crypto.dart';
import 'package:quickgui/infrastructure/networking/update_install.dart';

void main() {
  group('detectInstallChannel', () {
    bool noFile(String _) => false;

    test('flatpak wins over every other marker', () {
      expect(
        detectInstallChannel(
          flatpak: true,
          appImagePath: '/home/u/Quickgui.AppImage',
          executablePath: '/usr/bin/quickgui',
          fileExists: noFile,
        ),
        InstallChannel.flatpak,
      );
    });

    test('APPIMAGE env marks the appimage channel', () {
      expect(
        detectInstallChannel(
          flatpak: false,
          appImagePath: '/home/u/Quickgui.AppImage',
          executablePath: '/tmp/.mount_x',
          fileExists: noFile,
        ),
        InstallChannel.appimage,
      );
    });

    test('system path + dpkg resolves to deb', () {
      expect(
        detectInstallChannel(
          flatpak: false,
          appImagePath: '',
          executablePath: '/usr/bin/quickgui',
          fileExists: (p) => p == '/usr/bin/dpkg',
        ),
        InstallChannel.deb,
      );
    });

    test('system path + rpm (no dpkg) resolves to rpm', () {
      expect(
        detectInstallChannel(
          flatpak: false,
          appImagePath: '',
          executablePath: '/usr/bin/quickgui',
          fileExists: (p) => p == '/usr/bin/rpm',
        ),
        InstallChannel.rpm,
      );
    });

    test('home-dir executable with no packager marks portable', () {
      expect(
        detectInstallChannel(
          flatpak: false,
          appImagePath: '',
          executablePath:
              '/home/u/quickgui/build/linux/x64/release/bundle/quickgui',
          fileExists: noFile,
        ),
        InstallChannel.portable,
      );
    });

    test('system path with no known packager falls back to portable', () {
      expect(
        detectInstallChannel(
          flatpak: false,
          appImagePath: '',
          executablePath: '/opt/quickgui/quickgui',
          fileExists: noFile,
        ),
        InstallChannel.portable,
      );
    });
  });

  group('pickAssetForChannel', () {
    const assets = <ReleaseAsset>[
      (name: 'quickgui-1.2.10+1-linux.AppImage', url: 'u/a', size: 10),
      (name: 'quickgui-1.2.10+1-linux.deb', url: 'u/d', size: 20),
      (name: 'quickgui-1.2.10+1-linux.rpm', url: 'u/r', size: 30),
      (name: 'quickgui-1.2.10+1-linux.zip', url: 'u/z', size: 40),
    ];

    test('flatpak has no downloadable artifact', () {
      expect(pickAssetForChannel(assets, InstallChannel.flatpak), isNull);
    });

    test('each channel picks its own extension', () {
      expect(pickAssetForChannel(assets, InstallChannel.appimage)?.url, 'u/a');
      expect(pickAssetForChannel(assets, InstallChannel.deb)?.url, 'u/d');
      expect(pickAssetForChannel(assets, InstallChannel.rpm)?.url, 'u/r');
      expect(pickAssetForChannel(assets, InstallChannel.portable)?.url, 'u/z');
    });

    test('missing extension returns null instead of guessing', () {
      const only = <ReleaseAsset>[(name: 'q.zip', url: 'u/z', size: 1)];
      expect(pickAssetForChannel(only, InstallChannel.deb), isNull);
    });
  });

  group('parseReleaseJson', () {
    test('decodes tag, notes and assets', () {
      final r = parseReleaseJson(
        json.encode({
          'tag_name': '9.9.9',
          'body': '## Fixes\n- one\n- two',
          'assets': [
            {
              'name': 'a.deb',
              'browser_download_url': 'https://x/a.deb',
              'size': 123,
            },
            // Entries without a URL are skipped, not fatal.
            {'name': 'broken'},
          ],
        }),
      );
      expect(r.version, '9.9.9');
      expect(r.errorKind, isNull);
      expect(r.notes, contains('Fixes'));
      expect(r.assets, hasLength(1));
      expect(r.assets.single.size, 123);
    });

    test('malformed JSON reports a response error', () {
      final r = parseReleaseJson('not json{{{');
      expect(r.version, isEmpty);
      expect(r.errorKind, 'response');
    });
  });

  group('parseReleaseListJson (beta channel)', () {
    test('skips drafts and reports the prerelease flag', () {
      final r = parseReleaseListJson(
        json.encode([
          {'tag_name': '2.1.0-rc1', 'draft': true},
          {
            'tag_name': '2.1.0-beta2',
            'prerelease': true,
            'assets': const <Object>[],
          },
          {'tag_name': '2.0.0'},
        ]),
      );
      expect(r.version, '2.1.0-beta2');
      expect(r.prerelease, isTrue);
      expect(r.errorKind, isNull);
    });

    test('stable-only listing still resolves the newest entry', () {
      final r = parseReleaseListJson(
        json.encode([
          {'tag_name': '2.0.0'},
          {'tag_name': '1.9.0'},
        ]),
      );
      expect(r.version, '2.0.0');
      expect(r.prerelease, isFalse);
    });

    test('all drafts or malformed lists report a response error', () {
      expect(parseReleaseListJson('[{"draft":true}]').errorKind, 'response');
      expect(parseReleaseListJson('{}').errorKind, 'response');
      expect(parseReleaseListJson('nope').errorKind, 'response');
    });
  });

  group('downloadReleaseAsset', () {
    late Directory tmp;
    const asset = (name: 'q-1.0-linux.deb', url: 'https://x/q.deb', size: 12);
    // '!<arch>\n' (8) + 4 filler bytes == 12 bytes, deb signature.
    final goodBytes = utf8.encode('!<arch>\ndeb!');

    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('qg-dl-test');
    });
    tearDown(() async {
      if (tmp.existsSync()) tmp.deleteSync(recursive: true);
    });

    Future<String?> run(List<int> bytes, {int status = 200, String? sha}) {
      return HttpOverrides.runZoned(
        () => downloadReleaseAsset(
          asset,
          '${tmp.path}/q.deb',
          InstallChannel.deb,
          expectedSha256: sha,
        ),
        createHttpClient: (_) => _FakeDlClient(bytes, status),
      );
    }

    test('writes the file on size+signature match', () async {
      expect(await run(goodBytes), isNull);
      expect(File('${tmp.path}/q.deb').readAsBytesSync(), goodBytes);
      expect(File('${tmp.path}/q.deb.part').existsSync(), isFalse);
    });

    test('rejects a truncated body and deletes the partial', () async {
      expect(await run(goodBytes.sublist(0, 5)), 'mismatch');
      expect(File('${tmp.path}/q.deb').existsSync(), isFalse);
      expect(File('${tmp.path}/q.deb.part').existsSync(), isFalse);
    });

    test('rejects a wrong signature even at the right size', () async {
      expect(await run(utf8.encode('not-a-deb!!!')), 'mismatch');
      expect(File('${tmp.path}/q.deb').existsSync(), isFalse);
    });

    test('maps non-200 responses to http', () async {
      expect(await run(goodBytes, status: 503), 'http');
    });

    test('closes the http client on an early non-200 return', () async {
      // The 'http' early return must still release the client — an
      // unclosed HttpClient pins its idle keep-alive sockets.
      _FakeDlClient? made;
      final r = await HttpOverrides.runZoned(
        () => downloadReleaseAsset(
          asset,
          '${tmp.path}/q.deb',
          InstallChannel.deb,
        ),
        createHttpClient: (_) => made = _FakeDlClient(goodBytes, 503),
      );
      expect(r, 'http');
      expect(made!.closed, isTrue);
    });

    test('closes the http client when the body stream errors', () async {
      // A mid-stream reset previously left both the IOSink and the
      // client unclosed.
      _FakeDlClient? made;
      final r = await HttpOverrides.runZoned(
        () => downloadReleaseAsset(
          asset,
          '${tmp.path}/q.deb',
          InstallChannel.deb,
        ),
        createHttpClient: (_) => made = _FakeDlClient(
          goodBytes,
          200,
          stream: Stream<List<int>>.error(
            const SocketException('reset by peer'),
          ),
        ),
      );
      expect(r, 'connection');
      expect(made!.closed, isTrue);
      expect(File('${tmp.path}/q.deb.part').existsSync(), isFalse);
    });

    test('empty download with unknown size degrades to mismatch', () async {
      // asset.size == 0 (manifest without a size) skips the size check;
      // a 0-byte partial then reaches the magic read with an empty
      // stream — .first on it must not throw, the verdict is mismatch.
      const noSize = (name: 'q-1.0-linux.deb', url: 'https://x/q.deb', size: 0);
      expect(
        await HttpOverrides.runZoned(
          () => downloadReleaseAsset(
            noSize,
            '${tmp.path}/q.deb',
            InstallChannel.deb,
          ),
          createHttpClient: (_) => _FakeDlClient(const [], 200),
        ),
        'mismatch',
      );
      expect(File('${tmp.path}/q.deb.part').existsSync(), isFalse);
    });

    test('empty download with sha also degrades to mismatch', () async {
      // The sha check runs before the magic read — a 0-byte partial
      // emits no digest chunk and `.first` must not throw; the verdict
      // is mismatch, not io (a corrupt download is not a disk error).
      const noSize = (name: 'q-1.0-linux.deb', url: 'https://x/q.deb', size: 0);
      expect(
        await HttpOverrides.runZoned(
          () => downloadReleaseAsset(
            noSize,
            '${tmp.path}/q.deb',
            InstallChannel.deb,
            expectedSha256: '0' * 64,
          ),
          createHttpClient: (_) => _FakeDlClient(const [], 200),
        ),
        'mismatch',
      );
      expect(File('${tmp.path}/q.deb.part').existsSync(), isFalse);
    });

    test('a stalled body times out instead of hanging', () async {
      // Headers arrive, one chunk lands, then the peer goes silent —
      // the body read must be bounded or the update hangs forever.
      final pending = StreamController<List<int>>();
      addTearDown(pending.close);
      pending.add(utf8.encode('partial'));
      _FakeDlClient? made;
      final r = await HttpOverrides.runZoned(
        () => downloadReleaseAsset(
          asset,
          '${tmp.path}/q.deb',
          InstallChannel.deb,
          idleTimeout: const Duration(milliseconds: 200),
        ).timeout(const Duration(seconds: 10)),
        createHttpClient: (_) =>
            made = _FakeDlClient(const [], 200, stream: pending.stream),
      );
      expect(r, 'connection');
      expect(made!.closed, isTrue);
      expect(File('${tmp.path}/q.deb.part').existsSync(), isFalse);
    });

    test('sha256 match verifies; mismatch discards the partial', () async {
      final digest = sha256.convert(goodBytes).toString();
      expect(await run(goodBytes, sha: digest), isNull);
      expect(File('${tmp.path}/q.deb').existsSync(), isTrue);
      File('${tmp.path}/q.deb').deleteSync();
      final wrong = '0' * 64;
      expect(await run(goodBytes, sha: wrong), 'mismatch');
      expect(File('${tmp.path}/q.deb').existsSync(), isFalse);
      expect(File('${tmp.path}/q.deb.part').existsSync(), isFalse);
    });
  });

  group('fetchReleaseChecksums', () {
    test('merges SHA256SUMS manifests into a name map', () async {
      final manifest =
          '${'a' * 64} ${'*'}q-1.0-linux.deb\n'
          '${'b' * 64}  q-1.0-linux.zip\n';
      final assets = <ReleaseAsset>[
        (name: 'SHA256SUMS', url: 'https://x/SHA256SUMS', size: 0),
        (name: 'q-1.0-linux.deb', url: 'https://x/q.deb', size: 1),
      ];
      final sums = await HttpOverrides.runZoned(
        () => fetchReleaseChecksums(assets),
        createHttpClient: (_) => _FakeDlClient(utf8.encode(manifest), 200),
      );
      expect(sums.sums['q-1.0-linux.deb'], 'a' * 64);
      expect(sums.sums['q-1.0-linux.zip'], 'b' * 64);
    });

    test('a stalled manifest body degrades instead of hanging', () async {
      // Same stalled-peer shape as the asset download: the manifest
      // fetch must degrade to size+magic, not pend forever.
      final pending = StreamController<List<int>>();
      addTearDown(pending.close);
      pending.add(utf8.encode('partial'));
      final sums = await HttpOverrides.runZoned(
        () => fetchReleaseChecksums(
          const [(name: 'SHA256SUMS', url: 'https://x/S', size: 0)],
          idleTimeout: const Duration(milliseconds: 200),
        ).timeout(const Duration(seconds: 10)),
        createHttpClient: (_) =>
            _FakeDlClient(const [], 200, stream: pending.stream),
      );
      expect(sums.sums, isEmpty);
      expect(sums.signed, isFalse);
    });
  });
}

class _FakeDlClient extends Fake implements HttpClient {
  _FakeDlClient(this._bytes, this._status, {this._stream});
  final List<int> _bytes;
  final int _status;
  final Stream<List<int>>? _stream;
  bool closed = false;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _FakeDlRequest(_bytes, _status, stream: _stream);

  @override
  void close({bool force = false}) => closed = true;
}

class _FakeDlRequest extends Fake implements HttpClientRequest {
  _FakeDlRequest(this._bytes, this._status, {this._stream});
  final List<int> _bytes;
  final int _status;
  final Stream<List<int>>? _stream;

  @override
  final HttpHeaders headers = _FakeDlHeaders();

  @override
  Future<HttpClientResponse> close() async =>
      _FakeDlResponse(_bytes, _status, stream: _stream);
}

class _FakeDlHeaders extends Fake implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _FakeDlResponse extends Fake implements HttpClientResponse {
  _FakeDlResponse(List<int> bytes, this.statusCode, {Stream<List<int>>? stream})
    : _stream = stream ?? Stream.value(bytes);
  final Stream<List<int>> _stream;

  @override
  final int statusCode;

  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int> event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _stream.listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );

  @override
  Stream<S> transform<S>(StreamTransformer<List<int>, S> streamTransformer) =>
      _stream.transform(streamTransformer);

  @override
  Stream<List<int>> timeout(
    Duration timeLimit, {
    void Function(EventSink<List<int>> sink)? onTimeout,
  }) => _stream.timeout(timeLimit, onTimeout: onTimeout);

  @override
  Future<S> fold<S>(
    S initialValue,
    S Function(S previous, List<int> element) combine,
  ) => _stream.fold(initialValue, combine);
}
