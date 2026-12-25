import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/vm_grouping.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/features/machines/providers/vm_tags_providers.dart';
import 'package:quickgui/features/settings/domain/ui_preferences.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';

import '../../support/fakes/fake_host_probe.dart';
import '../../support/fakes/fake_preferences_repository.dart';
import '../../support/fakes/fake_virtualization_backend.dart';

void main() {
  late FakePreferencesRepository prefs;
  late FakeHostProbe host;
  late FakeVirtualizationBackend backend;
  late Directory dir;
  late Directory original;

  ProviderContainer container() => ProviderContainer(
    overrides: [
      preferencesRepositoryProvider.overrideWithValue(prefs),
      hostProbeProvider.overrideWithValue(host),
      backendProvider.overrideWithValue(backend),
    ],
  );

  setUp(() {
    original = Directory.current;
    dir = Directory.systemTemp.createTempSync('qg-prov-');
    Directory.current = dir;
    prefs = FakePreferencesRepository();
    host = FakeHostProbe()..dir = dir.path;
    backend = FakeVirtualizationBackend();
  });

  tearDown(() {
    Directory.current = original;
    dir.deleteSync(recursive: true);
  });

  group('VmTagsController', () {
    test('starts empty and persists tags', () async {
      final c = container();
      addTearDown(c.dispose);
      final ctrl = c.read(vmTagsProvider.notifier);
      expect(c.read(vmTagsProvider), isEmpty);
      await ctrl.setTags('vm1', ['prod', 'linux']);
      await ctrl.addTag('vm1', 'prod'); // dedup
      await ctrl.addTag('vm2', 'dev');
      expect(ctrl.tagsFor('vm1'), ['prod', 'linux']);
      expect(ctrl.allTags, ['dev', 'linux', 'prod']);
      final stored = prefs.store[prefVmTags]! as String;
      expect(stored, contains('vm1'));
      await ctrl.removeTag('vm1', 'linux');
      expect(ctrl.tagsFor('vm1'), ['prod']);
      await ctrl.setTags('vm1', const []);
      expect(ctrl.tagsFor('vm1'), isEmpty);
    });

    test('allVmTagsProvider reflects tags added after first read', () async {
      final c = container();
      addTearDown(c.dispose);
      final ctrl = c.read(vmTagsProvider.notifier);
      // First read caches the provider's value — it must still
      // rebuild when the underlying tag map changes, or the tag
      // editor's completion suggestions go stale for the session.
      expect(c.read(allVmTagsProvider), isEmpty);
      await ctrl.addTag('vm1', 'prod');
      expect(c.read(allVmTagsProvider), contains('prod'));
      await ctrl.addTag('vm2', 'dev');
      expect(c.read(allVmTagsProvider), containsAll(['dev', 'prod']));
    });

    test('loads persisted JSON and survives corruption', () async {
      prefs.store[prefVmTags] = '{"a":["x","y"],"b":42}';
      final c = container();
      addTearDown(c.dispose);
      final ctrl = c.read(vmTagsProvider.notifier);
      await pumpEventQueue();
      expect(ctrl.tagsFor('a'), ['x', 'y']);
      expect(ctrl.tagsFor('b'), isEmpty); // non-List value skipped
      prefs.store[prefVmTags] = '{not json';
      final c2 = container();
      addTearDown(c2.dispose);
      await pumpEventQueue();
      expect(c2.read(vmTagsProvider), isEmpty);
    });

    test('concurrent adds on one VM lose no tag', () async {
      // addTag reads `current` before its setTags await resolves —
      // two overlapping mutations snapshot the same base and the
      // second write drops the first tag.
      final c = container();
      addTearDown(c.dispose);
      final ctrl = c.read(vmTagsProvider.notifier);
      await Future.wait([
        ctrl.addTag('vm1', 'alpha'),
        ctrl.addTag('vm1', 'beta'),
      ]);
      expect(ctrl.tagsFor('vm1'), containsAll(['alpha', 'beta']));
    });
  });

  group('VmCollectionsController', () {
    test('rejects names that cannot round-trip through tag encoding', () async {
      final c = container();
      addTearDown(c.dispose);
      final tags = c.read(vmTagsProvider.notifier);
      final cols = c.read(vmCollectionsProvider.notifier);
      // `_ops:x` is ignored by isCollectionTag (underscore prefix) and
      // `a:b:x` parses its path as `a` — neither can hold members.
      await cols.declare('_ops');
      await cols.declare('a:b');
      await cols.declare('good');
      expect(c.read(vmCollectionsProvider), {'good'});
      // A caller bypassing declare must not write membership tags the
      // renderer cannot honour either.
      await tags.moveToCollection('vm1', '_ops');
      await tags.moveToCollection('vm2', 'a:b');
      expect(tags.tagsFor('vm1'), isNot(contains('_ops:vm1')));
      expect(tags.tagsFor('vm2'), isNot(contains('a:b:vm2')));
      expect(vmCollection(tags.tagsFor('vm2')), isNull);
    });

    test(
      'rename to an invalid path leaves tags and declared set intact',
      () async {
        prefs.store[prefVmTags] = '{"vm1":["web:vm1"]}';
        prefs.store[prefVmCollections] = '["web"]';
        final c = container();
        addTearDown(c.dispose);
        final tags = c.read(vmTagsProvider.notifier);
        await tags.renameCollection('web', 'x:y');
        expect(tags.tagsFor('vm1'), ['web:vm1']);
        // The collections controller loads lazily — instantiate and
        // flush before asserting its state.
        c.read(vmCollectionsProvider);
        await pumpEventQueue();
        expect(c.read(vmCollectionsProvider), {'web'});
      },
    );

    test('load drops declared names that cannot be tag paths', () async {
      prefs.store[prefVmCollections] = '["_ops","a:b","good","a//b"]';
      final c = container();
      addTearDown(c.dispose);
      c.read(vmCollectionsProvider);
      await pumpEventQueue();
      expect(c.read(vmCollectionsProvider), {'good'});
    });
  });

  group('UiPreferencesController', () {
    test('defaults then loads persisted values', () async {
      final c = container();
      addTearDown(c.dispose);
      expect(c.read(uiPreferencesProvider), const UiPreferences());
      await pumpEventQueue();
      prefs.store[prefRefreshIntervalSeconds] = 9;
      prefs.store[prefPreferredViewer] = 'remote-viewer';
      prefs.store[prefNotifyOnComplete] = false;
      prefs.store[prefConfirmRiskyActions] = false;
      prefs.store[prefAdvancedConfig] = true;
      final c2 = container();
      addTearDown(c2.dispose);
      c2.read(uiPreferencesProvider);
      await pumpEventQueue();
      final s = c2.read(uiPreferencesProvider);
      expect(s.refreshIntervalSeconds, 9);
      expect(s.preferredViewer, 'remote-viewer');
      expect(s.notifyOnDownloadEnd, isFalse);
      expect(s.confirmRiskyActions, isFalse);
      expect(s.advancedConfig, isTrue);
    });

    test('loads close-to-tray and a validated initial view', () async {
      prefs.store[prefCloseToTray] = true;
      prefs.store[prefInitialView] = 'machines';
      final c = container();
      addTearDown(c.dispose);
      c.read(uiPreferencesProvider);
      await pumpEventQueue();
      final s = c.read(uiPreferencesProvider);
      expect(s.closeToTray, isTrue);
      expect(s.initialView, 'machines');
    });

    test('a corrupt initial view falls back to the dashboard', () async {
      prefs.store[prefInitialView] = 'definitely-not-a-page';
      final c = container();
      addTearDown(c.dispose);
      c.read(uiPreferencesProvider);
      await pumpEventQueue();
      expect(c.read(uiPreferencesProvider).initialView, 'home');
    });

    test('close-to-tray and initial view setters persist', () async {
      final c = container();
      addTearDown(c.dispose);
      final ctrl = c.read(uiPreferencesProvider.notifier);
      await pumpEventQueue();
      await ctrl.setCloseToTray(true);
      await ctrl.setInitialView('activity');
      expect(prefs.store[prefCloseToTray], isTrue);
      expect(prefs.store[prefInitialView], 'activity');
      expect(c.read(uiPreferencesProvider).closeToTray, isTrue);
      expect(c.read(uiPreferencesProvider).initialView, 'activity');
    });

    test('execution and session preferences round-trip validated', () async {
      final c = container();
      addTearDown(c.dispose);
      final ctrl = c.read(uiPreferencesProvider.notifier);
      await pumpEventQueue();
      await ctrl.setDensity('compact');
      await ctrl.setRestoreSession(true);
      await ctrl.setBootVerificationTimeoutMinutes(5);
      await ctrl.setDefaultFirmware('efi');
      await ctrl.setDefaultAcceleration('tcg');
      final s = c.read(uiPreferencesProvider);
      expect(s.density, 'compact');
      expect(s.restoreSession, isTrue);
      expect(s.bootVerificationTimeoutMinutes, 5);
      expect(s.defaultFirmware, 'efi');
      expect(s.defaultAcceleration, 'tcg');
      expect(prefs.store[prefDensity], 'compact');
      expect(prefs.store[prefBootVerificationTimeoutMinutes], 5);
    });

    test('corrupt execution preferences degrade to safe defaults', () async {
      prefs.store[prefDensity] = 'ultra-wide';
      prefs.store[prefDefaultFirmware] = 'quantum';
      prefs.store[prefDefaultAcceleration] = 'warp';
      prefs.store[prefBootVerificationTimeoutMinutes] = 9000;
      final c = container();
      addTearDown(c.dispose);
      c.read(uiPreferencesProvider);
      await pumpEventQueue();
      final s = c.read(uiPreferencesProvider);
      expect(s.density, 'comfortable');
      expect(s.defaultFirmware, 'auto');
      expect(s.defaultAcceleration, 'auto');
      // Out-of-range clamps into the dialog-representable window.
      expect(s.bootVerificationTimeoutMinutes, 60);
    });

    test('setters update state and persist', () async {
      final c = container();
      addTearDown(c.dispose);
      final ctrl = c.read(uiPreferencesProvider.notifier);
      await pumpEventQueue(); // let async _load settle before writing
      await ctrl.setRefreshIntervalSeconds(30);
      await ctrl.setPreferredViewer('spicy');
      await ctrl.setNotifyOnDownloadEnd(false);
      await ctrl.setConfirmRiskyActions(false);
      await ctrl.setAdvancedConfig(true);
      final s = c.read(uiPreferencesProvider);
      expect(s.refreshIntervalSeconds, 30);
      expect(prefs.store[prefPreferredViewer], 'spicy');
      expect(prefs.store[prefNotifyOnComplete], false);
      expect(prefs.store[prefConfirmRiskyActions], false);
      expect(prefs.store[prefAdvancedConfig], true);
    });
  });

  group('vmLibraryProvider', () {
    test('lists conf-backed VMs sorted, skips non-VM files', () async {
      File('${dir.path}/b.conf').writeAsStringSync('guest_os="linux"\n');
      File('${dir.path}/a.conf')
          .writeAsStringSync('guest_os="windows"\ndisk_img="disk.qcow2"\n');
      File('${dir.path}/a/disk.qcow2').createSync(recursive: true);
      File('${dir.path}/a/disk.qcow2').writeAsStringSync('xxxx');
      File('${dir.path}/note.txt').writeAsStringSync('not a vm');
      File('${dir.path}/novm.conf').writeAsStringSync('ram="2G"\n');
      // The provider inspects VMs by their full path minus extension —
      // p.join keeps the key identical on every platform's separator.
      backend.states = {
        p.join(dir.path, 'a'): {'name': 'a', 'state': 'running', 'pid': 111},
        p.join(dir.path, 'b'): {'name': 'b', 'state': 'stopped'},
      };
      host.alivePids = {111};
      Directory('${dir.path}/a').createSync(recursive: true);
      File('${dir.path}/a/a.pid').writeAsStringSync('111\n');
      final c = container();
      addTearDown(c.dispose);
      final vms = await c.read(vmLibraryProvider.future);
      expect(vms.map((v) => v.name), ['a', 'b']);
      final a = vms.first;
      expect(a.state, 'running');
      expect(a.pid, 111);
      expect(a.active, isTrue);
      expect(a.values['guest_os'], 'windows');
      expect(vms.last.state, 'stopped');
      expect(vms.last.active, isFalse);
    });

    test('marks stale VMs whose pid died', () async {
      File('${dir.path}/gone.conf').writeAsStringSync('guest_os="linux"\n');
      Directory('${dir.path}/gone').createSync();
      File('${dir.path}/gone/gone.pid').writeAsStringSync('999');
      backend.states = {
        p.join(dir.path, 'gone'): {
          'name': 'gone',
          'state': 'running',
          'pid': 999,
        },
      };
      host.alivePids = const {}; // pid 999 not alive
      final c = container();
      addTearDown(c.dispose);
      final vms = await c.read(vmLibraryProvider.future);
      expect(vms.single.state, 'stale');
    });

    test(
      'marks stale a VM whose pid was recycled by a foreign process',
      () async {
        // Regression: pid reuse — qemu is gone but the pid now belongs
        // to something else. Bare liveness kept the machine 'running'.
        File('${dir.path}/gone.conf').writeAsStringSync('guest_os="linux"\n');
        Directory('${dir.path}/gone').createSync();
        File('${dir.path}/gone/gone.pid').writeAsStringSync('999');
        backend.states = {
          p.join(dir.path, 'gone'): {
            'name': 'gone',
            'state': 'running',
            'pid': 999,
          },
        };
        host.alivePids = const {999}; // alive — but not the VM's qemu
        host.foreignPids = const {999};
        final c = container();
        addTearDown(c.dispose);
        final vms = await c.read(vmLibraryProvider.future);
        expect(vms.single.state, 'stale');
      },
    );

    test('empty directory yields an empty library', () async {
      final c = container();
      addTearDown(c.dispose);
      expect(await c.read(vmLibraryProvider.future), isEmpty);
    });

    test(
      'a pool deleted mid-session drops out, not sinks the library',
      () async {
        File('${dir.path}/a.conf').writeAsStringSync('guest_os="linux"\n');
        final pool2 = Directory.systemTemp.createTempSync('qg-pool2-');
        addTearDown(() {
          if (pool2.existsSync()) pool2.deleteSync(recursive: true);
        });
        File('${pool2.path}/b.conf').writeAsStringSync('guest_os="linux"\n');
        prefs.store[prefExtraLibraryDirs] = jsonEncode([pool2.path]);
        backend.states = {
          p.join(dir.path, 'a'): {'name': 'a', 'state': 'stopped'},
          p.join(pool2.path, 'b'): {'name': 'b', 'state': 'stopped'},
        };
        final c = container();
        addTearDown(c.dispose);
        var vms = await c.read(vmLibraryProvider.future);
        expect(vms.map((v) => v.name), ['a', 'b']);

        // Removed externally after libraryPoolsProvider resolved — the
        // next scan must skip the dead dir, not error the whole library.
        pool2.deleteSync(recursive: true);
        c.invalidate(vmLibraryProvider);
        vms = await c
            .read(vmLibraryProvider.future)
            .timeout(const Duration(seconds: 5));
        expect(vms.map((v) => v.name), ['a']);
      },
    );

    test('one uninspectable VM does not sink the whole library', () async {
      // inspect() runs in a Future.wait batch — a single throwing
      // inspection (backend spawn failure, torn pid file) must not
      // reject the whole list, else every VM disappears.
      File('${dir.path}/a.conf').writeAsStringSync('guest_os="linux"\n');
      File('${dir.path}/bad.conf').writeAsStringSync('guest_os="linux"\n');
      backend = _FlakyInspectBackend(p.join(dir.path, 'bad'));
      backend.states = {
        p.join(dir.path, 'a'): {'name': 'a', 'state': 'stopped'},
      };
      final c = container();
      addTearDown(c.dispose);
      final vms = await c.read(vmLibraryProvider.future);
      expect(vms.map((v) => v.name), ['a']);
    });

    test('hostFreeSpaceProvider delegates to the probe', () async {
      host.free = 1234;
      final c = container();
      addTearDown(c.dispose);
      expect(await c.read(hostFreeSpaceProvider.future), 1234);
    });
  });

  group('AppFailure', () {
    test('fileWrite carries path, retryable and suggestion', () {
      final f = AppFailure.fileWrite('/x/vm.conf', 'io error');
      expect(f.kind, AppFailureKind.fileWrite);
      expect(f.code, 'CONF_WRITE_FAILED');
      expect(f.retryable, isTrue);
      expect(f.technical, contains('/x/vm.conf'));
      expect(f.suggestion, isNotEmpty);
    });

    test('externalModification and process factories', () {
      final e = AppFailure.externalModification('/x.conf');
      expect(e.kind, AppFailureKind.externalModification);
      final p = AppFailure.process(
        'QEMU_DIED',
        'vm died',
        exitCode: 1,
        stderr: 'boom',
        vm: 'v1',
        retryable: true,
      );
      expect(p.kind, AppFailureKind.processGone);
      expect(p.technical, 'boom');
      expect(p.exitCode, 1);
      expect(p.vm, 'v1');
    });

    test('cancelled keeps operation/vm context', () {
      final f = AppFailure.cancelled(operation: 'op9', vm: 'v7');
      expect(f.kind, AppFailureKind.cancelled);
      expect(f.operation, 'op9');
      expect(f.vm, 'v7');
    });

    test('summary and toReportLine expose the stable fields', () {
      const f = AppFailure(
        AppFailureKind.portBusy,
        'PORT_BUSY',
        'port taken',
        vm: 'v',
        operation: 'o',
        phase: 'launch',
        exitCode: 3,
        retryable: true,
        partialChanges: true,
      );
      expect(f.summary, 'PORT_BUSY: port taken');
      final line = f.toReportLine();
      for (final part in [
        'code=PORT_BUSY',
        'kind=portBusy',
        'vm=v',
        'operation=o',
        'phase=launch',
        'exit=3',
        'retryable=true',
        'partialChanges=true',
      ]) {
        expect(line, contains(part));
      }
      expect('$f', 'AppFailure(PORT_BUSY): port taken');
    });
  });
}

/// Delegates every backend call except inspectVirtualMachine, which
/// throws for [failOn] — simulates a spawn failure scoped to one VM.
class _FlakyInspectBackend extends FakeVirtualizationBackend {
  _FlakyInspectBackend(this.failOn);
  final String failOn;

  @override
  Future<VmInspection> inspectVirtualMachine(String vm) {
    if (vm == failOn) throw StateError('inspect blew up');
    return super.inspectVirtualMachine(vm);
  }
}
