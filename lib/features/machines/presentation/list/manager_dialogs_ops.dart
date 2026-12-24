part of 'manager.dart';

/// Hotplug (usb/disk) and move/rename dialogs.
class _HotplugDialog extends StatefulWidget {
  const _HotplugDialog({
    required this.backend,
    required this.vm,
    required this.confPath,
    this.detectUsbDevices,
    this.usbBusyIds,
  });
  final VirtualizationBackend backend;
  final String vm;
  final String confPath;

  /// Enumerates the host's USB devices `(vendorId, productId, label)`
  /// for the guided picker (DISP-08) — nobody types IDs from memory.
  final Future<List<({String vendorId, String productId, String label})>>
  Function()?
  detectUsbDevices;

  /// `vendor:product` ids already claimed by running VMs — the picker
  /// shows them as unavailable instead of letting the attach fail.
  final Future<Set<String>> Function()? usbBusyIds;

  @override
  State<_HotplugDialog> createState() => _HotplugDialogState();
}

class _HotplugDialogState extends State<_HotplugDialog> {
  final _usbCtrl = TextEditingController();
  final _diskCtrl = TextEditingController();
  final _unplugCtrl = TextEditingController();
  bool _busy = false;
  bool _persist = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    // Rebuild so the action buttons enable/disable as fields change —
    // without a listener they stay disabled forever.
    _usbCtrl.addListener(() => setState(() {}));
    _diskCtrl.addListener(() => setState(() {}));
    _unplugCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _usbCtrl.dispose();
    _diskCtrl.dispose();
    _unplugCtrl.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = presentedFailureMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Guided USB attach (DISP-08): lists the host's devices with
  /// webcam-like labels first — passthrough detaches the device from
  /// the host while the VM holds it.
  Future<void> _pickUsbDevice() async {
    final detect = widget.detectUsbDevices;
    if (detect == null) return;
    setState(() => _busy = true);
    List<({String vendorId, String productId, String label})> devices;
    Set<String> busy = const {};
    try {
      devices = await detect();
      busy = await widget.usbBusyIds?.call() ?? const {};
    } catch (_) {
      devices = const [];
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (devices.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            context.t('No USB devices found — is lsusb installed?'),
          ),
        ),
      );
      return;
    }
    final sorted = webcamsFirst(devices, (d) => d.label);
    final picked = await showDialog<({String vendorId, String productId})>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text(dialogContext.t('Select a device to attach')),
        children: [
          for (final d in sorted)
            SimpleDialogOption(
              onPressed:
                  busy.contains('${d.vendorId}:${d.productId}'.toLowerCase())
                  ? null
                  : () => Navigator.pop(dialogContext, (
                      vendorId: d.vendorId,
                      productId: d.productId,
                    )),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          d.label.isEmpty
                              ? dialogContext.t('Unknown device')
                              : d.label,
                        ),
                        Text(
                          '${d.vendorId}:${d.productId}',
                          style: Theme.of(dialogContext).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  if (busy.contains(
                    '${d.vendorId}:${d.productId}'.toLowerCase(),
                  ))
                    Text(
                      dialogContext.t('In use'),
                      style: Theme.of(dialogContext).textTheme.labelSmall
                          ?.copyWith(
                            color: Theme.of(dialogContext).colorScheme.error,
                          ),
                    )
                  else if (looksLikeWebcam(d.label))
                    Text(
                      dialogContext.t('Likely webcam'),
                      style: Theme.of(dialogContext).textTheme.labelSmall,
                    ),
                ],
              ),
            ),
        ],
      ),
    );
    if (picked == null || !mounted) return;
    _usbCtrl.text = '${picked.vendorId}:${picked.productId}';
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('Hotplug — {0}', args: [widget.vm])),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('${context.t('Error')}: $_error'),
            ),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _usbCtrl,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: context.t('USB device (id or path)'),
                    isDense: true,
                  ),
                ),
              ),
              if (widget.detectUsbDevices != null)
                LabeledIconButton(
                  icon: Icons.usb,
                  label: context.t('Detect on this host'),
                  onPressed: _busy ? null : _pickUsbDevice,
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _diskCtrl,
            decoration: InputDecoration(
              labelText: context.t('Disk image path'),
              isDense: true,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _unplugCtrl,
            decoration: InputDecoration(
              labelText: context.t('Detach device id'),
              isDense: true,
            ),
          ),
          DenseCheckboxTile(
            title: Text(context.t('Persist to config')),
            subtitle: Text(
              context.t(
                'Records the attached device in the VM configuration (--persist).',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            value: _persist,
            onChanged: (v) => setState(() => _persist = v ?? false),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy || _unplugCtrl.text.trim().isEmpty
            ? null
            : () => _run(
                () => widget.backend.hotunplug(
                  widget.confPath,
                  _unplugCtrl.text.trim(),
                ),
              ),
        child: Text(context.t('Detach')),
      ),
      TextButton(
        onPressed: _busy || _usbCtrl.text.trim().isEmpty
            ? null
            : () => _run(
                () => widget.backend.hotplugUsb(
                  widget.confPath,
                  _usbCtrl.text.trim(),
                  persist: _persist,
                ),
              ),
        child: Text(context.t('Attach USB')),
      ),
      TextButton(
        onPressed: _busy || _diskCtrl.text.trim().isEmpty
            ? null
            : () => _run(
                () => widget.backend.hotplugDisk(
                  widget.confPath,
                  _diskCtrl.text.trim(),
                  persist: _persist,
                ),
              ),
        child: Text(context.t('Attach disk')),
      ),
      TextButton(
        onPressed: _busy
            ? null
            : () => _run(() => widget.backend.diskCompact(widget.confPath)),
        child: Text(context.t('Compact disk')),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('Close')),
      ),
    ],
  );
}

