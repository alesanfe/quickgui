import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/diagnostics/application/ports/host_probe.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/infrastructure/vnc/ppm.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/shared/widgets/labeled_icon.dart';

/// Persistent details pane for the selected VM — the Quickgui equivalent
/// of the details views in VirtualBox, virt-manager and GNOME Boxes
/// (VISTA competitive finding S-01).
///
/// Purely presentational: the Manager supplies the conf values and the
/// callbacks, which delegate to the same flows as the row actions.
class VmDetailsPane extends StatelessWidget {
  const VmDetailsPane({
    required this.name,
    required this.state,
    required this.conf,
    this.probe,
    this.vmDir,
    this.workingDir,
    this.onStart,
    this.onStop,
    this.onConfigure,
    this.onSnapshots,
    this.onDelete,
    this.onOpenDetails,
    this.onConsole,
    super.key,
  });

  /// VM name (basename of the .conf), empty when nothing is selected.
  final String name;

  /// Wire state: 'running' | 'paused' | 'stale' | 'stopped'.
  final String state;

  /// Selected .conf values, keyed by conf key
  /// (guest_os, ram, cpu_cores, disk_size, boot, network, display, viewer).
  final Map<String, String?> conf;

  /// Host probe for `qemu-img info` disk usage — null skips the
  /// on-disk row (keeps the pane usable in lean harnesses).
  final HostProbe? probe;

  /// Absolute VM directory (`<workingDir>/<name>`) and working
  /// directory used to resolve `disk_img` — `Directory.current` is NOT
  /// the VMs root (QGUI-M-005), so relative paths would silently miss.
  /// Null falls back to the name-relative layout used by older callers.
  final String? vmDir;
  final String? workingDir;

  final VoidCallback? onStart;
  final VoidCallback? onStop;
  final VoidCallback? onConfigure;
  final VoidCallback? onSnapshots;
  final VoidCallback? onDelete;
  final VoidCallback? onOpenDetails;
  final VoidCallback? onConsole;

  @override
  Widget build(BuildContext context) {
    if (name.isEmpty) {
      return Center(child: Text(context.t('Select a virtual machine')));
    }
    final active = state == 'running' || state == 'paused';
    // Only configured keys are listed — a pane full of '—' rows reads
    // as broken. Unset values keep their quickemu launch defaults.
    final fields = <(String, String)>[
      for (final (label, key) in [
        (context.t('Guest OS'), 'guest_os'),
        (context.t('RAM'), 'ram'),
        (context.t('CPU cores'), 'cpu_cores'),
        (context.t('Disk size'), 'disk_size'),
        (context.t('Boot mode'), 'boot'),
        (context.t('Network'), 'network'),
        (context.t('Display'), 'display'),
        (context.t('Display viewer'), 'viewer'),
      ])
        if (conf[key]?.isNotEmpty ?? false) (label, conf[key]!),
    ];
    final scheme = Theme.of(context).colorScheme;
    final (stateLabel, stateColor) = switch (state) {
      'running' => (context.t('Running'), Colors.green),
      'paused' => (context.t('Paused'), scheme.tertiary),
      'stale' => (
        context.t('Stale (process exited unexpectedly)'),
        scheme.error,
      ),
      _ => (context.t('Stopped'), scheme.onSurfaceVariant),
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
              ),
              // Live region announces VM state changes to screen readers.
              Semantics(
                liveRegion: true,
                label: stateLabel,
                child: Chip(
                  label: Text(stateLabel),
                  side: BorderSide(color: stateColor),
                  labelStyle: TextStyle(color: stateColor),
                ),
              ),
              if (onOpenDetails != null)
                IconButton(
                  onPressed: onOpenDetails,
                  tooltip: context.t('Open details'),
                  icon: labeledIcon(
                    const Icon(Icons.open_in_new),
                    context.t('Open details'),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          _VmScreenshot(vmDir ?? name),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (active)
                FilledButton.icon(
                  onPressed: onStop,
                  icon: const Icon(Icons.power_settings_new),
                  label: Text(context.t('Shut down')),
                )
              else
                FilledButton.icon(
                  onPressed: onStart,
                  icon: const Icon(Icons.play_arrow),
                  label: Text(context.t('Start')),
                ),
              OutlinedButton.icon(
                onPressed: active ? onConsole : null,
                icon: const Icon(Icons.terminal),
                label: Text(context.t('Console')),
              ),
              OutlinedButton.icon(
                onPressed: onConfigure,
                icon: const Icon(Icons.settings),
                label: Text(context.t('Configure')),
              ),
              OutlinedButton.icon(
                onPressed: onSnapshots,
                icon: const Icon(Icons.history),
                label: Text(context.t('Snapshots')),
              ),
              OutlinedButton.icon(
                onPressed: onDelete,
                icon: const Icon(Icons.delete),
                label: Text(context.t('Delete')),
                style: OutlinedButton.styleFrom(foregroundColor: scheme.error),
              ),
            ],
          ),
          const Divider(height: 32),
          for (final (label, value) in fields)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  ConstrainedBox(
                    constraints: const BoxConstraints(minWidth: 140),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 16),
                      child: Text(
                        label,
                        style: TextStyle(color: scheme.onSurfaceVariant),
                      ),
                    ),
                  ),
                  Expanded(child: Text(value)),
                ],
              ),
            ),
          _VmStorageInfo(
            vmDir: vmDir ?? name,
            workingDir: workingDir,
            conf: conf,
            probe: probe,
          ),
          _VmLastUsed(vmDir ?? name),
        ],
      ),
    );
  }
}

