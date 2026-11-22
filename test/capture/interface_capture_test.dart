@TestOn('vm')
@Tags(['capture'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_svg/svg.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/app/theme/app_theme.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/presentation/operating_system_selection.dart';
import 'package:quickgui/features/catalog/presentation/version_selection.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/presentation/activity_page.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/automation/presentation/automation_page.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/features/create/presentation/create_page.dart';
import 'package:quickgui/features/diagnostics/presentation/diagnostics_page.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/home/presentation/dashboard_page.dart';
import 'package:quickgui/features/catalog/infrastructure/os_icon_assets.dart';
import 'package:quickgui/features/machines/presentation/list/manager.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_snapshots_view.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/features/settings/presentation/settings_page.dart';
import 'package:quickgui/features/machines/application/ports/vm_config_store.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';
import 'package:quickgui/features/settings/domain/settings_state.dart';
import 'package:quickgui/features/settings/providers/settings_providers.dart';
import 'package:quickgui/features/settings/providers/update_check_providers.dart';
import 'package:quickgui/infrastructure/networking/quickgui_releases.dart';
import 'package:quickgui/infrastructure/networking/update_install.dart';

import '../support/fakes/fake_automation_backend.dart';
import '../support/fakes/fake_backend_preflight.dart';
import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_preferences_repository.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/harness/test_app.dart';

import 'package:quickgui/features/machines/application/ports/proc.dart';

/// Real fonts so text and icons render as in the app — every family declared
/// in FontManifest.json (Roboto via alchemist, MaterialIcons, package fonts).
Future<void> _loadAllFonts() async {
  final bundle = rootBundle;
  List<dynamic> manifest;
  try {
    manifest = json.decode(
      await bundle.loadString('FontManifest.json'),
    ) as List<dynamic>;
  } catch (_) {
    manifest = const [];
  }
  for (final e in manifest) {
    final entry = e as Map<String, dynamic>;
    var family = entry['family'] as String;
    if (family.startsWith('packages/alchemist/')) {
      family = family.substring('packages/alchemist/'.length);
    }
    final loader = FontLoader(family);
    for (final f in entry['fonts'] as List<dynamic>) {
      loader.addFont(
        bundle.load((f as Map<String, dynamic>)['asset'] as String),
      );
    }
    try {
      await loader.load();
    } catch (_) {
      // Asset unavailable in the test bundle — fall back below.
    }
  }
  // Explicit fallbacks: Roboto ships with alchemist, MaterialIcons with the
  // framework.
  for (final (family, assets) in [
    (
      'Roboto',
      [
        'Regular',
        'Medium',
        'Bold',
      ].map((w) => 'packages/alchemist/assets/fonts/Roboto/Roboto-$w.ttf'),
    ),
    // The .conf editor uses fontFamily 'monospace'; map it to Roboto so
    // captures show real text instead of missing-glyph boxes.
    (
      'monospace',
      ['Regular']
          .map((w) => 'packages/alchemist/assets/fonts/Roboto/Roboto-$w.ttf'),
    ),
    ('MaterialIcons', ['fonts/MaterialIcons-Regular.otf'].map((p) => p)),
  ]) {
    final loader = FontLoader(family);
    var added = false;
    for (final a in assets) {
      try {
        loader.addFont(bundle.load(a));
        added = true;
      } catch (_) {}
    }
    if (added) {
      try {
        await loader.load();
      } catch (_) {}
    }
  }
}

/// Fixed path so the rendered "machines directory" label is deterministic
/// and the goldens stay stable across runs. Recreated in setUpAll with
/// minimal valid .conf files so the Manager lists VMs (it scans
/// Directory.current pointed to by the workingDirectory pref).
/// QUICKGUI_CAPTURE_DIR relocates the sandbox on hosts where /tmp is
/// quota-constrained — regenerate goldens under the same override so
/// the rendered label stays consistent.
final Directory _vmDir = Directory(
  Platform.environment['QUICKGUI_CAPTURE_DIR'] ?? '/tmp/qg_capture_vms',
);

/// Bundled `icons/quickemu/*.svg` paths by OS code — populated in
/// setUpAll via [loadOsIcons] so captures paint the same per-OS icons
/// the shipped app does.
late final Map<String, String> _osIcons;

/// The Manager writes the workingDirectory pref into the process-global
/// Directory.current — restore it per test so a deleted dir never
/// cascades into later captures.
late final Directory _originalCwd;

/// Recreate the VM sandbox before EVERY test (not setUpAll): a mid-suite
/// failure must not leave a deleted Directory.current for the rest.
void _resetVmDir() {
  Directory.current = _originalCwd;
  if (_vmDir.existsSync()) _vmDir.deleteSync(recursive: true);
  _vmDir.createSync(recursive: true);
  for (final name in ['ubuntu-24.04', 'windows-11', 'debian-12']) {
    File('${_vmDir.path}/$name.conf').writeAsStringSync(
      'guest_os="linux"\n'
      'disk_img="$name/disk.qcow2"\n'
      'ram="4G"\n'
      'cpu_cores="2"\n'
      'disk_size="32G"\n'
      'boot="efi"\n'
      'display="spice"\n',
    );
    Directory('${_vmDir.path}/$name').createSync();
    // A disk file gives the details pane a real mtime ("Last used:
    // today") and a path the fake probe can report usage for.
    File('${_vmDir.path}/$name/disk.qcow2')
        .writeAsBytesSync(List.filled(128, 0));
  }
}

/// Fake catalogue entry used by both the OS-selection page and the
/// version-selection page.
final OperatingSystem _captureOs = OperatingSystem('Ubuntu', 'ubuntu')
  ..versions = [
    Version('24.04')..options.add(Option('desktop', 'qemu')),
    Version('25.04')..options.add(Option('desktop', 'qemu')),
    Version('25.10')..options.add(Option('desktop', 'qemu')),
  ];

/// Realistic multi-entry slice of the quickget catalogue (~950 upstream) —
/// enough rows for the OS-selection capture to exercise list density and
/// scrolling (VISTA-029 N-2). Icons resolve to the generic fallback so the
/// render stays deterministic (SVG assets would race FakeAsync).
final List<OperatingSystem> _captureOsList = [
  _captureOs
    ..description =
        'Debian-based Linux desktop — free, secure and easy to use.',
  OperatingSystem('Kubuntu', 'kubuntu'),
  OperatingSystem('Ubuntu MATE', 'ubuntu-mate'),
  OperatingSystem('Xubuntu', 'xubuntu'),
  // Versions on these three let the Create "Quick start" row render its
  // four one-tap cards instead of a lonely Ubuntu (VISTA-035).
  OperatingSystem('Debian', 'debian')
    ..versions = [Version('13')..options.add(Option('desktop', 'qemu'))],
  OperatingSystem('Fedora', 'fedora')
    ..versions = [Version('42')..options.add(Option('desktop', 'qemu'))],
  OperatingSystem('Linux Mint', 'linuxmint'),
  OperatingSystem('Arch Linux', 'archlinux'),
  OperatingSystem('openSUSE', 'opensuse'),
  OperatingSystem('Pop!_OS', 'popos'),
  OperatingSystem('Zorin OS', 'zorin'),
  OperatingSystem('NixOS', 'nixos'),
  OperatingSystem('Windows 11', 'windows')
    ..versions = [Version('11')..options.add(Option('desktop', 'qemu'))],
  OperatingSystem('FreeDOS', 'freedos'),
  // Icon-less entries exercise the OsIcon letter-avatar fallback —
  // one resolved through the -variant rule, one plain avatar.
  OperatingSystem('Windows Server', 'windows-server'),
  OperatingSystem('Qubes OS', 'qubes')
    ..description = 'Security-focused OS built on Xen isolation.',
];

/// Fixed machine library for dashboard captures — mirrors the three VMs
/// written into [_vmDir] by [_resetVmDir].
const _captureMachines = <LibraryMachine>[
  LibraryMachine(
    name: 'debian-12',
    confPath: '/vms/debian-12.conf',
    state: 'stopped',
    values: {'cpu_cores': '2', 'ram': '2G'},
  ),
  LibraryMachine(
    name: 'ubuntu-24.04',
    confPath: '/vms/ubuntu-24.04.conf',
    state: 'running',
    values: {'cpu_cores': '4', 'ram': '4G'},
    pid: 42424,
  ),
  LibraryMachine(
    name: 'windows-11',
    confPath: '/vms/windows-11.conf',
    state: 'stopped',
    values: {'cpu_cores': '8', 'ram': '8G'},
  ),
];

/// Synchronous [VmConfigStore]: `loadRaw`/`saveRaw` resolve on the
/// microtask queue so dialogs never wait on real file IO inside
/// `testWidgets`.
class _SyncVmConfigStore extends VmConfigFileStore {
  /// [dir] mirrors the app's baseDir injection — relative confs resolve
  /// inside the VM sandbox, not the ambient process cwd (QGUI-M-005).
  _SyncVmConfigStore(String dir) : _dir = dir, super(baseDir: () => dir);
  final String _dir;

  String _resolve(String confPath) =>
      p.isAbsolute(confPath) ? confPath : p.join(_dir, confPath);

  @override
  Future<String> loadRaw(String confPath) =>
      Future.value(File(_resolve(confPath)).readAsStringSync());

  @override
  Future<void> saveRaw(String confPath, String content) async =>
      File(_resolve(confPath)).writeAsStringSync(content);
}

Widget _app({
  required Widget home,
  required bool dark,
  bool backendAvailable = true,
  ProcResult? actionResult,
  Map<String, Map<String, dynamic>>? jsonResponses,
  FakeHostProbe? probe,
  String? runningVm,
}) => ProviderScope(
  overrides: [
    backendProvider.overrideWithValue(
      FakeVirtualizationBackend()
        ..available = backendAvailable
        ..vms = ['ubuntu-24.04', 'windows-11', 'debian-12']
        ..states = {
          ?runningVm: {
            'name': runningVm,
            'state': 'running',
            'pid': runningPid,
          },
        }
        ..capabilities = {
          'schemaVersion': 1,
          'applicationVersion': '4.9.9',
          'capabilities': {'snapshots': true, 'safeDeletePlan': false},
        }
        ..lastActionResult = actionResult
        ..jsonResponses.addAll(jsonResponses ?? const {}),
    ),
    hostProbeProvider.overrideWithValue(
      probe ??
          (FakeHostProbe()
            ..diskUsage = {
              // Keys are the absolute paths the details pane resolves
              // (`<workingDir>/<disk_img>`) since V-03 path resolution.
              for (final name in ['ubuntu-24.04', 'windows-11', 'debian-12'])
                '${_vmDir.path}/$name/disk.qcow2': 2 * 1024 * 1024 * 1024,
            }),
    ),
    backendPreflightProbeProvider.overrideWithValue(
      FakeBackendPreflightProbe(),
    ),
    osCatalogueProvider.overrideWithValue(Future.value(_captureOsList)),
    // Reads/writes the real .conf files on disk, but stays synchronous so
    // captures don't depend on real file IO completing under FakeAsync.
    vmConfigStoreProvider.overrideWithValue(_SyncVmConfigStore(_vmDir.path)),
    preferencesRepositoryProvider.overrideWithValue(
      FakePreferencesRepository()
        ..store['workingDirectory'] = _vmDir.path
        ..store['downloadHistory'] = <String>[
          'ubuntu-24.04 desktop — completed',
          'debian-12 netinst — completed',
        ],
    ),
    initialSettingsProvider.overrideWithValue(SettingsState(darkMode: dark)),
    // Pin the availability probe so the automation form renders
    // regardless of whether the capture host has quickprovision installed.
    automationAvailableProvider.overrideWith((ref) async => true),
    // Fake automation backend: the page's discoverRuns() calls
    // listRuns() per VM dir, which the real backend serves by spawning
    // `quickprovision list` — a real Process.start inside FakeAsync
    // leaves a pending timer and kills the capture.
    automationBackendProvider.overrideWithValue(FakeAutomationBackend()),
    // The dashboard lists machines via a real directory scan — pin a
    // fixed library so captures are host-independent.
    vmLibraryProvider.overrideWith((ref) async => _captureMachines),
    // Real bundled OS icons — the default provider is empty, which would
    // paint generic laptop placeholders the shipped app never shows.
    osIconsProvider.overrideWithValue(_osIcons),
    // Pinned release check — the default fetcher hits api.github.com for
    // real, so the updates dialog (and its golden) would depend on the
    // capture host's network. '99.0.0' is newer than any appVersion the
    // fixtures report, keeping the update-available branch deterministic.
    latestReleaseProvider.overrideWithValue(
      ({bool includePrerelease = false}) async => (
        version: '99.0.0',
        errorKind: null,
        errorDetail: null,
        notes: 'Capture fixture release notes.',
        assets: const <ReleaseAsset>[],
        prerelease: false,
      ),
    ),
    // Fixed install channel — detectInstallChannel() probes the host
    // (flatpak/AppImage/dpkg), which would change the dialog's action
    // label between capture machines.
    installChannelProvider.overrideWithValue(InstallChannel.portable),
    // Same FakeAsync constraint as the preflight probe — the manifest
    // asset never resolves inside the capture zone, and the report's
    // timeout guard would leave a pending Timer at teardown.
    capabilityManifestProvider.overrideWith((ref) async => null),
  ],
  // platform: linux — captures must match the shipped desktop app;
  // the default test platform (Android) paints mobile selection
  // handles/carets on focused fields that desktop builds never show.
  child: testApp(
    theme: (dark ? AppTheme.dark() : AppTheme.light()).copyWith(
      platform: TargetPlatform.linux,
    ),
    home: home,
  ),
);

Future<void> _capture(
  WidgetTester t,
  Widget widget,
  String name, {
  Future<void> Function(WidgetTester t)? interact,
  String? runningVm,
  Size? size,
  double? textScale,
}) async {
  t.view.physicalSize = size ?? windowSize;
  t.view.devicePixelRatio = 1.0;
  addTearDown(t.view.reset);
  if (textScale != null) {
    t.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
  }
  if (runningVm != null) {
    // The Manager marks a VM active when <vm>/<vm>.pid contains a pid the
    // HostProbe reports alive. A synthetic pid + the injected FakeHostProbe
    // keeps the fixture host-independent (no real `sleep` process needed).
    File('${_vmDir.path}/$runningVm/$runningVm.pid')
        .writeAsStringSync('$runningPid');
    File('${_vmDir.path}/$runningVm/$runningVm.ports')
        .writeAsStringSync('ssh,2222\nspice,5930\n');
  }
  await t.pumpWidget(widget);
  // Fixed pump budget (not pumpAndSettle): the Manager's periodic 5s
  // refresh timer would keep scheduling frames and stall the settle.
  // ~2.5s is enough for the prefs -> _getVms -> setState chain, since
  // the VM directory scan is synchronous (listSync).
  for (var i = 0; i < 12; i++) {
    await t.pump(const Duration(milliseconds: 200));
  }
  if (interact != null) {
    await interact(t);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }
  // Transient snackbars (first-run hint, batch results) live ~4s — past
  // the pump budget — and would poison the pixel comparison. Clear any
  // pending one so every capture is a stable, snackbar-free frame.
  if (find.byType(ScaffoldMessenger).evaluate().isNotEmpty) {
    t
        .state<ScaffoldMessengerState>(find.byType(ScaffoldMessenger).first)
        .clearSnackBars();
    // The dismiss animation must fully settle — a half-hidden bar still
    // diffs against the golden.
    for (
      var i = 0;
      i < 15 && find.byType(SnackBar).evaluate().isNotEmpty;
      i++
    ) {
      await t.pump(const Duration(milliseconds: 200));
    }
  }
  // FakeAsync pumps never let real image decoders (Image.asset in Logo)
  // finish — precache the asset on a real-async window so the logo renders
  // deterministically instead of flaking between captures (VISTA-027).
  await t.runAsync(() async {
    await precacheImage(
      const AssetImage('assets/images/logo_pink.png'),
      t.element(find.byType(MaterialApp)),
    );
    // Same trick for the OS SVG icons: flutter_svg caches decoded
    // PictureInfo by cacheKey, so warming the cache here lets the
    // FakeAsync-time paint hit synchronously instead of falling back.
    for (final path in _osIcons.values) {
      final loader = SvgAssetLoader(path, assetBundle: rootBundle);
      await svg.cache.putIfAbsent(
        loader.cacheKey(null),
        () => loader.loadBytes(null),
      );
    }
  });
  await t.pump();
  // matchesGoldenFile rasterizes the whole window via captureImage; run with
  // --update-goldens so the PNG is written next to this file under out/.
  await expectLater(
    find.byType(MaterialApp),
    matchesGoldenFile('out/$name.png'),
  );
}

const windowSize = Size(1200, 800);

/// Synthetic pid the FakeHostProbe reports as alive for "running VM"
/// captures — keeps the fixture free of real process dependencies.
const runningPid = 42424;

void main() {
  setUpAll(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(
          const MethodChannel('window_manager'),
          (call) async => null,
        );
    _originalCwd = Directory.current;
    await _loadAllFonts();
    await TestLocalizationsDelegate.preload();
    // Real bundled icon paths; the SVG bytes are precached per-capture in
    // a real-async window so FakeAsync pumps paint the vector, not the
    // generic fallback (same race the logo precache solves, VISTA-027).
    _osIcons = await loadOsIcons();
    // The snapshot tag hint embeds today's date — pin it or the
    // golden drifts daily (same class of fix as the 'Last run'
    // instant below).
    VmSnapshotsView.todayOverride = () => DateTime(2026, 11, 3);
  });

  tearDownAll(() {
    VmSnapshotsView.todayOverride = null;
  });

  setUp(_resetVmDir);

  final pages = <String, Widget>{
    '02_machines_manager': const Manager(),
    '01_dashboard': const DashboardPage(),
    '03_create': const CreatePage(),
    '04_diagnostics': const DiagnosticsPage(),
    '05_os_selection': const OperatingSystemSelection(),
    '06_version_selection': VersionSelection(operatingSystem: _captureOs),
    '07_automation': const AutomationPage(),
    '10_settings': const SettingsPage(),
    '11_activity': const ActivityPage(),
  };

  /// Pages that need state seeded before the frame — same `interact`
  /// hook the dialog captures use, minus the menu navigation.
  final pageActions = <String, Future<void> Function(WidgetTester t)>{
    // A completed automation run in the history makes the "Last run"
    // card visible instead of the page's former dead space (VISTA-035).
    '07_automation': (t) async {
      final container = ProviderScope.containerOf(
        t.element(find.byType(AutomationPage)),
      );
      final op = container
          .read(activityProvider.notifier)
          .start(OperationKind.automation, 'ubuntu-24.04');
      container
          .read(activityProvider.notifier)
          .update(
            op,
            const OperationState.succeeded(null),
            // Fixed instant — the 'Last run' card renders the wall
            // clock otherwise and the golden drifts every run.
            at: DateTime(2026, 11, 3, 9, 15),
          );
      await t.pump();
    },
  };

  /// Opens the VM row popup, scrolls the item into view (the menu is taller
  /// than the viewport) and taps it. The resulting dialog reads the .conf
  /// with real file IO, so a real event-loop window follows the tap.
  Future<void> Function(WidgetTester t) menuItem(String label) => (t) async {
    await t.tap(find.byIcon(Icons.more_vert).first);
    for (var i = 0; i < 6; i++) {
      await t.pump(const Duration(milliseconds: 200));
    }
    // The VmActionsMenu renders rows as MenuItemButton inside a
    // MenuAnchor — and the details pane repeats labels such as
    // 'Snapshots' and 'Display viewer' in non-interactive rows, so the
    // finder must be scoped to the menu's own buttons.
    var menuItems = find.descendant(
      of: find.byType(MenuItemButton),
      matching: find.text(label),
    );
    // Rarely-used entries live one level down in cascading
    // SubmenuButtons — open each until the target appears.
    for (final sub in find.byType(SubmenuButton).evaluate().toList()) {
      if (menuItems.evaluate().isNotEmpty) break;
      await t.tap(find.byWidget(sub.widget));
      await t.pumpAndSettle();
      menuItems = find.descendant(
        of: find.byType(MenuItemButton),
        matching: find.text(label),
      );
    }
    final item = menuItems.last;
    // Rows near the menu's clip edge count as laid-out but their centre
    // is not hittable — centre the target inside its own panel's
    // viewport (root menu or the open submenu).
    final scrollable = find
        .ancestor(of: item, matching: find.byType(Scrollable))
        .first;
    final state = t.state<ScrollableState>(scrollable);
    final itemRect = t.getRect(item);
    final scrollRect = t.getRect(scrollable);
    state.position.jumpTo(
      state.position.pixels + itemRect.center.dy - scrollRect.center.dy,
    );
    await t.pumpAndSettle();
    await t.tap(item);
    // The popup closes via a Future chain (onSelected -> _editVmConfValues
    // -> File.readAsLines, whose open/read/close steps each need a real
    // event-loop turn followed by a fake-microtask flush).
    for (
      var i = 0;
      i < 12 && find.byType(AlertDialog).evaluate().isEmpty;
      i++
    ) {
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 200)),
      );
      await t.pump();
      await t.pump();
    }
  };

  /// Settings tiles below the fold aren't laid out yet — jump the list
  /// to the bottom first so the About section builds its children.
  Future<void> Function(WidgetTester t) settingsItem(String label) =>
      (t) async {
        // The page has two Scrollables (the ListView and the search
        // TextField inside it); the list's is the ancestor → .first.
        final scrollable = find.byType(Scrollable).first;
        t
            .state<ScrollableState>(scrollable)
            .position
            .jumpTo(
              t.state<ScrollableState>(scrollable).position.maxScrollExtent,
            );
        for (var i = 0; i < 6; i++) {
          await t.pump(const Duration(milliseconds: 200));
        }
        await t.tap(find.text(label).last);
      };

  /// Interactions run after the page settles; each produces one capture of
  /// the resulting menu/dialog, so the whole VM-actions surface is covered.
  final interactions = <String, Future<void> Function(WidgetTester t)>{
    '07_vm_menu': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
    },
    '08_vm_config_dialog': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // 'Edit configuration' cascades under Advanced ▸.
      await t.tap(find.widgetWithText(SubmenuButton, 'Advanced'));
      await t.pumpAndSettle();
      await t.tap(find.text('Edit configuration').last);
      // Mount the dialog so loadRaw() starts, then give the real file IO
      // a real event-loop window to complete.
      await t.pump(const Duration(milliseconds: 100));
      await t.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 300)),
      );
    },
    '09_vm_delete_confirm': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      // 'Delete' is the last item — below the popup's viewport, so scroll
      // the menu before tapping. `.last` picks the menu item (overlay,
      // built later) over the details pane's own Delete button.
      final item = find.text('Delete').last;
      await t.scrollUntilVisible(
        item,
        -250,
        scrollable: find.byType(Scrollable).last,
      );
      await t.tap(item);
    },
    // Conf-value dialogs read the .conf with real file IO before showing,
    // so they need a real event-loop window after the tap.
    '12_vm_snapshots': menuItem('Snapshots'),
    '13_vm_resources': menuItem('Resources'),
    '14_vm_boot_network': menuItem('Boot & network'),
    '15_vm_devices': menuItem('Devices'),
    '16_check_updates': (t) async {
      await settingsItem('Check for updates')(t);
      // fetchLatestQuickguiRelease hits the network (real IO) — a real
      // window lets the reply (or the offline error path) resolve.
      await t.runAsync(() => Future<void>.delayed(const Duration(seconds: 2)));
    },
    '17_system_diagnostics': settingsItem('Quickemu report'),
    '18_vm_menu_running': (t) async {
      await t.tap(find.byIcon(Icons.more_vert).first);
    },
    '19_vm_stop_confirm': (t) async {
      await t.tap(find.byIcon(Icons.stop_circle).first);
    },
    '20_vm_process_output': menuItem('Check VM'),
    // RESIZE-03: grow past the fake host's 50 GiB free space so the
    // "free after resize" warning margin renders in the capture.
    '21_vm_resize': (t) async {
      await menuItem('Resize disk')(t);
      await t.enterText(find.byType(TextFormField).last, '90');
      await t.pump();
    },
    '22_vm_clone': menuItem('Clone'),
    '23_vm_settings_all': menuItem('All settings'),
    '24_vm_shared_folder': menuItem('Shared folder'),
    '25_vm_display_viewer': menuItem('Display viewer'),
    // MACH-03: one VM running (status glyph + pause/stop) while another
    // carries an in-flight clone (spinner + locked lifecycle actions).
    '26_vm_row_busy': (t) async {
      ProviderScope.containerOf(t.element(find.byType(Manager)))
          .read(activityProvider.notifier)
          .start(OperationKind.clone, 'ubuntu-24.04');
      await t.pump();
    },
  };

  final interactionHosts = <String, Widget>{
    '07_vm_menu': const Manager(),
    '08_vm_config_dialog': const Manager(),
    '09_vm_delete_confirm': const Manager(),
    '12_vm_snapshots': const Manager(),
    '13_vm_resources': const Manager(),
    '14_vm_boot_network': const Manager(),
    '15_vm_devices': const Manager(),
    '16_check_updates': const SettingsPage(),
    '17_system_diagnostics': const SettingsPage(),
    '18_vm_menu_running': const Manager(),
    '19_vm_stop_confirm': const Manager(),
    '20_vm_process_output': const Manager(),
    '21_vm_resize': const Manager(),
    '22_vm_clone': const Manager(),
    '23_vm_settings_all': const Manager(),
    '24_vm_shared_folder': const Manager(),
    '25_vm_display_viewer': const Manager(),
    '26_vm_row_busy': const Manager(),
  };

  // Surfaces that only exist when a VM is running: the pid/ports files are
  // written before pumpWidget so the first _getVms scan marks it active.
  final interactionRunningVms = <String, String>{
    '18_vm_menu_running': 'debian-12',
    '19_vm_stop_confirm': 'debian-12',
    '26_vm_row_busy': 'debian-12',
  };

  // The Settings(all) dialog stacks 16 fields in a fixed Column — it needs
  // ~1100px of height to lay out fully (a real overflow bug at 800px).
  final interactionSizes = <String, Size>{
    '23_vm_settings_all': const Size(1200, 1300),
  };

  // Sample quickreport output so the System diagnostics dialog captures a
  // representative body instead of the fake backend's empty result.
  final interactionActionResults = <String, ProcResult>{
    '17_system_diagnostics': const ProcResult(0, '''
Quickemu 4.9.9
Quickget 4.9.9
QEMU 10.1.0
Host: Ubuntu 26.04.1 LTS (kernel 7.0.0-38-generic)
CPU: 8 cores, KVM available
spicy 0.42 — found
ssh-keygen — found
chunkcheck — found
All checks passed.
''', ''),
    '20_vm_process_output': const ProcResult(0, '''
quickemu --vm debian-12.conf --status debian-12
- guest_os=linux
- disk_img=debian-12/disk.qcow2 (64G)
- RAM: 4G, CPU cores: 4
- Boot: efi, Network: nat
- Display: spice (port 5930)
- SSH port: 2222
VM is stopped.
''', ''),
  };

  // Structured-contract replies for interactions whose action flows
  // through runVmJson — 'Check VM' sends the `doctor` command and the
  // output dialog projects `data.reply` as its body.
  final interactionJsonResponses = <String, Map<String, Map<String, dynamic>>>{
    '20_vm_process_output': {
      'doctor': {
        'reply': '''
quickemu --vm debian-12.conf --status debian-12
- guest_os=linux
- disk_img=debian-12/disk.qcow2 (64G)
- RAM: 4G, CPU cores: 4
- Boot: efi, Network: nat
- Display: spice (port 5930)
- SSH port: 2222
VM is stopped.
''',
      },
    },
  };

  for (final dark in [false, true]) {
    final theme = dark ? 'dark' : 'light';
    for (final e in pages.entries) {
      testWidgets('${e.key} ($theme)', (t) async {
        await _capture(
          t,
          _app(home: e.value, dark: dark),
          '${e.key}_$theme',
          interact: pageActions[e.key],
        );
      });
    }
    for (final e in interactions.entries) {
      testWidgets('${e.key} ($theme)', (t) async {
        await _capture(
          t,
          _app(
            home: interactionHosts[e.key]!,
            dark: dark,
            actionResult: interactionActionResults[e.key],
            jsonResponses: interactionJsonResponses[e.key],
            probe: interactionRunningVms.containsKey(e.key)
                ? (FakeHostProbe()
                    ..tools.add('spicy')
                    ..terminal = 'xterm'
                    ..alivePids = {runningPid})
                : null,
            runningVm: interactionRunningVms[e.key],
          ),
          '${e.key}_$theme',
          interact: e.value,
          runningVm: interactionRunningVms[e.key],
          size: interactionSizes[e.key],
        );
      });
    }
  }

  // QGUI-X-001 robustness pass: every page is additionally captured at
  // the minimum supported window (1024x600, both themes) and at 200 %
  // text scale — the two conditions that most often reveal overflow.
  for (final dark in [false, true]) {
    final theme = dark ? 'dark' : 'light';
    for (final e in pages.entries) {
      testWidgets('${e.key}_1024x600 ($theme)', (t) async {
        await _capture(
          t,
          _app(home: e.value, dark: dark),
          '${e.key}_1024x600_$theme',
          size: const Size(1024, 600),
        );
      });
    }
  }
  for (final e in pages.entries) {
    testWidgets('${e.key}_text200 (light)', (t) async {
      await _capture(
        t,
        _app(home: e.value, dark: false),
        '${e.key}_text200_light',
        textScale: 2.0,
      );
    });
  }
}