/// Move (`--move <dir>`) or rename (`--rename <name>`) the VM — the
/// backend performs the filesystem surgery safely.
class _MoveRenameDialog extends StatefulWidget {
  const _MoveRenameDialog({
    required this.backend,
    required this.vm,
    required this.confPath,
    required this.onChanged,
    this.onMoved,
    this.onRenamed,
    this.pools = const [],
  });
  final VirtualizationBackend backend;
  final String vm;
  final String confPath;
  final VoidCallback onChanged;

  /// Called with the target directory after a successful move, and
  /// with the new name after a successful rename — lets the caller
  /// migrate per-VM state (tags, lock, SSH fields, side files).
  final ValueChanged<String>? onMoved;
  final ValueChanged<String>? onRenamed;

  /// STO-04: registered storage pools offered as move targets.
  final List<LibraryPool> pools;

  @override
  State<_MoveRenameDialog> createState() => _MoveRenameDialogState();
}

class _MoveRenameDialogState extends State<_MoveRenameDialog> {
  final _dirCtrl = TextEditingController();
  final _nameCtrl = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _dirCtrl.addListener(() => setState(() {}));
    _nameCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _dirCtrl.dispose();
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      widget.onChanged();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) setState(() => _error = presentedFailureMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('Move / Rename — {0}', args: [widget.vm])),
    content: SizedBox(
      width: 420,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text('${context.t('Error')}: $_error'),
            ),
          TextField(
            controller: _dirCtrl,
            decoration: InputDecoration(
              labelText: context.t('Move to directory'),
              isDense: true,
            ),
          ),
          if (widget.pools.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: DropdownButtonFormField<String>(
                decoration: InputDecoration(
                  labelText: context.t('Or pick a pool'),
                  isDense: true,
                ),
                isExpanded: true,
                items: [
                  for (final pool in widget.pools)
                    DropdownMenuItem(
                      value: pool.path,
                      child: Text(
                        '${pool.name} — ${pool.path}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (v) {
                  if (v != null) _dirCtrl.text = v;
                },
              ),
            ),
          const SizedBox(height: 8),
          TextField(
            controller: _nameCtrl,
            decoration: InputDecoration(
              labelText: context.t('Rename to'),
              isDense: true,
            ),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy || _dirCtrl.text.trim().isEmpty
            ? null
            : () => _run(() async {
                final dir = _dirCtrl.text.trim();
                await widget.backend.moveVm(widget.confPath, dir);
                widget.onMoved?.call(dir);
              }),
        child: Text(context.t('Move')),
      ),
      TextButton(
        onPressed: _busy || _nameCtrl.text.trim().isEmpty
            ? null
            : () => _run(() async {
                final name = _nameCtrl.text.trim();
                await widget.backend.renameVm(widget.confPath, name);
                widget.onRenamed?.call(name);
              }),
        child: Text(context.t('Rename')),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('Close')),
      ),
    ],
  );
}

/// QEMU Guest Agent console (`quickemu guest …`): liveness, guest OS
/// facts, in-guest command execution, file transfer, filesystem
/// freeze and graceful power actions. Verbs that predate the backend
/// surface as "unsupported" rather than errors.
