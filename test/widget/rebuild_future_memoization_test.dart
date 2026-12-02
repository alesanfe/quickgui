import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';
import 'package:quickgui/features/machines/presentation/details/vm_details_pane.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_security_view.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

class _CountingProbe extends FakeHostProbe {
  int toolCalls = 0;
  int diskCalls = 0;

  @override
  Future<bool> hasTool(String name) {
    toolCalls++;
    return super.hasTool(name);
  }

  @override
  Future<int?> diskImageUsageBytes(String path) {
    diskCalls++;
    return super.diskImageUsageBytes(path);
  }
}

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

  testWidgets('swtpm probe runs once across rebuilds', (tester) async {
    final probe = _CountingProbe();
    final backend = FakeVirtualizationBackend();
    final dir = Directory.systemTemp.createTempSync('memo-test');
    addTearDown(() => dir.deleteSync(recursive: true));

    Future<void> pump() => tester.pumpWidget(
      ProviderScope(
        overrides: [
          vmConfigStoreProvider.overrideWithValue(_ConfStore({'tpm': 'on'})),
          hostProbeProvider.overrideWithValue(probe),
          backendProvider.overrideWithValue(backend),
          trackedBackendProvider.overrideWithValue(backend),
        ],
        child: testApp(
          home: Scaffold(
            body: VmSecurityView(
              vmName: 'vm1',
              confPath: p.join(dir.path, 'vm1.conf'),
            ),
          ),
        ),
      ),
    );

    await pump();
    await tester.pumpAndSettle();
    expect(probe.toolCalls, 1);

    // Repumping the same tree reruns build() — an inline FutureBuilder
    // future would spawn another probe; the provider must not.
    await pump();
    await tester.pumpAndSettle();
    expect(probe.toolCalls, 1);
  });

  testWidgets('cert probe runs once across rebuilds', (tester) async {
    final backend = FakeVirtualizationBackend();
    final dir = Directory.systemTemp.createTempSync('memo-test');
    addTearDown(() => dir.deleteSync(recursive: true));
    Directory(p.join(dir.path, 'tls')).createSync();
    File(p.join(dir.path, 'tls', 'server-cert.pem')).writeAsStringSync('x');

    var certCalls = 0;
    // Single closure instance — in production widget.certProbe is a
    // stable field (the default is a static function), so the tile
    // re-probes only when the cert path changes, not on rebuilds.
    Future<String?> certProbe(String _) async {
      certCalls++;
      return null;
    }

    Future<void> pump() => tester.pumpWidget(
      ProviderScope(
        overrides: [
          vmConfigStoreProvider.overrideWithValue(
            _ConfStore({'spice_tls': 'on', 'access': 'remote'}),
          ),
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          backendProvider.overrideWithValue(backend),
          trackedBackendProvider.overrideWithValue(backend),
        ],
        child: testApp(
          home: Scaffold(
            body: VmSecurityView(
              vmName: 'vm1',
              confPath: p.join(dir.path, 'vm1.conf'),
              certProbe: certProbe,
            ),
          ),
        ),
      ),
    );

    await pump();
    await tester.pumpAndSettle();
    expect(certCalls, 1);

    await pump();
    await tester.pumpAndSettle();
    expect(certCalls, 1);
  });

  testWidgets('disk usage probe runs once across rebuilds', (tester) async {
    final probe = _CountingProbe();
    probe.diskUsage = {'/vms/vm1/disk.qcow2': 1024};

    Future<void> pump() => tester.pumpWidget(
      ProviderScope(
        overrides: [hostProbeProvider.overrideWithValue(probe)],
        child: testApp(
          home: Scaffold(
            body: VmDetailsPane(
              name: 'vm1',
              state: 'stopped',
              conf: const {},
              probe: probe,
              vmDir: '/vms/vm1',
            ),
          ),
        ),
      ),
    );

    await pump();
    await tester.pumpAndSettle();
    expect(probe.diskCalls, 1);

    await pump();
    await tester.pumpAndSettle();
    expect(probe.diskCalls, 1);
  });
}
