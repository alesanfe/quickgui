@Tags(['golden'])
library;

import 'dart:async';
import 'dart:io';

import 'package:alchemist/alchemist.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/theme/app_theme.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// QGU-035 — goldens for the states the happy-path interfaces golden
/// does not cover: empty library, perpetual loading and missing
/// backend. Destructive-action dialogs are covered interactively by
/// the capture matrix (test/capture), which can drive taps — alchemist
/// scenarios cannot.
final _stateMachines = <LibraryMachine>[
  const LibraryMachine(
    name: 'ubuntu-24.04',
    confPath: '/vms/ubuntu-24.04.conf',
    state: 'running',
    values: {'cpu_cores': '4', 'ram': '4G'},
    pid: 42424,
  ),
];

Widget _manager({
  required bool dark,
  bool backendAvailable = true,
  Future<List<LibraryMachine>>? library,
}) => ProviderScope(
  overrides: [
    backendProvider.overrideWithValue(
      FakeVirtualizationBackend()
        ..available = backendAvailable
        ..vms = const ['ubuntu-24.04'],
    ),
    hostProbeProvider.overrideWithValue(FakeHostProbe()),
    preferencesRepositoryProvider.overrideWithValue(
      FakePreferencesRepository()..store[prefOnboardingDone] = true,
    ),
    vmLibraryProvider.overrideWith(
      (ref) => library ?? Future.value(_stateMachines),
    ),
  ],
  child: testApp(
    theme: dark ? AppTheme.dark() : AppTheme.light(),
    home: const Manager(),
  ),
);

/// The Manager lists machines by scanning `workingDirectoryProvider`
/// (which reads `Directory.current`) for `*.conf` — same contract as
/// interfaces_golden_test, but these scenarios need an EMPTY library,
/// so the sandbox gets no fixture confs. Without the pin a stray
/// `*.conf` in the checkout root (gitignored runtime artefact) leaks
/// a VM row into every scenario.
final Directory _stateVmDir = Directory(
  Platform.environment['QUICKGUI_GOLDEN_DIR'] ?? '/tmp/qg_golden_states',
);

void _resetStateDir() {
  if (_stateVmDir.existsSync()) _stateVmDir.deleteSync(recursive: true);
  _stateVmDir.createSync(recursive: true);
  Directory.current = _stateVmDir;
}

void main() {
  setUpAll(() {
    _resetStateDir();
    TestLocalizationsDelegate.preload();
  });
  const size = BoxConstraints.tightFor(width: 852, height: 640);

  for (final dark in [false, true]) {
    final theme = dark ? 'dark' : 'light';
    goldenTest(
      'manager states ($theme)',
      fileName: 'vm_states_$theme',
      builder: () => GoldenTestGroup(
        columns: 1,
        children: [
          GoldenTestScenario(
            name: 'empty library',
            constraints: size,
            child: _manager(
              dark: dark,
              library: Future.value(const <LibraryMachine>[]),
            ),
          ),
          GoldenTestScenario(
            name: 'loading',
            constraints: size,
            child: _manager(
              dark: dark,
              library: Completer<List<LibraryMachine>>().future,
            ),
          ),
          GoldenTestScenario(
            name: 'backend missing',
            constraints: size,
            child: _manager(dark: dark, backendAvailable: false),
          ),
        ],
      ),
    );
  }
}
