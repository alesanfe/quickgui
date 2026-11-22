import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/shared/components/molecules/info_tile.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/machines/application/structured_action.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';

import 'package:quickgui/features/machines/presentation/details/vm_connection_view.dart';
import 'package:quickgui/features/machines/presentation/details/vm_health_card.dart';
import 'package:quickgui/features/machines/domain/forms/vm_inputs.dart';
import 'package:quickgui/features/machines/domain/vm_config_value.dart';
import 'package:quickgui/features/catalog/presentation/catalog_labels.dart';
import 'package:quickgui/features/machines/presentation/details/vm_settings_page.dart';
import 'package:quickgui/shared/dialogs/validated_text_dialog.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/features/machines/presentation/shared/stop_vm_dialog.dart';
import 'package:quickgui/features/machines/presentation/shared/process_output_dialog.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/shared/widgets/labeled_icon.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:go_router/go_router.dart';

import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/activity/presentation/operation_tile.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_snapshots_view.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';
part 'vm_page_ops.dart';
part 'vm_page_panes.dart';
part 'vm_page_widgets.dart';

/// Full-screen page for a single VM: overview (conf values), snapshots
/// and per-VM activity history. Reached via `/machines/:name`.
class VmPage extends ConsumerStatefulWidget {
  const VmPage({required this.vmName, super.key});

  final String vmName;

  @override
  ConsumerState<VmPage> createState() => _VmPageState();
}

