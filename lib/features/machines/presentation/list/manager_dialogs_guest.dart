part of 'manager.dart';

/// Guest-agent dialog: exec/transfer/ping panels.
class _GuestAgentDialog extends StatefulWidget {
  const _GuestAgentDialog({
    required this.backend,
    required this.vm,
    required this.confPath,
    this.guestOs = '',
  });
  final VirtualizationBackend backend;
  final String vm;
  final String confPath;

  /// `guest_os` conf value — 'windows' switches the metrics verbs to
  /// PowerShell/CSV queries (GUEST-08); anything else keeps the
  /// Linux procps commands.
  final String guestOs;

  @override
  State<_GuestAgentDialog> createState() => _GuestAgentDialogState();
}

class _GuestAgentDialogState extends State<_GuestAgentDialog> {
  final _cmdCtrl = TextEditingController();
  final _localCtrl = TextEditingController();
  final _remoteCtrl = TextEditingController();
  bool _push = true;
  bool _busy = false;
  String? _output;

  @override
  void initState() {
    super.initState();
    _cmdCtrl.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _cmdCtrl.dispose();
    _localCtrl.dispose();
    _remoteCtrl.dispose();
    super.dispose();
  }

  String _unsupported() => context.t(
    'Unsupported — this Quickemu does not implement the guest verbs.',
  );

