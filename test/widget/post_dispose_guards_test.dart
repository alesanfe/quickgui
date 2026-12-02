import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/create/presentation/create_page.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';
import 'package:quickgui/features/machines/presentation/details/vm_config_editor.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

class _GatedStore implements VmConfigStore {
  final loads = <Completer<String>>[];

  @override
  Future<String> loadRaw(String confPath) {
    final pending = Completer<String>();
    loads.add(pending);
    return pending.future;
  }

  @override
  String? read(String confPath, String key) => null;

  @override
  Map<String, String?> readKeys(String confPath, Iterable<String> keys) => {
    for (final k in keys) k: null,
  };

  @override
  void write(String confPath, String key, String value) {}

  @override
  void writeAll(String confPath, Map<String, String> entries) {}

  @override
  void delete(String confPath, String key) {}

  @override
  Future<void> saveRaw(String confPath, String content) async {}
}

class _ErrorStore extends _GatedStore {
  @override
  Future<String> loadRaw(String confPath) =>
      Future<String>.error(StateError('read denied'));
}

class _GatedProbe extends FakeHostProbe {
  final ssh = Completer<bool>();

  @override
  Future<bool> isSshAlive(int port) => ssh.future;
}

class _GatedPrefs extends FakePreferencesRepository {
  final workingDir = Completer<String?>();

  @override
  Future<T?> getAs<T>(String key) {
    if (key == prefWorkingDirectory) {
      return workingDir.future.then((v) => v as T?);
    }
    return super.getAs<T>(key);
  }
}

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  // A future resolving after the widget died must not touch setState
  // or a disposed controller — the .then callbacks carry an explicit
  // mounted guard.
  testWidgets('config editor ignores a load completing after dispose', (
    tester,
  ) async {
    final store = _GatedStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vmConfigStoreProvider.overrideWithValue(store),
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          backendProvider.overrideWithValue(FakeVirtualizationBackend()),
          trackedBackendProvider.overrideWithValue(FakeVirtualizationBackend()),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
        ],
        child: testApp(
          home: const Scaffold(
            body: VmConfigEditorDialog(vmName: 'vm1', confPath: 'vm1.conf'),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(store.loads, hasLength(1));
    await tester.pumpWidget(const SizedBox());
    store.loads.single.complete('guest_os="linux"\n');
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  // A failing loadRaw leaves _loading=true forever — the spinner never
  // resolves and the error escapes as an unhandled async error.
  testWidgets('config editor surfaces a load failure, not a dead spinner', (
    tester,
  ) async {
    final store = _ErrorStore();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          vmConfigStoreProvider.overrideWithValue(store),
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          backendProvider.overrideWithValue(FakeVirtualizationBackend()),
          trackedBackendProvider.overrideWithValue(FakeVirtualizationBackend()),
          preferencesRepositoryProvider.overrideWithValue(
            FakePreferencesRepository(),
          ),
        ],
        child: testApp(
          home: const Scaffold(
            body: VmConfigEditorDialog(vmName: 'vm1', confPath: 'vm1.conf'),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
    expect(tester.takeException(), isNull);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('Unable to load'), findsOneWidget);
  });

  // The row's ssh probe resolves after the Manager is gone — setState
  // on the dead State must be skipped.
  testWidgets('ssh port probe resolving after dispose stays silent', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final original = Directory.current;
    final dir = Directory.systemTemp.createTempSync('qg-postdispose-');
    addTearDown(() {
      Directory.current = original;
      dir.deleteSync(recursive: true);
    });
    Directory.current = dir;
    File('${dir.path}/vm1.conf').writeAsStringSync('guest_os="linux"\n');
    Directory('${dir.path}/vm1').createSync();
    File('${dir.path}/vm1/vm1.ports').writeAsStringSync('ssh,2222\n');
    final backend = FakeVirtualizationBackend()
      ..vms = ['vm1']
      ..capabilities = {
        'capabilities': {'structuredStatus': true},
      }
      ..states = {
        'vm1': {'state': 'running'},
      };
    final preferences = FakePreferencesRepository()
      ..store[prefWorkingDirectory] = dir.path;
    final host = _GatedProbe()
      ..dir = dir.path
      ..terminal = 'xterm';
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backendProvider.overrideWithValue(backend),
          trackedBackendProvider.overrideWithValue(backend),
          hostProbeProvider.overrideWithValue(host),
          preferencesRepositoryProvider.overrideWithValue(preferences),
          osIconsProvider.overrideWithValue({}),
        ],
        child: testApp(home: const Manager()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    host.ssh.complete(true);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  // The create page's working-directory probe resolves after the page
  // is gone — `ref.read` on the dead State must be skipped.
  testWidgets('create page ignores a pref resolving after dispose', (
    tester,
  ) async {
    final prefs = _GatedPrefs();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          preferencesRepositoryProvider.overrideWithValue(prefs),
          hostProbeProvider.overrideWithValue(FakeHostProbe()),
          backendProvider.overrideWithValue(FakeVirtualizationBackend()),
          trackedBackendProvider.overrideWithValue(FakeVirtualizationBackend()),
        ],
        child: testApp(home: const Scaffold(body: CreatePage())),
      ),
    );
    await tester.pump();
    await tester.pumpWidget(const SizedBox());
    prefs.workingDir.complete(null);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
