import 'dart:async';
import 'dart:convert';
import 'dart:core';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:file_picker/file_picker.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/backend_link.dart';
import 'package:quickgui/features/machines/domain/usb_device_classify.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:go_router/go_router.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_actions_menu.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/features/machines/providers/guest_scheduler.dart';
import 'package:quickgui/features/machines/providers/vm_idle_watcher.dart';
import 'package:quickgui/features/machines/providers/vm_thumbnail_providers.dart';
import 'package:quickgui/features/machines/providers/vm_tags_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:path/path.dart' as path;
import 'package:quickgui/shared/dialogs/confirm_dialog.dart';
import 'package:quickgui/shared/dialogs/message_dialog.dart';
import 'package:quickgui/shared/dialogs/plain_text_dialog.dart';
import 'package:quickgui/shared/widgets/dispose_on_unmount.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/features/notifications/providers/notification_providers.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';
import 'package:quickgui/shared/providers/secret_store_provider.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/shared/components/molecules/animated_frames.dart';
import 'package:quickgui/shared/components/molecules/empty_state.dart';
import 'package:quickgui/shared/components/molecules/copy_chip.dart';
import 'package:quickgui/shared/components/molecules/dense_checkbox_tile.dart';
import 'package:quickgui/shared/components/molecules/responsive_action.dart';
import 'package:quickgui/shared/layout/app_breakpoints.dart';
import 'package:quickgui/features/diagnostics/application/ports/host_probe.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/presentation/details/vm_console_page.dart';
import 'package:quickgui/features/machines/presentation/details/vm_serial_console.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_security_view.dart';
import 'package:quickgui/features/machines/presentation/shared/new_vm_tag.dart';
import 'package:quickgui/features/machines/presentation/shared/process_output_dialog.dart';
import 'package:quickgui/features/machines/presentation/shared/ssh_connect_dialog.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_snapshots_view.dart';
import 'package:quickgui/features/machines/presentation/shared/vom_probe_badge.dart';
import 'package:version/version.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/features/catalog/presentation/catalog_labels.dart';
import 'package:quickgui/features/catalog/presentation/os_icon.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/application/conf_sync.dart';
import 'package:quickgui/features/machines/application/delete_vm.dart';
import 'package:quickgui/features/machines/application/structured_action.dart';
import 'package:quickgui/features/machines/application/structured_or_legacy.dart';
import 'package:quickgui/features/machines/application/inspect_vm.dart';
import 'package:quickgui/features/machines/application/list_vms.dart';
import 'package:quickgui/features/machines/application/start_vm.dart';
import 'package:quickgui/features/machines/application/stop_vm.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/machines/domain/vminfo.dart';
import 'package:quickgui/features/machines/domain/vm_lock.dart';
import 'package:quickgui/features/machines/domain/vm_grouping.dart';
import 'package:quickgui/features/machines/domain/vm_profile.dart';
import 'package:quickgui/features/machines/presentation/details/vm_config_editor.dart';
import 'package:quickgui/features/machines/presentation/details/vm_details_pane.dart';
import 'package:quickgui/features/machines/presentation/details/vm_settings_page.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/presentation/activity_page.dart';
import 'package:quickgui/features/activity/presentation/operation_tile.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/shared/dialogs/conf_conflict.dart';
import 'package:quickgui/shared/dialogs/pin_dialog.dart';
import 'package:quickgui/shared/dialogs/validated_text_dialog.dart';
import 'package:quickgui/shared/forms/path_picker_field.dart';
import 'package:quickgui/shared/forms/dir_list_editor.dart';
import 'package:quickgui/shared/forms/shared_dirs_editor.dart';
import 'package:quickgui/shared/forms/size_field.dart';
import 'package:quickgui/shared/forms/viewer_selector.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/shared/widgets/disabled_reason.dart';
import 'package:quickgui/shared/widgets/field_help.dart';
import 'package:quickgui/shared/widgets/scroll_dialog.dart';
import 'package:quickgui/features/machines/domain/guest_df.dart';
import 'package:quickgui/features/machines/domain/guest_free.dart';
import 'package:quickgui/features/machines/domain/guest_loadavg.dart';
import 'package:quickgui/features/machines/domain/guest_ps.dart';
import 'package:quickgui/features/machines/domain/guest_offline.dart';
import 'package:quickgui/features/machines/domain/guest_windows.dart';
import 'package:quickgui/features/machines/domain/library_pool.dart';
import 'package:quickgui/features/machines/domain/vm_config_value.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';
import 'package:quickgui/features/machines/domain/forms/vm_inputs.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_input_messages.dart';
import 'package:quickgui/shared/components/molecules/filter_search_field.dart';
import 'package:quickgui/shared/components/molecules/notice_banner.dart';
import 'package:quickgui/shared/widgets/vm_state_label.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/widgets/labeled_icon.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';
import 'package:quickgui/shared/components/atoms/destructive_button.dart';
import 'package:quickgui/shared/components/molecules/dense_menu_item.dart';

