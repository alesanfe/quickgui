part of 'manager.dart';

/// GUEST-03: offline disk browser for a *stopped* VM — reads the
/// primary disk through libguestfs (`virt-ls`/`virt-copy-out`) so the
/// image is never mounted writable on the host. Reachable only when
/// the tools are installed (the caller probes first).
class _OfflineDiskDialog extends StatefulWidget {
  const _OfflineDiskDialog({
    required this.backend,
    required this.vm,
    required this.diskPath,
  });
  final VirtualizationBackend backend;
  final String vm;
  final String diskPath;

  @override
  State<_OfflineDiskDialog> createState() => _OfflineDiskDialogState();
}

class _OfflineDiskDialogState extends State<_OfflineDiskDialog> {
  String _dir = '/';
  List<OfflineEntry> _entries = const [];
  String? _error;
  bool _busy = false;
  final Set<String> _sel = {};
  // Filesystem devices reported by virt-filesystems — a picker only
  // shows when the disk carries more than one (multi-boot, LVM).
  List<String> _partitions = const [];
  String? _device;

  @override
  void initState() {
    super.initState();
    _probePartitions();
  }

  /// `virt-filesystems` is best-effort: no answer just means the
  /// partition picker stays hidden and libguestfs picks the root.
  Future<void> _probePartitions() async {
    try {
      final r = await widget.backend.offlineDiskPartitions(widget.diskPath);
      if (!mounted || r.exitCode != 0) return await _list('/');
      final parts = '${r.stdout}'
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.startsWith('/dev/'))
          .toList();
      setState(() {
        _partitions = parts;
        _device = parts.firstOrNull;
      });
      _list('/');
    } catch (_) {
      _list('/');
    }
  }

  String _join(String name) => _dir == '/' ? '/$name' : '$_dir/$name';

  String get _parent {
    final i = _dir.lastIndexOf('/');
    return i <= 0 ? '/' : _dir.substring(0, i);
  }

  Future<void> _list(String dir) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.backend.offlineDiskList(
        widget.diskPath,
        dir,
        device: _device,
      );
      if (!mounted) return;
      if (r.exitCode != 0) {
        setState(() {
          _busy = false;
          _error = '${r.stderr}${r.stdout}'.trim();
        });
        return;
      }
      final entries = parseVirtLs('${r.stdout}') ?? const [];
      setState(() {
        _busy = false;
        _dir = dir;
        _sel.clear();
        _entries = [
          ...entries.where((e) => e.isDir),
          ...entries.where((e) => !e.isDir),
        ];
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '$e';
        });
      }
    }
  }

  /// Extracts the selected guest paths into a picked host folder —
  /// `virt-copy-out` handles directories recursively itself.
  Future<void> _extract() async {
    final String? dest;
    try {
      dest = await FilePicker.getDirectoryPath(
        dialogTitle: context.t('Save to'),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
      return;
    }
    if (dest == null || !mounted) return;
    setState(() => _busy = true);
    var ok = 0;
    var failed = 0;
    try {
      for (final name in _sel) {
        final r = await widget.backend.offlineDiskPull(
          widget.diskPath,
          _join(name),
          dest,
          device: _device,
        );
        r.exitCode == 0 ? ok++ : failed++;
      }
    } catch (_) {
      // Mid-loop failure: everything not yet pulled counts as failed.
      failed = _sel.length - ok;
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _sel.clear();
        });
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          failed == 0
              ? context.t('Saved to {0}', args: [dest])
              : context.t('Saved {0}, failed: {1}', args: [ok, failed]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('Disk contents — {0}', args: [widget.vm])),
    content: SizedBox(
      width: 480,
      height: 380,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (_partitions.length > 1)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: DropdownButtonFormField<String>(
                initialValue: _device,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.t('Filesystem'),
                  isDense: true,
                ),
                items: [
                  for (final part in _partitions)
                    DropdownMenuItem(value: part, child: Text(part)),
                ],
                onChanged: _busy
                    ? null
                    : (v) {
                        if (v == null || v == _device) return;
                        setState(() => _device = v);
                        _list('/');
                      },
              ),
            ),
          Row(
            children: [
              LabeledIconButton(
                icon: Icons.arrow_upward,
                label: context.t('Up'),
                iconSize: 18,
                onPressed: _dir == '/' || _busy ? null : () => _list(_parent),
              ),
              Expanded(
                child: SelectableText(
                  _dir,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (_busy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                _error!,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.error,
                  fontSize: 12,
                ),
              ),
            ),
          Expanded(
            child: _entries.isEmpty && !_busy
                ? Center(
                    child: Text(
                      context.t('Empty directory'),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  )
                : ListView.builder(
                    itemCount: _entries.length,
                    itemBuilder: (context, i) {
                      final e = _entries[i];
                      final selected = _sel.contains(e.name);
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          e.isDir
                              ? Icons.folder
                              : e.isLink
                              ? Icons.link
                              : Icons.insert_drive_file,
                          size: 18,
                        ),
                        title: Text(e.name),
                        trailing: e.isDir
                            ? null
                            : Checkbox(
                                value: selected,
                                onChanged: _busy
                                    ? null
                                    : (_) => setState(
                                        () => selected
                                            ? _sel.remove(e.name)
                                            : _sel.add(e.name),
                                      ),
                              ),
                        onTap: _busy
                            ? null
                            : e.isDir
                            ? () => _list(_join(e.name))
                            : () => setState(
                                () => selected
                                    ? _sel.remove(e.name)
                                    : _sel.add(e.name),
                              ),
                      );
                    },
                  ),
          ),
        ],
      ),
    ),
    actions: [
      if (_sel.isNotEmpty)
        FilledButton.tonal(
          onPressed: _busy ? null : _extract,
          child: Text(context.t('Extract {0} selected', args: [_sel.length])),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('Close')),
      ),
    ],
  );
}