class _VmPageState extends ConsumerState<VmPage> {
  /// Conf locator: the pool-resolved absolute path when the library
  /// pools know the VM (STO-04); the relative `<name>.conf` while they
  /// resolve — backend args and the conf store accept both.
  String get _confPath =>
      ref.read(vmConfPathForProvider(widget.vmName)) ?? '${widget.vmName}.conf';
  VmInspection _status = const VmInspection({});
  List<OperationEntry> _ops = const [];
  List<JournalEvent> _events = const [];
  bool _busy = false;
  String _logFilter = '';

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final backend = ref.read(backendProvider);
      final status = await backend.inspectVirtualMachine(widget.vmName);
      final ops = await backend.listOperations(widget.vmName);
      final events = await backend.readEvents(
        widget.vmName,
        cursor: _events.isEmpty ? 0 : (_events.last.seq?.toInt() ?? 0),
      );
      if (mounted) {
        setState(() {
          _status = status;
          _ops = ops;
          _events = [..._events, ...events].take(200).toList();
        });
      }
    } catch (error) {
      if (mounted) {
        setState(
          () => _status = VmInspection({'state': 'unknown', 'error': '$error'}),
        );
      }
    }
  }

  Future<void> _run(List<String> arguments, {bool confirm = false}) async {
    if (_busy) return;
    if (confirm) {
      final accepted = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.t('Confirm machine action')),
          content: Text(
            context.t('This action can discard unsaved guest state. Continue?'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(context.t('Continue')),
            ),
          ],
        ),
      );
      if (accepted != true || !mounted) return;
    }
    setState(() => _busy = true);
    try {
      final backend = ref.read(trackedBackendProvider);
      final args = ['--vm', _confPath, ...arguments];
      // Logical command name for the structured contract: the first
      // quickemu flag after --vm (e.g. --reset -> 'reset').
      final command = arguments
          .firstWhere((a) => a.startsWith('--'), orElse: () => 'command')
          .replaceFirst(RegExp('^--'), '');
      final result = await runVmAction(backend, command, args);
      if (mounted &&
          (result.exitCode != 0 ||
              '${result.stdout}${result.stderr}'.trim().isNotEmpty)) {
        showProcessOutputDialog(context, [result]);
      }
      await _refresh();
    } catch (error) {
      if (mounted) {
        showAppFailureSnackBar(context, error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The real backend emits `allowedOps` in `vm.status` — when present,
  /// it is the authoritative gate for each action; when absent (backend
  /// without allowedOps) the current state-based gate decides.
  bool _allowed(String op) {
    final ops = _status.raw['allowedOps'];
    return ops is! List || ops.map((e) => '$e').contains(op);
  }

  Widget _actions() {
    final state = _status.state ?? 'unknown';
    final active = state == 'running' || state == 'paused';
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Chip(
            avatar: Icon(
              active ? Icons.play_circle : Icons.stop_circle_outlined,
              size: 18,
            ),
            label: Text(state),
          ),
          _MetricsChips(widget.vmName),
          FilledButton.icon(
            onPressed: _busy || active || !_allowed('start')
                ? null
                : () => _run([]),
            icon: const Icon(Icons.play_arrow),
            label: Text(context.t('Start')),
          ),
          OutlinedButton.icon(
            onPressed: _busy || !active || !_allowed('stop')
                ? null
                : () async {
                    await showStopVmDialog(
                      context,
                      backend: ref.read(trackedBackendProvider),
                      vm: widget.vmName,
                      confPath: _confPath,
                    );
                    await _refresh();
                  },
            icon: const Icon(Icons.stop),
            label: Text(context.t('Shut down')),
          ),
          OutlinedButton(
            onPressed: _busy || !active || !_allowed('pause')
                ? null
                : () =>
                      _run([if (state == 'paused') '--resume' else '--pause']),
            child: Text(
              state == 'paused' ? context.t('Resume') : context.t('Pause'),
            ),
          ),
          OutlinedButton(
            onPressed: _busy || !active || !_allowed('reset')
                ? null
                : () => _run(['--monitor-cmd', 'system_reset'], confirm: true),
            child: Text(context.t('Reset')),
          ),
          IconButton(
            tooltip: context.t('Screenshot'),
            onPressed: _busy || !active || !_allowed('screenshot')
                ? null
                : () => _run(['--screenshot']),
            icon: Icon(
              Icons.screenshot_monitor,
              semanticLabel: context.t('Screenshot'),
            ),
          ),
          IconButton(
            tooltip: context.t('Send Ctrl+Alt+Del'),
            onPressed: _busy || !active || !_allowed('send-keys')
                ? null
                : () => _run(['--send-keys', 'ctrl-alt-delete']),
            icon: Icon(
              Icons.keyboard,
              semanticLabel: context.t('Send Ctrl+Alt+Del'),
            ),
          ),
          IconButton(
            tooltip: context.t('Refresh'),
            onPressed: _refresh,
            icon: Icon(Icons.refresh, semanticLabel: context.t('Refresh')),
          ),
          PopupMenuButton<String>(
            tooltip: context.t('Advanced'),
            icon: const Icon(Icons.more_vert),
            enabled: !_busy,
            onSelected: _advanced,
            itemBuilder: (context) => [
              // UX-001: 22 flat items were unscannable — group by
              // intent. Headers are disabled entries, so every action
              // stays a PopupMenuItem with the same value/label.
              _menuHeader(context.t('Power')),
              _menuItem('restart', context.t('Restart'), active),
              _menuItem('kill', context.t('Kill'), active),
              _menuHeader(context.t('Input')),
              _menuItem('send-keys', context.t('Send keys…'), active),
              _menuItem('type', context.t('Type text…'), active),
              _menuHeader(context.t('State & storage')),
              _menuItem('status-quo', context.t('Save state to conf'), active),
              _menuItem('create-disk', context.t('Create extra disk'), !active),
              _menuItem(
                'disk-resize-commit',
                context.t('Commit disk resize'),
                !active,
              ),
              _menuItem('backup', context.t('Create backup'), !active),
              if (active) ...[
                _menuHeader(context.t('Media')),
                _menuItem('eject-cd', context.t('Eject CD/ISO'), true),
                _menuItem('replace-cd', context.t('Replace CD/ISO…'), true),
              ],
              _menuHeader(context.t('Display')),
              _menuItem('viewer', context.t('Open display viewer'), active),
              _menuItem('vnc', context.t('VNC viewer'), active),
              _menuItem('spice-console', context.t('SPICE console'), active),
              _menuItem('fullscreen', context.t('Fullscreen viewer'), active),
              _menuItem(
                'fullscreen-persist',
                context.t(
                  ref
                              .read(vmConfigStoreProvider)
                              .read(_confPath, 'fullscreen')
                              ?.toLowerCase() ==
                          'true'
                      ? 'Start fullscreen: on'
                      : 'Start fullscreen: off',
                ),
                true,
              ),
              _menuHeader(context.t('Configuration')),
              _menuItem('publicdir', context.t('Toggle public dir'), true),
              _menuItem('ignore-msrs', context.t('Ignore MSRs (once)'), true),
              _menuItem(
                'ignore-msrs-always',
                context.t('Ignore MSRs (always)'),
                true,
              ),
              _menuItem('autostart', context.t('Enable autostart'), !active),
              _menuHeader(context.t('Maintenance')),
              _menuItem('snapshot-info', context.t('Snapshot info…'), true),
              _menuItem(
                'doctor-fix',
                context.t('Repair config (doctor --fix)'),
                !active,
              ),
              _menuItem('trash', context.t('Move to trash'), !active),
            ],
          ),
          if (_busy)
            const SizedBox(
              width: 24,
              height: 24,
              child: CircularProgressIndicator(),
            ),
        ],
      ),
    );
  }

  /// STO-03: hot CD-ROM eject/replace through the QEMU monitor.
  /// The block-device id varies by machine type (cd0, ide1-cd0,
  /// scsi0-cd…), so it is resolved from `info block` rather than
  /// hard-coded; the first line mentioning a cdrom wins.
  Future<void> _cdMedia(String? isoPath) async {
    setState(() => _busy = true);
    try {
      final backend = ref.read(trackedBackendProvider);
      final info = await runVmAction(backend, 'monitor-cmd', [
        '--vm',
        _confPath,
        '--monitor-cmd',
        'info block',
      ]);
      String? dev;
      for (final line in '${info.stdout}\n${info.stderr}'.split('\n')) {
        if (line.toLowerCase().contains('cdrom') ||
            line.contains('media=cdrom')) {
          dev = line.split(':').first.trim();
          break;
        }
      }
      dev ??= 'cd0'; // quickemu-launch's canonical drive id
      await _run([
        '--monitor-cmd',
        if (isoPath == null) 'eject -f $dev' else 'change $dev $isoPath',
      ]);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  PopupMenuItem<String> _menuItem(String value, String label, bool enabled) =>
      PopupMenuItem(value: value, enabled: enabled, child: Text(label));

  /// UX-001: non-interactive section label inside the Advanced menu.
  PopupMenuItem<String> _menuHeader(String label) => PopupMenuItem<String>(
    enabled: false,
    height: 28,
    padding: const EdgeInsets.only(left: 16, right: 8),
    child: Text(
      label,
      style: Theme.of(context).textTheme.labelLarge?.copyWith(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w600,
      ),
    ),
  );

  /// Dispatches the Advanced menu — commands needing an argument open
  /// a dialog first; the rest map 1:1 onto the quickemu flag.
  Future<void> _advanced(String cmd) async {
    switch (cmd) {
      case 'send-keys':
      case 'type':
      case 'snapshot-info':
        final arg = await showValidatedTextDialog<NonEmptyError>(
          context: context,
          title: context.t(switch (cmd) {
            'send-keys' => 'Send keys (e.g. ctrl-alt-delete)',
            'type' => 'Type text',
            _ => 'Snapshot name',
          }),
          label: context.t('Value'),
          confirmLabel: context.t('Send'),
          initialValue: '',
          dirty: NonEmptyInput.dirty,
          message: (context, e) =>
              e == NonEmptyError.empty ? context.t('Required') : null,
        );
        if (arg == null || arg.isEmpty || !context.mounted) return;
        await _run(['--$cmd', arg], confirm: true);
      case 'kill':
        await _run(['--kill'], confirm: true);
      case 'publicdir':
        await _run(['--publicdir'], confirm: true);
      case 'fullscreen':
        await _run(['--fullscreen'], confirm: true);
      case 'eject-cd':
        await _cdMedia(null);
      case 'replace-cd':
        final picked = await FilePicker.pickFiles(
          dialogTitle: context.t('Select an ISO image'),
          allowedExtensions: ['iso', 'img'],
        );
        final path = picked.firstOrNull?.path;
        if (path == null || !mounted) return;
        await _cdMedia(path);
      case 'fullscreen-persist':
        // DISP-09: persist fullscreen in the conf so every launch
        // honours it; the launcher accepts fullscreen="true".
        final store = ref.read(vmConfigStoreProvider);
        final cur =
            store.read(_confPath, 'fullscreen')?.toLowerCase() == 'true';
        store.write(_confPath, 'fullscreen', cur ? 'false' : 'true');
        if (mounted) setState(() {});
      case 'ignore-msrs-always':
        await _run(['--ignore-msrs-always'], confirm: true);
      case 'doctor-fix':
        await _run(['--doctor', '--fix'], confirm: true);
      case 'ignore-msrs':
      case 'restart':
      case 'viewer':
      case 'vnc':
      case 'spice-console':
      case 'status-quo':
      case 'create-disk':
      case 'disk-resize-commit':
      case 'backup':
      case 'autostart':
      case 'trash':
        await _run(['--$cmd'], confirm: true);
    }
  }

  static const _keys = [
    'guest_os',
    'ram',
    'cpu_cores',
    'disk_size',
    'boot',
    'network',
    'bridge',
    'vlan',
    'macaddr',
    'secureboot',
    'tpm',
    'display',
    'viewer',
    'sound_card',
    'sound_duplex',
    'public_dir',
    'usb_devices',
    'port_forwards',
    'iso',
    'img',
    'fixed_iso',
    'floppy',
    'disk',
  ];

  @override
  Widget build(BuildContext context) {
    // Optimistic while pools resolve: a null lookup means "still
    // scanning", not "missing" — avoids a not-found flash on entry.
    final resolvedConf = ref.watch(vmConfPathForProvider(widget.vmName));
    final confAbs =
        resolvedConf ??
        p.join(ref.read(workingDirectoryProvider), '${widget.vmName}.conf');
    final exists =
        p.basename(widget.vmName) == widget.vmName &&
        !widget.vmName.contains(r'\') &&
        (resolvedConf == null || File(confAbs).existsSync());
    return DefaultTabController(
      length: 8,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.vmName),
          leading: IconButton(
            icon: Icon(Icons.arrow_back, semanticLabel: context.t('Back')),
            tooltip: context.t('Back'),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/machines');
              }
            },
          ),
          actions: [
            IconButton(
              tooltip: context.t('VM settings'),
              icon: Icon(
                Icons.settings,
                semanticLabel: context.t('VM settings'),
              ),
              onPressed: () => context.push(
                '/machines/${Uri.encodeComponent(widget.vmName)}/settings',
              ),
            ),
          ],
          bottom: TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: context.t('Overview')),
              Tab(text: context.t('Console')),
              Tab(text: context.t('Hardware')),
              Tab(text: context.t('Disks')),
              Tab(text: context.t('Network')),
              Tab(text: context.t('Snapshots')),
              Tab(text: context.t('Operations')),
              Tab(text: context.t('Logs')),
            ],
          ),
        ),
        body: !exists
            ? Center(
                child: Text(
                  context.t(
                    'Virtual machine not found: {0}',
                    args: [widget.vmName],
                  ),
                ),
              )
            : Column(
                children: [
                  _actions(),
                  Expanded(
                    child: TabBarView(
                      children: [
                        _buildOverview(),
                        VmConnectionView(
                          vm: widget.vmName,
                          confPath: _confPath,
                        ),
                        VmSettingsPage(vmName: widget.vmName),
                        _buildDisks(),
                        VmSettingsPage(
                          vmName: widget.vmName,
                          section: context.t('Network'),
                        ),
                        Padding(
                          padding: const EdgeInsets.all(16),
                          child: VmSnapshotsView(
                            vm: widget.vmName,
                            confPath: _confPath,
                          ),
                        ),
                        _buildOps(),
                        _buildActivity(),
                      ],
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
