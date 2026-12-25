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
import 'package:quickgui/features/machines/application/shutdown_orchestrator.dart';
import 'package:quickgui/features/machines/domain/vm_shutdown.dart';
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
import 'package:quickgui/features/machines/domain/suspend_state.dart';
import 'package:quickgui/features/machines/domain/vm_sorting.dart';
import 'package:quickgui/features/machines/domain/boot_evidence.dart';
import 'package:quickgui/features/machines/domain/vom_probe.dart';
import 'package:quickgui/features/machines/application/boot_verification_runner.dart';
import 'package:quickgui/features/machines/application/start_gate_check.dart';
import 'package:quickgui/features/machines/application/start_queue.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';
import 'package:quickgui/features/machines/domain/vm_profile.dart';
import 'package:quickgui/features/machines/presentation/details/vm_config_editor.dart';
import 'package:quickgui/features/machines/presentation/details/vm_details_pane.dart';
import 'package:quickgui/features/machines/presentation/details/vm_settings_page.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/presentation/activity_page.dart';
import 'package:quickgui/features/activity/presentation/operation_tile.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';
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
import 'package:quickgui/infrastructure/storage/conf_document.dart';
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
import 'package:quickgui/features/machines/presentation/shared/pool_manager_dialog.dart';
import 'package:quickgui/features/machines/application/reassign_vm_ports.dart';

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
part 'manager_groups.dart';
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
part 'manager_table.dart';
part 'manager_rows_grid.dart';
part 'manager_rows_connect.dart';
part 'manager_vm_load.dart';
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

  /// QGUI-P0-052: visible table columns (ids from the closed
  /// vocabulary in manager_table.dart) — defaults until the
  /// persisted preference lands.
  List<String> _tableColumns = const ['state', 'os', 'ram', 'cpu', 'disk'];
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
  // QGUI-P0-012: conf-file mtimes captured during the same scan —
  // the `modified` sort key reads them without extra stat calls.
  final Map<String, DateTime> _vmModified = {};

  /// QGUI-P0-011/P0-012: newest boot evidence per machine (catalog
  /// probe or user verification boot, whichever is newer) — feeds the
  /// boot-verdict filters and the `verified` sort key. Absent key =
  /// never tested.
  final Map<String, BootEvidenceSummary> _vmBootEvidence = {};

  /// First-seen instant per machine (prefs-backed, conf-mtime
  /// backfill) — the `created` sort key.
  final Map<String, DateTime> _vmCreated = {};

  /// Last-boot instant per machine: quickgui-recorded boots win, the
  /// serial log mtime covers machines booted outside the app.
  final Map<String, DateTime> _vmLastUsed = {};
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
    unawaited(_loadVmSort());
    unawaited(_loadTableColumns());
    unawaited(_loadViewMode());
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
          'uefi',
          'bios',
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
              final banners = [
                ?_backendBanner(),
                ?_unavailablePoolsBanner(),
                ?_shadowedDuplicatesBanner(),
              ];
              if (banners.isEmpty) return content;
              return Column(
                children: [
                  ...banners,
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