/// Shared field-row layout for the label/value pairs appended below the
/// conf-derived fields (storage usage, last used).
Widget _infoRow(BuildContext context, String label, String value) {
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 140),
          child: Padding(
            padding: const EdgeInsets.only(right: 16),
            child: Text(
              label,
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ),
        Expanded(child: Text(value)),
      ],
    ),
  );
}

/// On-disk usage of the VM's disk image — `qemu-img info` actual-size
/// vs the configured virtual capacity (e.g. "3.2 GB used of 32G").
class _VmStorageInfo extends StatelessWidget {
  const _VmStorageInfo({
    required this.vmDir,
    required this.workingDir,
    required this.conf,
    required this.probe,
  });

  final String vmDir;
  final String? workingDir;
  final Map<String, String?> conf;
  final HostProbe? probe;

  @override
  Widget build(BuildContext context) {
    final probe = this.probe;
    if (probe == null) return const SizedBox.shrink();
    final disk = conf['disk_img'];
    // disk_img is relative to the working directory (QGUI-M-005), not
    // to the process cwd — resolve it before hitting qemu-img.
    final diskPath = (disk != null && disk.isNotEmpty)
        ? (p.isAbsolute(disk) || workingDir == null
              ? disk
              : p.join(workingDir!, disk))
        : p.join(vmDir, 'disk.qcow2');
    final capacity = conf['disk_size'];
    return FutureBuilder<int?>(
      future: probe.diskImageUsageBytes(diskPath),
      builder: (context, snap) {
        final used = snap.data;
        if (used == null) return const SizedBox.shrink();
        final text = capacity != null && capacity.isNotEmpty
            ? context.t('{0} used of {1}', args: [formatBytes(used), capacity])
            : context.t('{0} used', args: [formatBytes(used)]);
        return _infoRow(context, context.t('On disk'), text);
      },
    );
  }
}

/// "Last used" — newest mtime inside the VM directory (config edits,
/// snapshots and runtime files all touch it), rendered as a relative
/// day so it stays readable at a glance. The scan lives in
/// [vmLastUsedProvider] so rebuilds never pay a directory listing.
class _VmLastUsed extends ConsumerWidget {
  const _VmLastUsed(this.vmDir);

  final String vmDir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mtime = ref.watch(vmLastUsedProvider(vmDir)).asData?.value;
    if (mtime == null) return const SizedBox.shrink();
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final thatDay = DateTime(mtime.year, mtime.month, mtime.day);
    final days = today.difference(thatDay).inDays;
    final text = switch (days) {
      <= 0 => context.t('today'),
      1 => context.t('yesterday'),
      _ when days < 30 => context.t('{0} days ago', args: ['$days']),
      _ =>
        '${mtime.year}-${mtime.month.toString().padLeft(2, '0')}-'
            '${mtime.day.toString().padLeft(2, '0')}',
    };
    return _infoRow(context, context.t('Last used'), text);
  }
}

/// Latest console screenshot for the selected VM, when one exists.
/// `quickemu --screenshot` writes `<vm>/<vm>-YYYYMMDD-HHMMSS.ppm`
/// (or .png) into the machine directory; the newest match is shown.
class _VmScreenshot extends StatefulWidget {
  const _VmScreenshot(this.vmDir);

  /// Machine directory — screenshot files inside it are named after its
  /// basename (`<vm>/<vm>-YYYYMMDD-HHMMSS.ppm`).
  final String vmDir;

  @override
  State<_VmScreenshot> createState() => _VmScreenshotState();
}

class _VmScreenshotState extends State<_VmScreenshot> {
  ui.Image? _image;
  String _loadedFor = '';

  @override
  void initState() {
    super.initState();
    _loadedFor = widget.vmDir;
    _load();
  }

  @override
  void didUpdateWidget(_VmScreenshot old) {
    super.didUpdateWidget(old);
    if (old.vmDir != widget.vmDir) {
      _loadedFor = widget.vmDir;
      _load();
    }
  }

  @override
  void dispose() {
    _image?.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final dir = Directory(widget.vmDir);
    if (!dir.existsSync()) {
      _setImage(null);
      return;
    }
    final pattern = RegExp(
      '^${RegExp.escape(p.basename(widget.vmDir))}'
      r'-\d{8}-\d{6}\.(ppm|png)$',
    );
    final shots =
        dir
            .listSync()
            .whereType<File>()
            .map((f) => f.path)
            .where((path) => pattern.hasMatch(p.basename(path)))
            .toList()
          ..sort();
    if (shots.isEmpty) {
      _setImage(null);
      return;
    }
    final path = shots.last;
    final bytes = await File(path).readAsBytes();
    ui.Image? image;
    if (path.endsWith('.ppm')) {
      image = await decodePpm(bytes);
    } else {
      final completer = Completer<ui.Image>();
      ui.decodeImageFromList(bytes, completer.complete);
      image = await completer.future;
    }
    _setImage(image);
  }

  void _setImage(ui.Image? image) {
    if (!mounted || widget.vmDir != _loadedFor) {
      image?.dispose();
      return;
    }
    final old = _image;
    _image = image;
    old?.dispose();
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Tooltip(
        message: context.t('Latest console screenshot'),
        child: Semantics(
          image: true,
          label: context.t('Latest console screenshot'),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: Container(
              decoration: BoxDecoration(
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: RawImage(image: image, width: 320, fit: BoxFit.fitWidth),
            ),
          ),
        ),
      ),
    );
  }
}