/// VM manager page.

part 'manager_actions.dart';
part 'manager_actions_conf.dart';
part 'manager_actions_output.dart';
part 'manager_clone_dialog.dart';
part 'manager_clone.dart';
part 'manager_chrome.dart';
part 'manager_dialogs.dart';
part 'manager_dialogs_guest.dart';
part 'manager_guest_reports.dart';
part 'manager_guest_files_dialog.dart';
part 'manager_offline_disk_dialog.dart';
part 'manager_dialogs_ops.dart';
part 'manager_disk.dart';
part 'manager_disk_dialog.dart';
part 'manager_lifecycle.dart';
part 'manager_list.dart';
part 'manager_lock.dart';
part 'manager_multi.dart';
part 'manager_multi_dialogs.dart';
part 'manager_rows.dart';
part 'manager_rows_grid.dart';
part 'manager_rows_connect.dart';
part 'manager_vm_menu.dart';
part 'manager_vm_menu_items.dart';
part 'manager_vm_menu_extras.dart';
part 'manager_vm_menu_actions.dart';

/// Displays a list of available VMs, running state and connection info,
/// with buttons to start and stop VMs.
class Manager extends ConsumerStatefulWidget {
  const Manager({super.key, this.initialStatus});

  /// Optional initial status filter (`?status=running` deep-link from
  /// the dashboard metrics). Unknown values fall back to 'all'.
  final String? initialStatus;

  @override
  ConsumerState<Manager> createState() => _ManagerState();
}

class _ManagerState extends ConsumerState<Manager> with WidgetsBindingObserver {
  VirtualizationBackend get _backend => ref.read(trackedBackendProvider);
  HostProbe get _probe => ref.read(hostProbeProvider);
  PreferencesRepository get _prefs => ref.read(preferencesRepositoryProvider);

  List<String> _currentVms = [];
  String _vmFilter = '';
  Timer? _searchDebounce;
  final _searchFocus = FocusNode(debugLabel: 'vm-search');
  String _vmSort = 'name';
  String _statusFilter = 'all';
  String? _tagFilter;
  bool _selectionMode = false;
  bool _batchBusy = false;

  /// S-10.4: VM currently being dragged — drives the "drop to
  /// ungroup" zone's visibility.
  String? _draggingVm;

  /// ORG-06: library presentation — 0 list, 1 cards, 2 grid.
  int _viewMode = 0;
  bool get _cards => _viewMode == 1;
  final Set<String> _selection = {};
  final Set<String> _collapsedGroups = {};
  // SEC-04: app-level PIN-locked VMs (hash lives in prefs, not .conf).
  final Set<String> _lockedVms = {};

  /// Persists group collapse state (S-10.2.9) — JSON list under a pref key.
  void _saveCollapsedGroups() {
    unawaited(
      ref
          .read(preferencesRepositoryProvider)
          .set(prefCollapsedGroups, jsonEncode(_collapsedGroups.toList()))
          // Best-effort persist — a prefs write failure must not
          // escape the zone via the unawaited call.
          .catchError((_) {}),
    );
  }

  Future<void> _loadCollapsedGroups() async {
    final String? raw;
    try {
      raw = await ref
          .read(preferencesRepositoryProvider)
          .getAs<String>(prefCollapsedGroups);
    } catch (_) {
      return; // prefs read failed — start with defaults
    }
    if (raw == null || !mounted) return;
    try {
      final list = (jsonDecode(raw) as List).map((e) => '$e');
      setState(() => _collapsedGroups.addAll(list));
    } catch (_) {
      /* corrupt pref → start fresh */
    }
  }

