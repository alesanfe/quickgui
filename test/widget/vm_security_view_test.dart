import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_security_view.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

class _ConfStore implements VmConfigStore {
  _ConfStore(this.conf);

  final Map<String, String> conf;

  @override
  Future<String> loadRaw(String confPath) async =>
      conf.entries.map((e) => '${e.key}="${e.value}"\n').join();

  @override
  String? read(String confPath, String key) => conf[key];

  @override
  Map<String, String?> readKeys(String confPath, Iterable<String> keys) => {
    for (final k in keys) k: conf[k],
  };

  @override
  void write(String confPath, String key, String value) => conf[key] = value;

  @override
  void writeAll(String confPath, Map<String, String> entries) =>
      conf.addAll(entries);

  @override
  void delete(String confPath, String key) => conf.remove(key);

  @override
  Future<void> saveRaw(String confPath, String content) async {}
}

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late FakeVirtualizationBackend backend;

  Future<void> open(
    WidgetTester tester,
    Directory dir,
    Map<String, String> conf, {
    Future<String?> Function(String)? certProbe,
  }) async {
    backend = FakeVirtualizationBackend();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vmConfigStoreProvider.overrideWithValue(_ConfStore(conf)),
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          backendProvider.overrideWithValue(backend),
          trackedBackendProvider.overrideWithValue(backend),
        ],
        child: testApp(
          // A Scaffold ancestor backs the snackbars the actions fire
          // (in production the dialog sits over the VM page).
          home: Scaffold(
            body: VmSecurityView(
              vmName: 'vm1',
              confPath: p.join(dir.path, 'vm1.conf'),
              certProbe: certProbe ?? (_) async => null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('TLS off shows the disabled tile', (tester) async {
    final dir = Directory.systemTemp.createTempSync('sec-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    await open(tester, dir, {});
    expect(find.text('SPICE TLS'), findsOneWidget);
    expect(find.textContaining('cleartext channels'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TLS on with local access explains it is ignored', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('sec-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    await open(tester, dir, {'spice_tls': 'on', 'access': 'local'});
    expect(find.textContaining('ignored'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TLS on + TCP without material is pending generation', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('sec-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    await open(tester, dir, {'spice_tls': 'on', 'access': 'remote'});
    expect(find.textContaining('generated'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TLS on + TCP + cert shows validity from the probe', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('sec-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    Directory(p.join(dir.path, 'tls')).createSync();
    File(p.join(dir.path, 'tls', 'server-cert.pem')).writeAsStringSync('PEM');
    await open(tester, dir, {
      'spice_tls': 'on',
      'access': 'remote',
    }, certProbe: (_) async => 'notAfter=Dec 31 23:59:59 2030 GMT\n');
    expect(find.textContaining('valid until 2030-12-31'), findsOneWidget);
    expect(find.text('Copy connect command'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('expired cert turns the tile red with the rotate hint', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('sec-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    Directory(p.join(dir.path, 'tls')).createSync();
    File(p.join(dir.path, 'tls', 'server-cert.pem')).writeAsStringSync('PEM');
    await open(tester, dir, {
      'spice_tls': 'on',
      'access': 'remote',
    }, certProbe: (_) async => 'notAfter=Jan  1 00:00:00 2020 GMT\n');
    expect(find.textContaining('expired'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // The expiry comparison must read the injectable clock, not
  // DateTime.now(): frozen at 2031 a cert notAfter mid-2030 is past
  // even though it lies ahead of wall time, so the tile flips red.
  testWidgets('cert expiry honours the injected clock', (tester) async {
    final dir = Directory.systemTemp.createTempSync('sec-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    Directory(p.join(dir.path, 'tls')).createSync();
    File(p.join(dir.path, 'tls', 'server-cert.pem')).writeAsStringSync('PEM');
    await withClock(Clock.fixed(DateTime.utc(2031)), () async {
      await open(tester, dir, {
        'spice_tls': 'on',
        'access': 'remote',
      }, certProbe: (_) async => 'notAfter=Jun  1 00:00:00 2030 GMT\n');
    });
    expect(find.textContaining('expired'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  // SEC-03 renew/revoke: deleting <vm>/tls is the rotation path for
  // a private per-VM CA — the launcher re-signs on the next start.
  testWidgets('regenerate deletes the tls dir after confirmation', (
    tester,
  ) async {
    final dir = Directory.systemTemp.createTempSync('sec-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    final tls = Directory(p.join(dir.path, 'tls'))..createSync();
    File(p.join(tls.path, 'server-cert.pem')).writeAsStringSync('PEM');
    await open(tester, dir, {
      'spice_tls': 'on',
      'access': 'remote',
    }, certProbe: (_) async => 'notAfter=Dec 31 23:59:59 2030 GMT\n');
    await tester.tap(find.text('Regenerate certificates'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Regenerate'));
    await tester.pumpAndSettle();
    expect(tls.existsSync(), isFalse);
    expect(tester.takeException(), isNull);
  });

  // STO-05: a <disk>.key sidecar exposes the rotate action, which
  // confirms and then dispatches --luks-rekey through the backend.
  testWidgets('Rotate disk key confirms then runs luks-rekey', (tester) async {
    final dir = Directory.systemTemp.createTempSync('sec-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    File(p.join(dir.path, 'disk.qcow2.key')).writeAsStringSync('key');
    await open(tester, dir, {'disk_img': 'disk.qcow2', 'disk_encrypt': 'luks'});
    backend.jsonResponses['luks-rekey'] = {};
    await tester.tap(find.text('Rotate disk key'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Rotate'));
    await tester.pumpAndSettle();
    expect(backend.actionCalls, [
      ['--vm', p.join(dir.path, 'vm1.conf'), '--luks-rekey'],
    ]);
    expect(tester.takeException(), isNull);
  });
}
