import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/shared/components/molecules/copy_chip.dart';
import 'package:quickgui/shared/components/molecules/info_tile.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/conf_sync.dart';
import 'package:quickgui/features/machines/application/start_gate_check.dart';
import 'package:quickgui/features/machines/application/start_queue.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/features/machines/application/structured_action.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';

import 'package:quickgui/features/machines/presentation/details/boot_verification_dialog.dart';
import 'package:quickgui/features/machines/presentation/details/vm_connection_view.dart';
import 'package:quickgui/features/machines/presentation/details/vm_health_card.dart';
import 'package:quickgui/features/machines/domain/forms/vm_inputs.dart';
import 'package:quickgui/features/machines/domain/vm_config_value.dart';
import 'package:quickgui/features/catalog/presentation/catalog_labels.dart';
import 'package:quickgui/features/machines/presentation/details/vm_settings_page.dart';
import 'package:quickgui/shared/dialogs/confirm_dialog.dart';
import 'package:quickgui/shared/dialogs/validated_text_dialog.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/features/machines/application/shutdown_orchestrator.dart';
import 'package:quickgui/features/machines/presentation/shared/stop_vm_dialog.dart';
import 'package:quickgui/features/machines/presentation/shared/process_output_dialog.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:go_router/go_router.dart';

import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/activity/presentation/operation_tile.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_snapshots_view.dart';
import 'package:quickgui/features/machines/presentation/shared/vom_probe_badge.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';
part 'vm_page_ops.dart';
part 'vm_page_panes.dart';
part 'vm_page_widgets.dart';
part 'vm_page_actions.dart';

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
      // Name-keyed backend calls append `.conf` — pass the pool-resolved
      // conf stem so pooled VMs resolve outside the primary dir (STO-04).
      final target = p.withoutExtension(_confPath);
      final status = await backend.inspectVirtualMachine(target);
      final ops = await backend.listOperations(target);
      final events = await backend.readEvents(
        target,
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
          () => _status = VmInspection({
            'state': 'unknown',
            'error': presentedFailureMessage(context, error),
          }),
        );
      }
    }
  }

  Future<void> _run(List<String> arguments, {bool confirm = false}) async {
    if (_busy) return;
    if (confirm) {
      final accepted = await showConfirmDialog(
        context,
        title: context.t('Confirm machine action'),
        message: context.t(
          'This action can discard unsaved guest state. Continue?',
        ),
        confirmLabel: context.t('Continue'),
        destructive: true,
      );
      if (!accepted || !mounted) return;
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

  /// STO-03: hot CD-ROM eject/replace through the QEMU monitor.
  /// The block-device id varies by machine type (cd0, ide1-cd0,
  /// scsi0-cd…), so it is resolved from `info block` rather than
  /// hard-coded. Real QEMU output never contains the word 'cdrom' —
  /// verified against hardware: quickemu-launch emits x86 cdroms as
  /// `-drive media=cdrom,index=2` with no id=, QEMU auto-names them
  /// `ide2-cd0` and reports `ide2-cd0 (#block198): /path.iso (raw,
  /// read-only)`. The reliable signature is the device NAME — cd
  /// devices are always `cd<N>` or `<bus>-cd<N>`.
  static final _cdDeviceLine = RegExp(r'^((?:[\w.]+-)?cd\d+)\s*[:\s]');

  Future<void> _cdMedia(String? isoPath) async {
    String? dev;
    setState(() => _busy = true);
    try {
      final backend = ref.read(trackedBackendProvider);
      final info = await runVmAction(backend, 'monitor-cmd', [
        '--vm',
        _confPath,
        '--monitor-cmd',
        'info block',
      ]);
      for (final line in '${info.stdout}\n${info.stderr}'.split('\n')) {
        final m = _cdDeviceLine.firstMatch(line.trimLeft());
        if (m != null) {
          dev = m.group(1);
          break;
        }
      }
    } catch (error) {
      if (mounted) showAppFailureSnackBar(context, error);
      // A failed probe must not fall through to a blind eject on the
      // guessed 'cd0' — the device id was never resolved.
      return;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    dev ??= 'cd0'; // quickemu-launch's canonical drive id
    await _run([
      '--monitor-cmd',
      // HMP splits arguments on whitespace — a picked ISO path with
      // spaces ('Windows 11.iso') must arrive as one quoted token.
      if (isoPath == null) 'eject -f $dev' else 'change $dev "$isoPath"',
    ]);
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
      case 'verify-boot':
        await showBootVerificationDialog(
          context,
          vmName: widget.vmName,
          vmDir: p.withoutExtension(_confPath),
          confPath: _confPath,
        );
      case 'kill':
        await _run(['--kill'], confirm: true);
      case 'publicdir':
        await _run(['--publicdir'], confirm: true);
      case 'fullscreen':
        await _run(['--fullscreen'], confirm: true);
      case 'eject-cd':
        await _cdMedia(null);
      case 'replace-cd':
        final List<PlatformFile> picked;
        try {
          picked = await FilePicker.pickFiles(
            dialogTitle: context.t('Select an ISO image'),
            allowedExtensions: ['iso', 'img'],
          );
        } catch (error) {
          if (mounted) showAppFailureSnackBar(context, error);
          return;
        }
        final path = picked.firstOrNull?.path;
        if (path == null || !mounted) return;
        await _cdMedia(path);
      case 'fullscreen-persist':
        // DISP-09: persist fullscreen in the conf so every launch
        // honours it; the launcher accepts fullscreen="true".
        try {
          final store = ref.read(vmConfigStoreProvider);
          final cur =
              store.read(_confPath, 'fullscreen')?.toLowerCase() == 'true';
          store.write(_confPath, 'fullscreen', cur ? 'false' : 'true');
          // .conf is the edit surface — re-migrate so a migrated VM's
          // backend-facing .toml picks the flag up. Resolve first:
          // _confPath may still be the relative fallback.
          final confAbs = p.isAbsolute(_confPath)
              ? _confPath
              : p.join(ref.read(workingDirectoryProvider), _confPath);
          await remigrateConfIfNeeded(
            ref.read(trackedBackendProvider),
            confAbs,
          );
        } catch (error) {
          if (mounted) showAppFailureSnackBar(context, error);
          return;
        }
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
          leading: LabeledIconButton(
            icon: Icons.arrow_back,
            label: context.t('Back'),
            onPressed: () {
              if (context.canPop()) {
                context.pop();
              } else {
                context.go('/machines');
              }
            },
          ),
          actions: [
            LabeledIconButton(
              icon: Icons.settings,
              label: context.t('VM settings'),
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
                          // Section ids, not titles — _sectionFilter
                          // matches s.id ('network'), so the translated
                          // 'Network' label filtered every section out.
                          section: 'network',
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