  /// Batch start/stop over a group's VMs (S-10.3): only touches VMs
  /// in a compatible state and lets each op journal independently.
  Future<void> _runGroupAction(List<String> vms, String action) async {
    for (final vm in vms) {
      if (!mounted) return;
      final active = _activeVms.containsKey(vm);
      if (action == 'start' && !active) {
        await _startVm(vm);
        // ref reads below need a live widget — the start may have
        // outlived the page.
        if (!mounted) return;
        // LIFE-02: ordered group startup — a VM's conf key
        // group_delay="N" waits N seconds before the next start so
        // services (db → app → proxy) come up in sequence.
        if (vms.last != vm) {
          final delay =
              int.tryParse(
                ref
                        .read(vmConfigStoreProvider)
                        .read(_confOf(vm), 'group_delay') ??
                    '',
              ) ??
              0;
          if (delay > 0) await Future<void>.delayed(Duration(seconds: delay));
        }
      } else if (action == 'stop' && active) {
        await _stopVm(vm);
      } else if (action == 'pause' && _vmStates[vm] == 'running') {
        await _pauseResumeVm(vm);
      } else if (action == 'resume' && _vmStates[vm] == 'paused') {
        await _pauseResumeVm(vm);
      }
    }
  }

  DateTime? _refreshedAt;
  DateTime? _lastScheduleTick;

  /// ACT-002: backend connectivity observed by the refresh loop —
  /// drives the disconnect/stale banner so a dead backend never
  /// degrades silently into pid-file guesses.
  BackendLinkState _backendLink = BackendLinkState.unknown;
  String? _refreshError;

  /// LIFE-06: `_template` tag marks a gold image — it renders a chip
  /// and unlocks "New VM from template" in the menu.
  bool _isTemplate(String vm) =>
      (ref.watch(vmTagsProvider)[vm] ?? const <String>[]).contains('_template');

  /// LIFE-03: hands the running set (vm → conf) to the idle watcher;
  /// the configured threshold comes from preferences (0 = off).
  Future<void> _tickIdleWatcher() async {
    try {
      final mins = await _prefs.getAs<int>(prefIdlePauseMinutes) ?? 0;
      if (!mounted || mins < 1) return;
      await ref.read(vmIdleWatcherProvider.notifier).tick({
        for (final vm in _activeVms.keys) vm: _confOf(vm),
      }, mins);
    } catch (_) {
      // Idle-pause is best-effort — a prefs/watcher failure must not
      // escape the zone via the unawaited periodic call.
    }
  }

  /// Reconstructed CLI of the last `_runVmOp` call — surfaced as a
  /// copyable chip in the output dialog (QGUI-OUTPUT-003).
  String? lastVmCommandLine;

  Map<String, String> _vmConfFiles = {};
  Map<String, VmInfo> _activeVms = {};
  Map<String, String> _vmStates = {};
  String? _selectedVm;
  // Conf values for the details pane, cached in _getVms so no file IO
  // happens inside build().
  final Map<String, Map<String, String?>> _vmDetails = {};
  static const _detailKeys = [
    'guest_os',
    'ram',
    'cpu_cores',
    'disk_size',
    'boot',
    'network',
    'display',
    'viewer',
    'catalog_tags',
  ];
  bool _spicy = false;
  bool _hasKvm = true;
  BackendCapabilities? _backendCaps;

  /// Feature-flag from `--capabilities` — a missing backend or an
  /// absent key means "assume supported" (legacy behaviour), an
  /// explicit `false` hides the action.
  bool _cap(String name) =>
      _backendCaps?.capabilities is! Map ||
      _backendCaps!.capabilities[name] != false;
  final List<String> _sshVms = [];
  String? _terminalEmulator;
  Timer? refreshTimer;
  List<String> _newVmNames = <String>[];

