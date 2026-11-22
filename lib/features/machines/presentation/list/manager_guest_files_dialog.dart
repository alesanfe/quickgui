part of 'manager.dart';

/// Guest filesystem browser (GAP-15): lists directories through the
/// guest agent (`ls -1AF`) and pulls files out via guest transfer —
/// read-only by construction, no host mounting, requires a running VM.
class _GuestFilesDialog extends StatefulWidget {
  const _GuestFilesDialog({
    required this.backend,
    required this.vm,
    required this.confPath,
  });
  final VirtualizationBackend backend;
  final String vm;
  final String confPath;

  @override
  State<_GuestFilesDialog> createState() => _GuestFilesDialogState();
}

class _GuestFilesDialogState extends State<_GuestFilesDialog> {
  String _dir = '/';
  List<String> _entries = const [];
  String? _error;
  bool _busy = false;
  // GUEST-02: batch selection — full guest paths of files and
  // directories chosen for a multi-file pull.
  final Set<String> _sel = {};
  String? _progress;
  // GUEST-05: write mode is opt-in per dialog open — read-only stays
  // the default; every destructive op confirms first.
  bool _writeMode = false;
  // DISP-03: cooperative cancel for batch pulls — the flag is
  // checked between files; a transfer already in flight finishes.
  bool _cancelPull = false;

  @override
  void initState() {
    super.initState();
    _list('/');
  }

