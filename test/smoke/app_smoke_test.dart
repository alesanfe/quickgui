import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/localization/supported_locales.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/machines/domain/vm_status.dart';
import 'package:quickgui/features/settings/application/load_settings.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/infrastructure/quickemu/api/quickemu_api_client.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

import '../support/fakes/fake_preferences_repository.dart';

/// Smoke tests: the core surfaces the rest of the app depends on exist
/// and behave — if these fail, nothing else will work. QGU-028: beyond
/// isolated units, this composes the bootstrap sequence — settings load,
/// backend discovery under degraded conditions, and an observable
/// read/write round trip — the minimal real operation the app performs.
void main() {
  test('VmConfigStore read/write works end to end', () {
    const store = VmConfigFileStore();
    final tmp = Directory.systemTemp.createTempSync('qe-smoke-');
    addTearDown(() => tmp.deleteSync(recursive: true));
    final conf = '${tmp.path}/vm.conf';
    store.write(conf, 'guest_os', 'linux');
    expect(store.read(conf, 'guest_os'), 'linux');
  });

  test('VmStatus covers the contract states', () {
    expect(VmStatus.values.length, greaterThanOrEqualTo(4));
    expect(VmStatus.fromWire('running'), VmStatus.running);
  });

  test('at least English is a supported locale', () {
    expect(supportedLocales, contains('en'));
  });

  group('boot sequence under degraded conditions (QGU-028)', () {
    test('clean prefs → LoadSettings returns defaults, no throw', () async {
      final prefs = FakePreferencesRepository();
      final r = await LoadSettings(
        prefs,
        supportedLocales: supportedLocales,
        systemLocale: 'en',
      ).call();
      expect(r, isA<Ok<SettingsState>>());
      final s = (r as Ok<SettingsState>).value;
      expect(s.themeMode, AppThemePreference.system);
      expect(s.locale, isNotEmpty);
    });

    test('garbage-typed prefs → settings still resolve safely', () async {
      final prefs = FakePreferencesRepository()
        ..store['dark_mode'] =
            'yes' // wrong type — must not crash
        ..store['locale'] = 12345; // wrong type — must fall back
      final r = await LoadSettings(
        prefs,
        supportedLocales: supportedLocales,
        systemLocale: 'en',
      ).call();
      expect(r, isA<Ok<SettingsState>>());
    });

    test('absent backend → typed probe status, never an exception', () async {
      // A port nothing listens on — the exact "backend missing" boot
      // path. probe() must classify it, not crash bootstrap().
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final deadPort = server.port;
      await server.close();
      final probe = await QuickemuApiClient(
        HttpApiTransport('127.0.0.1', deadPort),
      ).probe();
      expect(probe.status, ApiServiceStatus.unavailable);
      expect(probe.usable, isFalse);
      expect(probe.detail, isNotEmpty);
    });

    test('incompatible endpoint → classified, not trusted', () async {
      // Foreign HTTP service answering /v1/health with non-envelope
      // junk — version-incompatibility must degrade to a typed status.
      final foreign = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => foreign.close(force: true));
      foreign.listen((req) {
        req.response
          ..statusCode = 200
          ..write('not-json-at-all')
          ..close();
      });
      final probe = await QuickemuApiClient(
        HttpApiTransport('127.0.0.1', foreign.port),
      ).probe();
      expect(probe.status, ApiServiceStatus.incompatible);
      expect(probe.usable, isFalse);
    });

    test('endpoint discovery yields transports without touching net', () {
      final candidates = ApiEndpointDiscovery().candidates(
        dataDir: '/tmp/qe-smoke-nonexistent',
        env: const {},
      );
      expect(candidates, isNotEmpty);
      // Last resort is always loopback TCP — never a remote host.
      expect(candidates.last, isA<HttpApiTransport>());
    });

    test('observable read→write→delete round trip with audit trail', () async {
      const store = VmConfigFileStore();
      final tmp = Directory.systemTemp.createTempSync('qe-smoke-rw-');
      addTearDown(() => tmp.deleteSync(recursive: true));
      final conf = '${tmp.path}/vm.conf';

      store.write(conf, 'ram', '4G');
      expect(store.read(conf, 'ram'), '4G');
      store.write(conf, 'ram', '8G');
      expect(store.read(conf, 'ram'), '8G');
      // The audit trail is the observable state a user can inspect.
      expect(VmConfigFileStore.auditLines(conf), isNotEmpty);
      store.delete(conf, 'ram');
      expect(store.read(conf, 'ram'), isNull);
      expect(File(conf).existsSync(), isTrue); // file stays, key gone
    });
  });
}