  @override
  void initState() {
    super.initState();
    unawaited(_loadCollapsedGroups());
    final initial = widget.initialStatus;
    if (initial != null &&
        const {
          'all',
          'running',
          'stopped',
          'paused',
          'stale',
          'favorite',
          'new',
        }.contains(initial)) {
      _statusFilter = initial;
    }
    _getTerminalEmulator();
    _detectSpice();
    _setNewVmName();

    _prefs
        .getAs<String>(prefWorkingDirectory)
        .then((pref) async {
          if (!mounted) return;
          final workingDir = ref.read(workingDirectoryProvider);
          final writable = await _probe.canWriteToDirectory(workingDir);
          if (!mounted) return;
          setState(() {
            if (pref != null && Directory(pref).existsSync()) {
              ref.read(workingDirectoryProvider.notifier).apply(pref);
            } else if (!writable) {
              ref
                  .read(workingDirectoryProvider.notifier)
                  .apply(_probe.fallbackWorkingDirectory);
            }
          });
          Future.delayed(
            Duration.zero,
            _getVms,
          ); // Reload VM list when we enter the page.
        })
        // Prefs/probe failures on this fire-and-forget path must not
        // escape the zone.
        .onError((Object? e, StackTrace st) {});
    refreshTimer = Timer.periodic(const Duration(seconds: 5), (Timer t) {
      _getVms();
    }); // Reload VM list every 5 seconds.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    refreshTimer?.cancel();
    _searchDebounce?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Pause the periodic VM scan while the window is not visible.
    if (!mounted) return;
    if (state == AppLifecycleState.resumed) {
      _getVms();
      refreshTimer ??= Timer.periodic(const Duration(seconds: 5), (Timer t) {
        _getVms();
      });
    } else {
      refreshTimer?.cancel();
      refreshTimer = null;
    }
  }

  /// ONB-01: show the guided checklist once — only when the library
  /// is actually empty, so real installs and tests with VMs skip it.
  Future<void> _maybeOnboard() async {
    try {
      await _maybeOnboardUnsafe();
    } catch (_) {
      // First-run onboarding is best-effort — prefs/backend/dialog
      // failures must not escape the zone via the unawaited call.
    }
  }

