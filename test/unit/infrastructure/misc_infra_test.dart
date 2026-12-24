import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/infrastructure/networking/quickgui_releases.dart';
import 'package:quickgui/infrastructure/settings/json_preferences_repository.dart';
import 'package:quickgui/infrastructure/settings/shared_preferences_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('JsonFilePreferencesRepository', () {
    test(
      'round-trips types in the plugin layout and survives corrupt JSON',
      () async {
        final tmp = await Directory.systemTemp.createTemp('qg-prefs');
        final file = File('${tmp.path}/shared_preferences.json');
        final repo = JsonFilePreferencesRepository(file);
        await repo.set('s', 'text');
        await repo.set('i', 7);
        await repo.set('l', <String>['a']);
        // Same layout the desktop plugin + the CLI manipulate.
        final onDisk = jsonDecode(await file.readAsString()) as Map;
        expect(onDisk['flutter.s'], 'text');
        expect(await repo.get('i'), 7);
        expect(await repo.get('l'), ['a']);
        // Interop: values the CLI wrote with prefs set are read back.
        await file.writeAsString(
          jsonEncode({'flutter.workingDirectory': '/vms'}),
        );
        expect(await repo.get('workingDirectory'), '/vms');
        // QGUI-P0-061 corrupt-data recovery: corruption is quarantined
        // aside — never silently destroyed — and the store heals fresh.
        await file.writeAsString('{"flutter.s":');
        expect(await repo.get('s'), isNull);
        // The original path is free again and exactly one quarantine
        // sibling preserves the corrupt bytes for manual recovery.
        expect(file.existsSync(), isFalse);
        final quarantined = tmp
            .listSync()
            .whereType<File>()
            .where((f) => f.path.contains('.corrupt-'))
            .toList();
        expect(quarantined, hasLength(1));
        expect(await quarantined.single.readAsString(), '{"flutter.s":');
        // A second read does not re-quarantine (nothing left to move);
        // the next write heals the store fresh.
        expect(await repo.get('s'), isNull);
        expect(tmp.listSync().whereType<File>(), hasLength(1));
        await repo.set('s', 'healed');
        expect(await repo.get('s'), 'healed');
        await tmp.delete(recursive: true);
      },
    );
  });

  group('SharedPreferencesRepository', () {
    test('round-trips every supported type', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = SharedPreferencesRepository();
      await repo.set('s', 'text');
      await repo.set('i', 7);
      await repo.set('b', true);
      await repo.set('d', 1.5);
      await repo.set('l', <String>['a', 'b']);
      expect(await repo.get('s'), 'text');
      expect(await repo.get('i'), 7);
      expect(await repo.get('b'), true);
      expect(await repo.get('d'), 1.5);
      expect(await repo.get('l'), ['a', 'b']);
      expect(await repo.get('missing'), isNull);
    });

    test('set(key, null) clears the stored value', () async {
      // Parity with JsonFilePreferencesRepository, where a null write
      // makes get() return null. A no-op here would leave the stale
      // value readable — the two stores would disagree.
      SharedPreferences.setMockInitialValues({});
      final repo = SharedPreferencesRepository();
      await repo.set('k', 'old');
      await repo.set('k', null);
      expect(await repo.get('k'), isNull);
    });
  });

  group('fetchLatestQuickguiRelease', () {
    test('parses tag_name from the GitHub payload', () async {
      final r = await HttpOverrides.runZoned(
        fetchLatestQuickguiRelease,
        createHttpClient: (_) =>
            _FakeHttpClient('{"tag_name": "1.2.3", "other": 1}'),
      );
      expect(r.version, '1.2.3');
      expect(r.errorKind, isNull);
    });

    test('flags a "response" error when the payload has no tag', () async {
      final r = await HttpOverrides.runZoned(
        fetchLatestQuickguiRelease,
        createHttpClient: (_) => _FakeHttpClient('{"name": "release"}'),
      );
      expect(r.version, isEmpty);
      expect(r.errorKind, 'response');
    });

    test('flags a "rejected" error on 4xx HTTP status', () async {
      final r = await HttpOverrides.runZoned(
        fetchLatestQuickguiRelease,
        createHttpClient: (_) =>
            _FakeHttpClient('rate limited', statusCode: 429),
      );
      expect(r.version, isEmpty);
      // 4xx is a rejected request, not a temporary outage — the dialog
      // must not call it "temporarily unavailable" (UPD-102).
      expect(r.errorKind, 'rejected');
    });

    test('flags a "service" error on 5xx HTTP status', () async {
      final r = await HttpOverrides.runZoned(
        fetchLatestQuickguiRelease,
        createHttpClient: (_) =>
            _FakeHttpClient('server error', statusCode: 503),
      );
      expect(r.version, isEmpty);
      expect(r.errorKind, 'service');
    });

    test('closes the http client on success', () async {
      _FakeHttpClient? made;
      await HttpOverrides.runZoned(
        fetchLatestQuickguiRelease,
        createHttpClient: (_) =>
            made = _FakeHttpClient('{"tag_name": "1.2.3"}'),
      );
      expect(made!.closed, isTrue);
    });

    test('closes the http client on a non-200 status', () async {
      _FakeHttpClient? made;
      await HttpOverrides.runZoned(
        fetchLatestQuickguiRelease,
        createHttpClient: (_) =>
            made = _FakeHttpClient('denied', statusCode: 403),
      );
      expect(made!.closed, isTrue);
    });

    test('closes the http client when the request throws', () async {
      _FailingHttpClient? made;
      await HttpOverrides.runZoned(
        fetchLatestQuickguiRelease,
        createHttpClient: (_) => made = _FailingHttpClient(),
      );
      expect(made!.closed, isTrue);
    });

    test('flags a "connection" error when the request fails', () async {
      final r = await HttpOverrides.runZoned(
        fetchLatestQuickguiRelease,
        createHttpClient: (_) => _FailingHttpClient(),
      );
      expect(r.version, isEmpty);
      expect(r.errorKind, 'connection');
    });

    test('a stalled body times out instead of hanging', () async {
      // Headers arrive (200), one chunk lands, then the peer goes
      // silent — the body join must be bounded like the header wait
      // or the update check pends forever.
      final pending = StreamController<List<int>>();
      addTearDown(pending.close);
      pending.add(utf8.encode('{"tag_name":'));
      final r = await HttpOverrides.runZoned(
        () => fetchLatestQuickguiRelease(
          bodyTimeout: const Duration(milliseconds: 200),
        ),
        createHttpClient: (_) => _FakeHttpClient.stream(pending.stream),
      );
      expect(r.errorKind, 'timeout');
    });
  });
}

