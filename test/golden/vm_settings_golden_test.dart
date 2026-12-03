@Tags(['golden'])
library;

import 'dart:io';

import 'package:alchemist/alchemist.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/theme/app_theme.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';
import 'package:quickgui/features/machines/presentation/details/vm_settings_page.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/harness/test_app.dart';

/// Visual lock for the sectioned VM settings editor (QGUI-ALLSET-006)
/// — the per-domain sections render against a fixed conf so field
/// layouts are pixel-compared, not eyeballed. Sections build lazily:
/// the `section` parameter deep-links each scenario.
const _conf = '''
guest_os="linux"
disk_img="ubuntu-24.04/disk.qcow2"
iso="ubuntu-24.04/ubuntu-24.04.iso"
cpu_cores="4"
ram="4G"
display="spice"
ssh_port="22220"
''';

class _Store implements VmConfigStore {
  final _values = <String, String>{
    'guest_os': 'linux',
    'cpu_cores': '4',
    'ram': '4G',
    'display': 'spice',
    'ssh_port': '22220',
  };

  @override
  Future<String> loadRaw(String confPath) async => _conf;

  @override
  String? read(String confPath, String key) => _values[key];

  @override
  Map<String, String?> readKeys(String confPath, Iterable<String> keys) => {
    for (final k in keys) k: _values[k],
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

final Directory _goldVmDir = Directory(
  Platform.environment['QUICKGUI_GOLDEN_DIR'] ?? '/tmp/qg_golden_vmsettings',
);

Widget _app({required bool dark, String? section}) => ProviderScope(
  overrides: [
    vmConfigStoreProvider.overrideWithValue(_Store()),
    preferencesRepositoryProvider.overrideWithValue(
      FakePreferencesRepository(),
    ),
    hostProbeProvider.overrideWithValue(FakeHostProbe()),
    vmLibraryProvider.overrideWith((ref) async => const []),
  ],
  child: testApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: VmSettingsPage(vmName: 'ubuntu-24.04', section: section),
  ),
);

void main() {
  const size = BoxConstraints.tightFor(width: 852, height: 819);

  setUpAll(() async {
    if (_goldVmDir.existsSync()) _goldVmDir.deleteSync(recursive: true);
    _goldVmDir.createSync(recursive: true);
    Directory.current = _goldVmDir;
    await TestLocalizationsDelegate.preload();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async => null,
        );
  });

  for (final dark in [false, true]) {
    final theme = dark ? 'dark' : 'light';
    goldenTest(
      'vm settings ($theme)',
      fileName: 'vm_settings_$theme',
      builder: () => GoldenTestGroup(
        columns: 1,
        children: [
          GoldenTestScenario(
            name: 'general',
            constraints: size,
            child: _app(dark: dark),
          ),
          GoldenTestScenario(
            name: 'resources',
            constraints: size,
            child: _app(dark: dark, section: 'Resources'),
          ),
          GoldenTestScenario(
            name: 'display_network',
            constraints: size,
            child: _app(dark: dark, section: 'Display & sound'),
          ),
        ],
      ),
    );
  }
}