  Future<void> _maybeOnboardUnsafe() async {
    final seen = await _prefs.getAs<bool>(prefOnboardingDone);
    if (seen == true || !mounted || _currentVms.isNotEmpty) return;
    // The conf scan can miss VMs the backend still knows about (conf
    // outside the working dir) — don't onboard over a real library.
    final known = await ListVms(_backend)();
    if (!mounted) return;
    if (known case Ok(:final value) when value.isNotEmpty) return;
    _prefs.set(prefOnboardingDone, true);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Welcome to Quickgui')),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _onboardStep(
                context,
                '1',
                context.t('Pick where machines live'),
                context.t(
                  'Set the working directory — VMs, disks and ISOs all go there.',
                ),
              ),
              _onboardStep(
                context,
                '2',
                context.t('Create or download a machine'),
                context.t(
                  'Use Create to fetch any of ~950 OS images with sensible defaults.',
                ),
              ),
              _onboardStep(
                context,
                '3',
                context.t('Open its console'),
                context.t(
                  'VNC is built in; SPICE viewers are detected automatically.',
                ),
              ),
              _onboardStep(
                context,
                '4',
                context.t('Protect it'),
                context.t(
                  'Snapshots, verified backups and a restorable trash live in the VM menu.',
                ),
              ),
              _onboardStep(
                context,
                '5',
                context.t('Automate installs'),
                context.t(
                  'The Automation page installs, provisions and verifies machines hands-free — credentials stay in your keyring.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              context.go('/automation');
            },
            child: Text(context.t('Open Automation')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.t('Get started')),
          ),
        ],
      ),
    );
  }

  Future<void> _setNewVmName() async {
    try {
      _newVmNames =
          await _prefs.getAs<List<String>>(prefNewlyInstalledVms) ?? <String>[];
      // Delete prefNewlyInstalledVms to only display once
      await _prefs.set(prefNewlyInstalledVms, <String>[]);
    } catch (_) {
      // Startup probe — a prefs failure must not escape the zone.
    }
  }

  Future<void> _getTerminalEmulator() async {
    try {
      final terminal = await _probe.terminalEmulator();
      if (terminal != null && mounted) {
        setState(() {
          _terminalEmulator = terminal;
        });
      }
    } catch (_) {
      // Probe failure — the emulator field stays null and SSH connect
      // keeps its disabled state instead of an unhandled async error.
    }
  }

  Future<void> _detectSpice() async {
    try {
      final spicy = await _probe.hasTool('spicy');
      final kvm = await _probe.hasKvm();
      if (!mounted) return;
      setState(() {
        _spicy = spicy;
        _hasKvm = kvm;
      });
    } catch (_) {
      // Probe failure — display defaults stay, no unhandled async error.
    }
  }

  /// Edits one or more `key="value"` entries of a VM .conf file.
  VmInfo _parseVmInfo(String name) {
    final VmInfo info = VmInfo();
    final File portsFile = File(path.join(_vmDir(name), '$name.ports'));
    if (portsFile.existsSync()) {
      final List<String> lines = portsFile.readAsLinesSync();
      for (final line in lines) {
        final List<String> parts = line.split(',');
        // .ports is external content — a comma-less line must not
        // crash on parts[1], a trailing empty field is no value, and
        // fields may carry padding ('spice, 5900').
        if (parts.length < 2 || parts[1].trim().isEmpty) {
          continue;
        }
        switch (parts[0].trim()) {
          case 'ssh':
            info.sshPort = parts[1].trim();
          case 'spice':
            info.spicePort = parts[1].trim();
          default:
            info.other.add(parts.sublist(1).join(','));
        }
      }
    }
    return info;
  }

  /// Re-entrancy guard for the 5s poll: under host memory pressure a
  /// single refresh can outlive the interval, and overlapping refreshes
  /// pile up subprocess spawns that make the pressure worse — skip the
  /// tick instead of stacking.
  bool _getVmsInFlight = false;

  /// Refresh generations: each `_getVmsBody` run is one generation; the
  /// stale-banner nudge may fire once per generation — a hung refresh
  /// must not rebuild the page on every 5s tick.
  int _refreshGeneration = 0;
  int _nudgedGeneration = -1;

  void _getVms() async {
    // QG-005: a defunct element must never enter the refresh path —
    // `Future.delayed` bootstrap ticks and lifecycle resumes can still
    // arrive during teardown, and neither `setState` nor a resurrected
    // timer is safe there.
    if (!mounted) return;
    if (_getVmsInFlight) {
      // ACT-002: a latched refresh means the data is going stale — but
      // skipping without a rebuild would keep the banner from ever
      // appearing (build() only re-runs on dirty widgets). Nudge one
      // rebuild per in-flight generation once past the stale threshold;
      // before that, skipping stays free.
      final ref = _refreshedAt;
      if (ref != null &&
          _refreshError == null &&
          _nudgedGeneration != _refreshGeneration &&
          clock.now().difference(ref) > managerStaleThreshold) {
        _nudgedGeneration = _refreshGeneration;
        setState(() {});
      }
      return;
    }
    _getVmsInFlight = true;
    _refreshGeneration++;
    try {
      await _getVmsBody();
    } catch (e) {
      // ACT-002: a throwing refresh must not freeze the list — keep
      // the last good data and surface the failure in the banner.
      if (mounted) {
        setState(() => _refreshError = '$e');
      }
    } finally {
      _getVmsInFlight = false;
    }
  }

  Future<void> _getVmsBody() async {
    final List<String> currentVms = [];
    final Map<String, String> vmConfFiles = {};
    final Map<String, VmInfo> activeVms = {};
    final Map<String, String> vmStates = {};

    // ACT-002: probe once per refresh — the canonical availability
    // check. When the backend is gone we skip every doomed spawn
    // (inventory/inspect/ListVms would each fail anyway) and keep the
    // local conf-scan so the list still reflects files on disk; the
    // banner explains the degraded mode.
    final backendUp = await _backend.checkAvailability();
    if (!mounted) return;
    _backendLink = backendUp
        ? BackendLinkState.connected
        : BackendLinkState.disconnected;
    // One inventory call for the whole registry instead of a per-VM
    // inspect spawn (QG-022). The registry is quickemu's own source of
    // truth; an empty registry (pre-launch or a backend without
    // registry support) degrades
    // to the structured per-VM inspect, then the pid-file scan.
    final Map<String, String> backendStates = {};
    if (backendUp) {
      _backendCaps ??= await _backend.getCapabilities();
      final caps = _backendCaps?.capabilities;
      if (caps?['structuredStatus'] == true) {
        try {
          final inventory = await _backend.listInventory();
          for (final entry in inventory.values) {
            if (entry.vm != null && entry.state != null) {
              backendStates[entry.vm!] = entry.state!;
            }
          }
        } catch (_) {
          // Inventory unsupported/failed: fall through to inspect.
        }
        if (backendStates.isEmpty) {
          for (final name in switch (await ListVms(_backend)()) {
            Ok(:final value) => value,
            Err() => const <String>[],
          }) {
            final inspected = await InspectVm(_backend)(_vmConfStem(name));
            if (inspected case Ok(:final value)) {
              backendStates[name] = '${value.state}';
            }
          }
        }
      }
    }

    // listSync instead of the async stream: the sync call also works inside
    // testWidgets/FakeAsync, where real async IO never gets drained. A
    // deleted working directory degrades to an empty list instead of a
    // PathNotFoundException (QGUI-M-005).
    final store = ref.read(vmConfigStoreProvider);
    // STO-04: every registered pool is a library root — the primary
    // working directory first, extras after, deduplicated.
    final extras = parseLibraryDirPref(
      await ref
          .read(preferencesRepositoryProvider)
          .getAs<String>(prefExtraLibraryDirs),
    );
    final poolRoots = [
      for (final poolPath in libraryPoolPaths(
        ref.read(workingDirectoryProvider),
        extras,
      ))
        if (Directory(poolPath).existsSync()) Directory(poolPath),
    ];
    for (final poolRoot in poolRoots) {
      // existsSync passed above, but the pool can vanish in between —
      // an unreadable/stale mount must skip the pool, not abort the
      // whole refresh before any VM is applied.
      final List<FileSystemEntity> poolEntries;
      try {
        poolEntries = poolRoot.listSync();
      } on FileSystemException {
        continue;
      }
      for (final entity in poolEntries) {
        if (!entity.path.endsWith('.conf')) continue;
        // One file pass for the gate + the detail keys — read() re-reads
        // the conf per key, which cost ~9 file reads per VM per refresh.
        final Map<String, String?> details;
        try {
          details = store.readKeys(entity.path, _detailKeys);
        } catch (_) {
          continue;
        }
        final guestOs = details['guest_os'];
        if (guestOs == null || guestOs.isEmpty) continue;
        {
          final String name = path.basenameWithoutExtension(entity.path);
          currentVms.add(name);
          vmConfFiles[name] = entity.path;
          var running = backendStates[name] == 'running';
          var state = backendStates[name] ?? 'stopped';
          // Per-VM fallback: absent from the registry (or no registry at
          // all) → verify the pid file locally, zero process spawns.
          if (!backendStates.containsKey(name)) {
            final File pidFile = File(
              path.join(poolRoot.path, name, '$name.pid'),
            );
            if (pidFile.existsSync()) {
              // Same TOCTOU as the pool listing: the pid file can be
              // removed between existsSync and the read.
              int? pid;
              try {
                pid = int.tryParse(pidFile.readAsStringSync().trim());
              } on FileSystemException {
                pid = null;
              }
              // Ask the host probe whether the recorded process is still
              // alive (kill -0 on the host — works inside Flatpak too).
              running = pid != null && await _probe.isPidAlive(pid);
              // A pid file with a dead process means the VM crashed or was
              // killed outside the app — surface it instead of "stopped".
              state = running ? 'running' : 'stale';
            } else {
              state = 'stopped';
            }
          }
          if (running) {
            if (_activeVms.containsKey(name)) {
              activeVms[name] = _activeVms[name]!;
            } else {
              activeVms[name] = _parseVmInfo(name);
            }
          }
          vmStates[name] = state;
          _vmDetails[name] = details;
        }
      }
    }
    // Surface VMs the backend knows about that our scan missed
    // (e.g. conf outside CWD or naming edge cases) — check every pool.
    for (final name in backendStates.keys) {
      if (currentVms.contains(name) || backendStates[name] != 'running') {
        continue;
      }
      for (final poolRoot in poolRoots) {
        final conf = path.join(poolRoot.path, '$name.conf');
        if (File(conf).existsSync()) {
          currentVms.add(name);
          vmConfFiles[name] = conf;
          activeVms[name] = _parseVmInfo(name);
          break;
        }
      }
    }
    // A migrated VM prefers its .toml - the backend consumes it when
    // both files exist, so every call must point at the newer format.
    for (final name in vmConfFiles.keys.toList()) {
      final toml = '$name.toml';
      // Check next to the resolved conf — with pools the sibling may
      // live outside the primary working directory.
      final confDir = path.dirname(vmConfFiles[name]!);
      final tomlPath = path.join(confDir, toml);
      if (File(tomlPath).existsSync()) {
        vmConfFiles[name] = tomlPath;
      }
    }
    currentVms.sort();
    // SEC-04: refresh the app-level lock set alongside the inventory so
    // the menu shows lock/unlock correctly.
    final prefs = ref.read(preferencesRepositoryProvider);
    _lockedVms.removeWhere((n) => !currentVms.contains(n));
    for (final name in currentVms) {
      if (VmLock.isLocked(await prefs.get(VmLock.keyFor(name)))) {
        _lockedVms.add(name);
      }
    }
    if (!mounted) return;
    setState(() {
      _refreshedAt = clock.now();
      _refreshError = null;
      _selection.removeWhere((name) => !currentVms.contains(name));
      _currentVms = currentVms;
      _vmConfFiles = vmConfFiles;
      _activeVms = activeVms;
      // GUEST-04: scheduled guest commands — one tick per minute with
      // the freshly probed running set.
      final now = DateTime.now();
      if (_lastScheduleTick == null ||
          now.difference(_lastScheduleTick!).inSeconds >= 60) {
        _lastScheduleTick = now;
        unawaited(
          ref.read(guestSchedulerProvider.notifier).tick({
            for (final vm in _activeVms.keys) vm: _confOf(vm),
          }),
        );
        unawaited(_tickIdleWatcher());
      }
      _vmStates = vmStates;
      _vmDetails.removeWhere((name, _) => !currentVms.contains(name));
      if (_selectedVm == null || !currentVms.contains(_selectedVm)) {
        _selectedVm = currentVms.isEmpty ? null : currentVms.first;
      }
    });
    unawaited(_maybeOnboard());
  }

  Future<bool> _detectSsh(int port) => _probe.isSshAlive(port);

  @override
  Widget build(BuildContext context) {
    // Keyboard shortcuts: Ctrl+F focuses search, Ctrl+N goes to the
    // creation wizard, Ctrl+R refreshes the library, Esc leaves
    // multi-select mode (keyboard a11y).
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.keyF, control: true):
            _searchFocus.requestFocus,
        const SingleActivator(LogicalKeyboardKey.keyN, control: true): () {
          if (GoRouter.maybeOf(context) != null) context.go('/create');
        },
        const SingleActivator(LogicalKeyboardKey.keyR, control: true): _getVms,
        const SingleActivator(LogicalKeyboardKey.escape): () {
          if (_selectionMode) {
            setState(() {
              _selectionMode = false;
              _selection.clear();
            });
          }
        },
      },
      child: FocusTraversalGroup(
        child: Scaffold(
          appBar: AppBar(
            title: Text(context.t('Machines')),
            actions: _appBarActions(),
          ),
          body: LayoutBuilder(
            builder: (context, constraints) {
              final vm = _selectedVm;
              // Persistent details pane (VISTA S-01): at expanded+
              // widths it shows the selected VM summary like
              // VirtualBox/virt-manager; below that the list keeps the
              // full width and tapping a row pushes the detail route.
              final content =
                  !AppBreakpoints.isExpandedUp(constraints.maxWidth) ||
                      vm == null
                  ? _buildVmList()
                  : _detailsPane(vm);
              final banner = _backendBanner();
              if (banner == null) return content;
              return Column(
                children: [
                  banner,
                  Expanded(child: content),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
