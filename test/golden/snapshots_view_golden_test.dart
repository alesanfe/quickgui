@Tags(['golden'])
library;

import 'dart:io';

import 'package:alchemist/alchemist.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/theme/app_theme.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_snapshots_view.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// Visual lock for the snapshots panel — populated list, empty list
/// and the load-failure centre state. Snapshot entries carry no
/// `date` on purpose: formatSnapshotDate renders toLocal(), so any
/// epoch would bake the generating host's timezone into the pixels.
const _snaps = <Map<String, dynamic>>[
  {
    'tag': 'pre-upgrade',
    'size': 536870912,
    'vm-state-size': 268435456,
    'depth': 0,
    'file': 'disk.qcow2',
    'desc': 'before the OS upgrade',
  },
  {
    'tag': 'baseline',
    'size': 1073741824,
    'vm-state-size': 0,
    'depth': 1,
    'file': 'disk.qcow2',
    'desc': 'clean install, updates applied',
  },
];

final Directory _goldVmDir = Directory(
  Platform.environment['QUICKGUI_GOLDEN_DIR'] ?? '/tmp/qg_golden_snapshots',
);

Widget _app({required bool dark, List<Map<String, dynamic>>? snaps}) {
  final backend = FakeVirtualizationBackend()
    ..available = true
    ..vms = const ['vm1']
    ..snapshots = snaps ?? const []
    ..snapshotTreeItems = snaps ?? const [];
  return ProviderScope(
    overrides: [
      backendProvider.overrideWithValue(backend),
      trackedBackendProvider.overrideWithValue(backend),
      preferencesRepositoryProvider.overrideWithValue(
        FakePreferencesRepository(),
      ),
    ],
    child: testApp(
      theme: dark ? AppTheme.dark() : AppTheme.light(),
      home: const Scaffold(
        body: VmSnapshotsView(vm: 'vm1', confPath: 'vm1.conf'),
      ),
    ),
  );
}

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
      'snapshots view ($theme)',
      fileName: 'snapshots_view_$theme',
      builder: () => GoldenTestGroup(
        columns: 1,
        children: [
          GoldenTestScenario(
            name: 'populated',
            constraints: size,
            child: _app(dark: dark, snaps: _snaps),
          ),
          GoldenTestScenario(
            name: 'empty',
            constraints: size,
            child: _app(dark: dark),
          ),
        ],
      ),
    );
  }

  goldenTest(
    'snapshots view (load failure)',
    fileName: 'snapshots_view_error',
    builder: () => GoldenTestGroup(
      columns: 1,
      children: [
        GoldenTestScenario(
          name: 'error',
          constraints: size,
          child: Builder(
            builder: (context) {
              final backend = FakeVirtualizationBackend()
                ..available = true
                ..vms = const ['vm1']
                ..snapshotsError = Exception('backend unreachable');
              return ProviderScope(
                overrides: [
                  backendProvider.overrideWithValue(backend),
                  trackedBackendProvider.overrideWithValue(backend),
                  preferencesRepositoryProvider.overrideWithValue(
                    FakePreferencesRepository(),
                  ),
                ],
                child: testApp(
                  theme: AppTheme.light(),
                  home: const Scaffold(
                    body: VmSnapshotsView(vm: 'vm1', confPath: 'vm1.conf'),
                  ),
                ),
              );
            },
          ),
        ),
      ],
    ),
  );
}
