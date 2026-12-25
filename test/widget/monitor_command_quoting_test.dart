import 'dart:io';

import 'package:file_picker_platform_interface/file_picker_platform_interface.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/presentation/details/vm_console_page.dart';
import 'package:quickgui/features/machines/presentation/details/vm_page.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../support/fakes/fake_file_picker.dart';
import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

/// HMP monitor commands are single strings parsed by QEMU's own
/// argument splitter — user-influenced values (picked ISO paths, VM
/// names) must not arrive as bare whitespace-separated tokens.
class _RecordingBackend extends FakeVirtualizationBackend {
  final List<String> monitorCommands = [];

  @override
  Future<ProcResult> monitorCommand(String target, String command) {
    monitorCommands.add(command);
    return super.monitorCommand(target, command);
  }
}

void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory dir;
  late Directory original;
  late _RecordingBackend backend;
  late FakeHostProbe host;
  late FakePreferencesRepository prefs;

  setUp(() {
    original = Directory.current;
    dir = Directory.systemTemp.createTempSync('qg-hmp-');
    Directory.current = dir;
    backend = _RecordingBackend()
      ..vms = ['vm1']
      ..states = {
        'vm1': {'name': 'vm1', 'state': 'running', 'pid': 4242},
      }
      ..jsonResponses['monitor-cmd'] = {};
    host = FakeHostProbe()..dir = dir.path;
    prefs = FakePreferencesRepository()..store[prefWorkingDirectory] = dir.path;
    File('${dir.path}/vm1.conf').writeAsStringSync('guest_os="linux"\n');
  });

  tearDown(() {
    Directory.current = original;
    dir.deleteSync(recursive: true);
  });

  Widget app(Widget home) => ProviderScope(
    overrides: [
      backendProvider.overrideWithValue(backend),
      trackedBackendProvider.overrideWithValue(backend),
      hostProbeProvider.overrideWithValue(host),
      preferencesRepositoryProvider.overrideWithValue(prefs),
      osIconsProvider.overrideWithValue({}),
      osCatalogueProvider.overrideWithValue(Future.value([])),
    ],
    child: testApp(home: home),
  );

  testWidgets('Replace CD/ISO quotes picked paths containing spaces', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final prior = FilePickerPlatform.instance;
    FilePickerPlatform.instance = FakeFilePicker()
      ..files = [FakePlatformFile('/tmp/my iso.iso')];
    addTearDown(() => FilePickerPlatform.instance = prior);

    await tester.pumpWidget(app(const VmPage(vmName: 'vm1')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.tap(find.byTooltip('Advanced'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replace CD/ISO…'));
    await tester.pumpAndSettle();

    final hmpCommands = backend.actionCalls
        .where((a) => a.contains('--monitor-cmd'))
        .map((a) => a[a.indexOf('--monitor-cmd') + 1])
        .toList();
    expect(hmpCommands, contains('info block'));
    // Unquoted, QEMU's HMP lexer splits '/tmp/my iso.iso' into two
    // arguments and the change fails with "Unknown driver 'iso.iso'".
    expect(hmpCommands, contains('change cd0 "/tmp/my iso.iso"'));
  });

  // STO-03 hardware regression: real `info block` output — captured
  // from QEMU 6.2 launched exactly the way quickemu-launch emits x86
  // cdroms (`-drive media=cdrom,index=2`, no id=) — never contains the
  // word 'cdrom' in any line. The device id is QEMU's auto-generated
  // `ide2-cd0`, so a parser scanning for 'cdrom' lines matches nothing,
  // the resolution silently falls back to 'cd0' and the change/eject
  // hits a device that does not exist on x86 VMs. The capture fixtures
  // once encoded a fabricated `virtio cdrom media=cdrom` line no QEMU
  // version emits — the test validated the parser against fiction.
  testWidgets('Replace CD/ISO resolves the real ide2-cd0 device id', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1600, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    backend.jsonResponses['monitor-cmd'] = {
      'reply': '''
ide2-cd0 (#block198): /home/user/quickemu/vm/rancheros.iso (raw, read-only)
    Attached to:      /machine/unattached/device[18]
    Removable device: not locked, tray closed
    Cache mode:       writeback

sd0: [not inserted]
    Removable device: not locked, tray closed
''',
    };
    final prior = FilePickerPlatform.instance;
    FilePickerPlatform.instance = FakeFilePicker()
      ..files = [FakePlatformFile('/tmp/my iso.iso')];
    addTearDown(() => FilePickerPlatform.instance = prior);

    await tester.pumpWidget(app(const VmPage(vmName: 'vm1')));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 60));
    }
    await tester.tap(find.byTooltip('Advanced'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replace CD/ISO…'));
    await tester.pumpAndSettle();

    final hmpCommands = backend.actionCalls
        .where((a) => a.contains('--monitor-cmd'))
        .map((a) => a[a.indexOf('--monitor-cmd') + 1])
        .toList();
    expect(hmpCommands, contains('change ide2-cd0 "/tmp/my iso.iso"'));
    expect(hmpCommands.where((c) => c.startsWith('change cd0 ')), isEmpty);
  });

  testWidgets('screendump fallback keeps VM names with spaces atomic', (
    tester,
  ) async {
    File('${dir.path}/my vm.conf').writeAsStringSync('name="my vm"\n');
    await tester.pumpWidget(
      app(VmConsolePage(vm: 'my vm', confPath: '${dir.path}/my vm.conf')),
    );
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }

    expect(backend.monitorCommands, isNotEmpty);
    final command = backend.monitorCommands.first;
    expect(command, startsWith('screendump '));
    // The filename is one HMP argument — an embedded space would
    // split it and QEMU would dump to a truncated path instead.
    final fileArg = command.substring('screendump '.length).trim();
    expect(fileArg.contains(' '), isFalse);
  });
}