  Future<void> _list(String dir) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.backend.guestExec(widget.confPath, [
        'ls',
        '-1AF',
        dir,
      ]);
      if (!mounted) return;
      if (r == null) {
        setState(() {
          _busy = false;
          _error = context.t('Guest agent not available');
        });
        return;
      }
      final out = r.stdout.trim();
      setState(() {
        _busy = false;
        _dir = dir;
        _entries = out.isEmpty
            ? const []
            : out.split('\n').where((e) => e.isNotEmpty).toList();
        if (r.exitCode != 0) _error = out;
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

  Future<void> _pull(String guestPath) => _pullPaths([guestPath]);

  /// GUEST-02: pulls one or more guest paths (files or directories)
  /// into a single picked destination — directories recurse through
  /// the agent's `ls`, existing local files ask before overwrite.
  Future<void> _pullPaths(List<String> paths) async {
    final dest = await FilePicker.getDirectoryPath(
      dialogTitle: context.t('Save to'),
    );
    if (dest == null || !mounted) return;
    setState(() {
      _busy = true;
      _progress = null;
      _cancelPull = false;
    });
    var sent = 0;
    var failed = 0;
    var overwrite = false;
    Future<void> pullOne(String guestPath, String localDir) async {
      if (!mounted || _cancelPull) return;
      final name = guestPath.endsWith('/')
          ? guestPath.substring(0, guestPath.length - 1).split('/').last
          : guestPath.split('/').last;
      final local = '$localDir/$name';
      if (guestPath.endsWith('/')) {
        // Directory: recurse — create the local dir, list remotely,
        // pull each entry.
        await Directory(local).create(recursive: true);
        final r = await widget.backend.guestExec(widget.confPath, [
          'ls',
          '-1AF',
          guestPath,
        ]);
        final out = r?.stdout.trim() ?? '';
        for (final e in out.split('\n').where((e) => e.isNotEmpty)) {
          if (_cancelPull) return;
          await pullOne('$guestPath$e', local);
        }
        return;
      }
      var force = overwrite;
      if (!force && File(local).existsSync()) {
        final ow = await _askOverwrite(name);
        if (ow != true) return;
        force = true;
        overwrite = true; // applies to the rest of the batch
      }
      setState(() => _progress = name);
      try {
        await widget.backend.guestTransfer(
          widget.confPath,
          push: false,
          localPath: local,
          guestPath: guestPath,
          force: force,
        );
        sent++;
      } catch (_) {
        failed++;
      }
    }

    try {
      for (final p in paths) {
        await pullOne(p, dest);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              _cancelPull
                  ? context.t(
                      'Cancelled — {0} file(s) saved to {1}',
                      args: [sent, dest],
                    )
                  : failed == 0
                  ? context.t('Saved to {0}', args: [dest])
                  : context.t('Saved {0}, failed: {1}', args: [sent, failed]),
            ),
          ),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _progress = null;
          _sel.clear();
        });
      }
    }
  }

  Future<bool?> _askOverwrite(String name) => showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(dialogContext.t('Overwrite {0}?', args: [name])),
      content: Text(
        dialogContext.t(
          'A file with that name exists locally. Overwrite applies to '
          'the rest of this transfer too.',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: Text(dialogContext.t('Skip')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: Text(dialogContext.t('Overwrite')),
        ),
      ],
    ),
  );

  // ------------------------------------------------------------------
  // GUEST-05: controlled write operations
  // ------------------------------------------------------------------

  /// Runs a guest-agent write command and refreshes the listing.
  /// argv elements are passed as separate arguments (no shell), so
  /// guest paths need no quoting.
  Future<void> _write(List<String> argv) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final r = await widget.backend.guestExec(widget.confPath, argv);
      if (!mounted) return;
      if (r == null) {
        setState(() => _error = context.t('Guest agent not available'));
        return;
      }
      if (r.exitCode != 0) {
        setState(
          () => _error = r.stderr.trim().isEmpty
              ? '${argv.first} failed (${r.exitCode})'
              : r.stderr.trim(),
        );
        return;
      }
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
      return;
    }
    await _list(_dir);
  }

  Future<void> _enableWriteMode() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.t('Enable write mode?')),
        content: Text(
          dialogContext.t(
            'Write mode lets you create folders, upload, rename and '
            'delete files inside the guest. Deletes are permanent — '
            'there is no trash.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.t('Enable')),
          ),
        ],
      ),
    );
    if (ok == true && mounted) setState(() => _writeMode = true);
  }

  Future<void> _mkdir() async {
    final name = await showValidatedTextDialog<VmNameError>(
      context: context,
      title: context.t('New folder in {0}', args: [_dir]),
      label: context.t('Folder name'),
      confirmLabel: context.t('Create'),
      initialValue: '',
      dirty: VmNameInput.dirty,
      message: (c, e) => e == VmNameError.empty ? c.t('Required') : null,
    );
    if (name == null || !mounted) return;
    final dir = _dir.endsWith('/') ? _dir : '$_dir/';
    await _write(['mkdir', '-p', '$dir${name.trim()}']);
  }

  Future<void> _rename(String guestPath) async {
    final current = guestPath.endsWith('/')
        ? guestPath.substring(0, guestPath.length - 1).split('/').last
        : guestPath.split('/').last;
    final name = await showValidatedTextDialog<VmNameError>(
      context: context,
      title: context.t('Rename {0}', args: [current]),
      label: context.t('New name'),
      confirmLabel: context.t('Rename'),
      initialValue: current,
      dirty: VmNameInput.dirty,
      message: (c, e) => e == VmNameError.empty ? c.t('Required') : null,
    );
    if (name == null || name.trim() == current || !mounted) return;
    final parent = _parent(guestPath);
    await _write([
      'mv',
      if (guestPath.endsWith('/'))
        guestPath.substring(0, guestPath.length - 1)
      else
        guestPath,
      '${parent.endsWith('/') ? parent : '$parent/'}${name.trim()}',
    ]);
  }

  Future<void> _delete(String guestPath) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(dialogContext.t('Delete {0}?', args: [guestPath])),
        content: Text(
          dialogContext.t(
            'This deletes the file permanently inside the guest — '
            'there is no trash.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(dialogContext.t('Cancel')),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(dialogContext.t('Delete')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await _write(['rm', '-rf', guestPath]);
  }

  /// Upload local files into the current guest directory.
  Future<void> _upload() async {
    final files = await FilePicker.pickFiles();
    if (files.isEmpty || !mounted) return;
    final dir = _dir.endsWith('/') ? _dir : '$_dir/';
    setState(() {
      _busy = true;
      _error = null;
    });
    var failed = 0;
    for (final f in files.where((f) => f.path != null)) {
      try {
        await widget.backend.guestTransfer(
          widget.confPath,
          push: true,
          localPath: f.path!,
          guestPath: '$dir${f.name}',
          force: true,
        );
      } catch (_) {
        failed++;
      }
      if (!mounted) return;
    }
    if (failed > 0) {
      setState(
        () =>
            _error = context.t('Failed to upload {0} file(s)', args: [failed]),
      );
    }
    await _list(_dir);
  }

  String _parent(String dir) {
    if (dir == '/') return '/';
    final trimmed = dir.endsWith('/') ? dir.substring(0, dir.length - 1) : dir;
    final i = trimmed.lastIndexOf('/');
    return i <= 0 ? '/' : trimmed.substring(0, i);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('Guest files — {0}', args: [widget.vm])),
    content: SizedBox(
      width: 480,
      height: 380,
      child: Column(
        children: [
          Row(
            children: [
              IconButton(
                tooltip: context.t('Up'),
                icon: labeledIcon(
                  const Icon(Icons.arrow_upward),
                  context.t('Up'),
                ),
                onPressed: _busy ? null : () => _list(_parent(_dir)),
              ),
              Expanded(
                child: Text(
                  _dir,
                  style: const TextStyle(fontFamily: 'monospace'),
                ),
              ),
              // GUEST-05: write mode is an explicit opt-in — the
              // browser opens read-only every time.
              IconButton(
                tooltip: _writeMode
                    ? context.t('Write mode: on')
                    : context.t('Read-only — enable write mode'),
                isSelected: _writeMode,
                icon: labeledIcon(
                  Icon(_writeMode ? Icons.edit : Icons.edit_off_outlined),
                  _writeMode
                      ? context.t('Write mode: on')
                      : context.t('Read-only — enable write mode'),
                ),
                onPressed: _writeMode
                    ? () => setState(() => _writeMode = false)
                    : _enableWriteMode,
              ),
              if (_busy)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
            ],
          ),
          if (_progress != null)
            Align(
              alignment: Alignment.centerLeft,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _progress!,
                      style: Theme.of(context).textTheme.bodySmall,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _cancelPull = true),
                    child: Text(context.t('Cancel')),
                  ),
                ],
              ),
            ),
          if (_writeMode)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  TextButton.icon(
                    icon: const Icon(
                      Icons.create_new_folder_outlined,
                      size: 18,
                    ),
                    label: Text(context.t('New folder')),
                    onPressed: _busy ? null : _mkdir,
                  ),
                  TextButton.icon(
                    icon: const Icon(Icons.upload_file, size: 18),
                    label: Text(context.t('Upload here')),
                    onPressed: _busy ? null : _upload,
                  ),
                ],
              ),
            ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ),
          Expanded(
            child: ListView(
              children: [
                for (final e in _entries)
                  Builder(
                    builder: (context) {
                      final full = '${_dir.endsWith('/') ? _dir : '$_dir/'}$e';
                      return ListTile(
                        dense: true,
                        leading: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: 24,
                              height: 24,
                              child: Checkbox(
                                value: _sel.contains(full),
                                onChanged: _busy
                                    ? null
                                    : (v) => setState(
                                        () => v == true
                                            ? _sel.add(full)
                                            : _sel.remove(full),
                                      ),
                              ),
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              e.endsWith('/')
                                  ? Icons.folder
                                  : Icons.insert_drive_file,
                              size: 18,
                            ),
                          ],
                        ),
                        title: Text(
                          e.endsWith('/') ? e.substring(0, e.length - 1) : e,
                          style: const TextStyle(fontFamily: 'monospace'),
                        ),
                        trailing: _writeMode
                            ? PopupMenuButton<String>(
                                iconSize: 18,
                                onSelected: (c) => switch (c) {
                                  'rename' => _rename(full),
                                  'delete' => _delete(full),
                                  _ => null,
                                },
                                itemBuilder: (context) => [
                                  PopupMenuItem(
                                    value: 'rename',
                                    child: Text(context.t('Rename')),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text(context.t('Delete')),
                                  ),
                                ],
                              )
                            : null,
                        onTap: _busy
                            ? null
                            : e.endsWith('/')
                            ? () => _list(full)
                            : () => _pull(full),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    ),
    actions: [
      if (_sel.isNotEmpty)
        FilledButton.tonal(
          onPressed: _busy ? null : () => _pullPaths(_sel.toList()),
          child: Text(context.t('Download {0} selected', args: [_sel.length])),
        ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('Close')),
      ),
    ],
  );
}
