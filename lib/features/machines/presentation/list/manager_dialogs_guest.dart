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
    final confirmed = await showConfirmDialog(
      context,
      title: context.t('Guest {0}', args: [action]),
      message: context.t(
        'Ask the guest to {0} via the agent (ACPI fallback when absent)?',
        args: [action],
      ),
      confirmLabel: context.t('Confirm'),
    );
    if (!confirmed || !mounted) return;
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
    final ok = await showConfirmDialog(
      context,
      title: context.t('Install guest tools?'),
      message: context.t(
        'Installs spice-vdagent and qemu-guest-agent with the '
        'guest package manager (apt, dnf, pacman, apk or zypper). '
        'Needs network access inside the guest.',
      ),
      confirmLabel: context.t('Install'),
    );
    if (!ok || !mounted) return;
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