  /// Runs a read verb and renders the returned map (or the
  /// unsupported/null result) into the output area.
  Future<void> _report(Future<Map<String, dynamic>?> Function() call) async {
    setState(() {
      _busy = true;
      _output = null;
    });
    try {
      final data = await call();
      if (!mounted) return;
      setState(
        () => _output = data == null
            ? _unsupported()
            : data.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
      );
    } on AppFailure catch (e) {
      if (mounted) setState(() => _output = e.userMessage);
    } catch (e) {
      if (mounted) setState(() => _output = '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _exec() async {
    setState(() {
      _busy = true;
      _output = null;
    });
    try {
      final data = await widget.backend.guestExec(widget.confPath, [
        _cmdCtrl.text.trim(),
      ]);
      if (!mounted) return;
      if (data == null) {
        setState(() => _output = _unsupported());
        return;
      }
      final buf = StringBuffer('exit ${data.exitCode}\n');
      if (data.stdout.isNotEmpty) buf.write(data.stdout);
      if (data.stderr.isNotEmpty) buf.write(data.stderr);
      if (data.raw['truncated'] == true) buf.write('…\n(output truncated)');
      setState(() => _output = buf.toString().trim());
    } on AppFailure catch (e) {
      if (mounted) setState(() => _output = e.userMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// GUEST-08: Windows guests run the equivalent PowerShell query
  /// through a direct (non-shell) exec — `/bin/sh` does not exist
  /// there — and emit `ConvertTo-Csv` tables the domain parsers read.
  bool get _windows => widget.guestOs == 'windows';

  Future<GuestExecResult?> _ps(String script) => widget.backend.guestExec(
    widget.confPath,
    ['powershell', '-NoProfile', '-Command', script],
    shell: false,
  );

  Future<Map<String, dynamic>?> _psReport(
    String script,
    Map<String, dynamic>? Function(String) parse,
  ) async {
    final r = await _ps(script);
    if (r == null) return null;
    if (r.exitCode != 0) {
      return {'error': '${r.stdout}${r.stderr}'.trim()};
    }
    return parse(r.stdout) ?? {'output': r.stdout.trim()};
  }

  /// In-guest memory via `free -k` (Linux) / `Win32_OperatingSystem`
  /// (Windows) — the read-verbs surface the raw envelope when the
  /// guest lacks procps or the WMI class.
  Future<Map<String, dynamic>?> _memReport() async {
    if (_windows) {
      return await _psReport(
        'Get-CimInstance Win32_OperatingSystem | Select-Object '
        'TotalVisibleMemorySize,FreePhysicalMemory | '
        'ConvertTo-Csv -NoTypeInformation',
        parseWinMemCsv,
      );
    }
    final linuxOnly = context.t(
      'guest `free` is Linux-only — other guests report through their own tooling',
    );
    final r = await widget.backend.guestExec(widget.confPath, ['free', '-k']);
    if (r == null) return null;
    if (r.exitCode != 0) {
      return {'error': '${r.stdout}${r.stderr}'.trim(), 'note': linuxOnly};
    }
    final parsed = parseFreeK(r.stdout);
    if (parsed == null) return {'output': r.stdout.trim()};
    return {for (final e in parsed.entries) e.key: formatBytes(e.value)};
  }

  /// In-guest filesystem usage via `df -kT` (Linux) / fixed
  /// `Win32_LogicalDisk` rows (Windows).
  Future<Map<String, dynamic>?> _fsReport() async {
    if (_windows) {
      return await _psReport(
        'Get-CimInstance Win32_LogicalDisk -Filter "DriveType=3" | '
        'Select-Object DeviceID,Size,FreeSpace | '
        'ConvertTo-Csv -NoTypeInformation',
        (out) {
          final rows = parseWinDiskCsv(out);
          if (rows == null) return null;
          return {
            for (final row in rows)
              row.device:
                  '${formatBytes(row.used)} / ${formatBytes(row.total)}'
                  ' — ${formatBytes(row.free)} free',
          };
        },
      );
    }
    final r = await widget.backend.guestExec(widget.confPath, ['df', '-kT']);
    if (r == null) return null;
    if (r.exitCode != 0) {
      return {'error': '${r.stdout}${r.stderr}'.trim()};
    }
    final rows = parseDfKT(r.stdout);
    if (rows == null) return {'output': r.stdout.trim()};
    return {
      for (final row in rows)
        '${row.mount} (${row.fstype})':
            '${formatBytes(row.used)} / ${formatBytes(row.total)}'
            ' — ${formatBytes(row.avail)} free',
    };
  }

  /// In-guest load average and process count via `/proc/loadavg`
  /// (Linux) / `Win32_Processor` load% + process count (Windows).
  Future<Map<String, dynamic>?> _loadReport() async {
    if (_windows) {
      return await _psReport(
        "Get-CimInstance Win32_Processor | Select-Object "
        "LoadPercentage, @{n='Processes';e={(Get-Process).Count}} | "
        'ConvertTo-Csv -NoTypeInformation',
        parseWinLoadCsv,
      );
    }
    final r = await widget.backend.guestExec(widget.confPath, [
      'cat',
      '/proc/loadavg',
    ]);
    if (r == null) return null;
    if (r.exitCode != 0) {
      return {'error': '${r.stdout}${r.stderr}'.trim()};
    }
    return parseLoadavg(r.stdout) ?? {'output': r.stdout.trim()};
  }

  /// Top guest processes by CPU via `ps aux` (Linux) / `Get-Process`
  /// top-15 (Windows).
  Future<Map<String, dynamic>?> _procReport() async {
    if (_windows) {
      return await _psReport(
        'Get-Process | Sort-Object CPU -Descending | Select-Object '
        '-First 15 Name,Id,CPU,WorkingSet64 | '
        'ConvertTo-Csv -NoTypeInformation',
        (out) {
          final procs = parseWinProcCsv(out);
          if (procs == null) return null;
          return {
            for (final p in procs)
              '${p.name} (pid ${p.pid})':
                  'cpu ${p.cpu}s · ${formatBytes(p.workingSet)}',
          };
        },
      );
    }
    final r = await widget.backend.guestExec(widget.confPath, [
      'ps',
      'aux',
      '--sort=-%cpu',
    ]);
    if (r == null) return null;
    if (r.exitCode != 0) {
      return {'error': '${r.stdout}${r.stderr}'.trim()};
    }
    final procs = parsePsAux(r.stdout);
    if (procs == null) return {'output': r.stdout.trim()};
    return {
      for (final p in procs)
        '${p.command} (pid ${p.pid})':
            'cpu ${p.cpu}% · mem ${p.mem}% · ${p.user}',
    };
  }

  Future<void> _power(String action) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Guest {0}', args: [action])),
        content: Text(
          context.t(
            'Ask the guest to {0} via the agent (ACPI fallback when absent)?',
            args: [action],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('Confirm')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _output = null;
    });
    try {
      final r = await widget.backend.guestPower(widget.confPath, action);
      if (!mounted) return;
      setState(
        () => _output = r.exitCode == 0
            ? '${r.stdout}'.trim()
            : '${context.t('Error')}: ${r.stderr}${r.stdout}'.trim(),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Read-verb button — disabled while a call is in flight.
  Widget _reportButton(
    String label,
    Future<Map<String, dynamic>?> Function() call,
  ) {
    return TextButton(
      onPressed: _busy ? null : () => _report(call),
      // [label] arrives already translated — literals at the call
      // sites so the extractor sees them.
      child: Text(label),
    );
  }

  /// Scrollable output area for the last verb result.
  Widget _outputArea() {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Container(
        width: double.infinity,
        constraints: const BoxConstraints(maxHeight: 180),
        padding: const EdgeInsets.all(8),
        color: Theme.of(context).colorScheme.surfaceContainerHighest,
        child: SingleChildScrollView(
          child: SelectableText(
            _output!,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
      ),
    );
  }

  /// GUEST-07: probes the guest for a package manager and
  /// spice-vdagent, then offers the matching install command.
  /// qemu-guest-agent runs as root, so guest-exec needs no sudo.
  Future<void> _checkTools() async {
    setState(() {
      _busy = true;
      _output = null;
    });
    try {
      final pm = await widget.backend.guestExec(widget.confPath, [
        'sh',
        '-c',
        r'for p in apt-get dnf pacman apk zypper; do command -v $p && break; done',
      ]);
      if (!mounted) return;
      final pmPath = '${pm?.stdout}'.trim();
      final vd = await widget.backend.guestExec(widget.confPath, [
        'sh',
        '-c',
        'command -v spice-vdagent',
      ]);
      if (!mounted) return;
      final installed = vd != null && vd.exitCode == 0;
      setState(() {
        _output = pmPath.isEmpty
            ? context.t('No supported package manager found in the guest')
            : '${context.t('Package manager')}: $pmPath\n'
                  'spice-vdagent: '
                  '${installed ? context.t('installed') : context.t('missing')}';
      });
    } on AppFailure catch (e) {
      if (mounted) setState(() => _output = e.userMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _installTools() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Install guest tools?')),
        content: Text(
          context.t(
            'Installs spice-vdagent and qemu-guest-agent with the '
            'guest package manager (apt, dnf, pacman, apk or zypper). '
            'Needs network access inside the guest.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('Install')),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _busy = true;
      _output = null;
    });
    try {
      const script =
          'if command -v apt-get >/dev/null; then'
          ' apt-get update -qq && apt-get install -y spice-vdagent qemu-guest-agent;'
          ' elif command -v dnf >/dev/null; then'
          ' dnf install -y spice-vdagent qemu-guest-agent;'
          ' elif command -v pacman >/dev/null; then'
          ' pacman -Sy --noconfirm spice-vdagent qemu-guest-agent;'
          ' elif command -v apk >/dev/null; then'
          ' apk add spice-vdagent qemu-guest-agent;'
          ' elif command -v zypper >/dev/null; then'
          ' zypper -n install spice-vdagent qemu-guest-agent;'
          ' else echo "no supported package manager"; exit 1; fi';
      final r = await widget.backend.guestExec(widget.confPath, [
        'sh',
        '-c',
        script,
      ]);
      if (!mounted) return;
      if (r == null) {
        setState(() => _output = _unsupported());
        return;
      }
      final buf = StringBuffer('exit ${r.exitCode}\n');
      if (r.stdout.isNotEmpty) buf.write(r.stdout);
      if (r.stderr.isNotEmpty) buf.write(r.stderr);
      setState(() => _output = buf.toString().trim());
    } on AppFailure catch (e) {
      if (mounted) setState(() => _output = e.userMessage);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Push/pull selector and the local+guest path fields for Transfer.
  Widget _transferSection() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 8),
        Row(
          children: [
            ChoiceChip(
              label: Text(context.t('Push (to guest)')),
              selected: _push,
              onSelected: (_) => setState(() => _push = true),
            ),
            const SizedBox(width: 8),
            ChoiceChip(
              label: Text(context.t('Pull (from guest)')),
              selected: !_push,
              onSelected: (_) => setState(() => _push = false),
            ),
          ],
        ),
        TextField(
          controller: _localCtrl,
          autofocus: true,
          decoration: InputDecoration(
            labelText: context.t('Local path'),
            isDense: true,
          ),
        ),
        TextField(
          controller: _remoteCtrl,
          decoration: InputDecoration(
            labelText: context.t('Guest path'),
            isDense: true,
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.t('Guest agent — {0}', args: [widget.vm])),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                _reportButton(
                  context.t('Ping'),
                  () async =>
                      (await widget.backend.guestPing(widget.confPath))?.raw,
                ),
                _reportButton(
                  context.t('Info'),
                  () async =>
                      (await widget.backend.guestInfo(widget.confPath))?.raw,
                ),
                _reportButton(
                  context.t('Freeze status'),
                  () async => (await widget.backend.guestFsFreeze(
                    widget.confPath,
                    'status',
                  ))?.raw,
                ),
                _reportButton(
                  context.t('Freeze'),
                  () async => (await widget.backend.guestFsFreeze(
                    widget.confPath,
                    'freeze',
                  ))?.raw,
                ),
                _reportButton(
                  context.t('Thaw'),
                  () async => (await widget.backend.guestFsFreeze(
                    widget.confPath,
                    'thaw',
                  ))?.raw,
                ),
                _reportButton(context.t('Guest memory'), _memReport),
                _reportButton(context.t('Guest disks'), _fsReport),
                _reportButton(context.t('Guest load'), _loadReport),
                _reportButton(context.t('Guest processes'), _procReport),
              ],
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ActionChip(
                  avatar: const Icon(Icons.fact_check_outlined, size: 16),
                  label: Text(context.t('Check guest tools')),
                  onPressed: _busy ? null : _checkTools,
                ),
                ActionChip(
                  avatar: const Icon(Icons.download, size: 16),
                  label: Text(context.t('Install guest tools')),
                  onPressed: _busy ? null : _installTools,
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _cmdCtrl,
              decoration: InputDecoration(
                labelText: context.t('Command to run in the guest'),
                isDense: true,
              ),
              onSubmitted: (_) =>
                  _cmdCtrl.text.trim().isNotEmpty ? _exec() : null,
            ),
            _transferSection(),
            if (_output != null) _outputArea(),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed:
            _busy ||
                _localCtrl.text.trim().isEmpty ||
                _remoteCtrl.text.trim().isEmpty
            ? null
            : () => _report(
                () async => (await widget.backend.guestTransfer(
                  widget.confPath,
                  push: _push,
                  localPath: _localCtrl.text.trim(),
                  guestPath: _remoteCtrl.text.trim(),
                ))?.raw,
              ),
        child: Text(context.t('Transfer')),
      ),
      TextButton(
        onPressed: _busy || _cmdCtrl.text.trim().isEmpty ? null : _exec,
        child: Text(context.t('Run')),
      ),
      TextButton(
        onPressed: _busy ? null : () => _power('shutdown'),
        child: Text(context.t('Shutdown')),
      ),
      TextButton(
        onPressed: _busy ? null : () => _power('reboot'),
        child: Text(context.t('Reboot')),
      ),
      TextButton(
        onPressed: _busy ? null : () => _power('halt'),
        child: Text(context.t('Halt')),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.t('Close')),
      ),
    ],
  );
}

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
    final dest = await FilePicker.getDirectoryPath(
      dialogTitle: context.t('Save to'),
    );
    if (dest == null || !mounted) return;
    setState(() => _busy = true);
    var ok = 0;
    var failed = 0;
    for (final name in _sel) {
      final r = await widget.backend.offlineDiskPull(
        widget.diskPath,
        _join(name),
        dest,
        device: _device,
      );
      r.exitCode == 0 ? ok++ : failed++;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sel.clear();
    });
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
              IconButton(
                icon: labeledIcon(
                  const Icon(Icons.arrow_upward, size: 18),
                  context.t('Up'),
                ),
                tooltip: context.t('Up'),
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