class _FakeHttpClient extends Fake implements HttpClient {
  _FakeHttpClient(this._body, {this.statusCode = 200}) : _stream = null;
  _FakeHttpClient.stream(Stream<List<int>> stream)
    : _body = '',
      statusCode = 200,
      _stream = stream;
  final String _body;
  final Stream<List<int>>? _stream;
  final int statusCode;
  bool closed = false;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async =>
      _FakeRequest(_body, statusCode, stream: _stream);

  @override
  void close({bool force = false}) => closed = true;
}

class _FailingHttpClient extends Fake implements HttpClient {
  bool closed = false;

  @override
  Future<HttpClientRequest> getUrl(Uri url) =>
      throw const SocketException('offline');

  @override
  void close({bool force = false}) => closed = true;
}

class _FakeRequest extends Fake implements HttpClientRequest {
  _FakeRequest(this._body, this._statusCode, {this._stream});
  final String _body;
  final int _statusCode;
  final Stream<List<int>>? _stream;

  @override
  final HttpHeaders headers = _FakeHeaders();

  @override
  Future<HttpClientResponse> close() async =>
      _FakeResponse(_body, _statusCode, stream: _stream);
}

class _FakeHeaders extends Fake implements HttpHeaders {
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {}
}

class _FakeResponse extends Fake implements HttpClientResponse {
  _FakeResponse(String body, this._statusCode, {Stream<List<int>>? stream})
    : _stream = stream ?? Stream.value(utf8.encode(body));
  final int _statusCode;
  late final Stream<List<int>> _stream;

  @override
  int get statusCode => _statusCode;

  @override
  Stream<S> transform<S>(StreamTransformer<List<int>, S> streamTransformer) =>
      _stream.transform(streamTransformer);
}
