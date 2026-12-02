// Field sections of the custom-check dialog — split out of
// automation_form_checks_dialog.dart. Same library (`part of`
// automation_page), extension on the dialog State so the ~20
// controllers stay private to the widget.
// Extension members on _CustomCheckDialogState are part of the
// same library; `setState` is @protected on State and the analyzer
// does not treat extension code as State instance members.
// ignore_for_file: invalid_use_of_protected_member
part of 'automation_page.dart';

extension on _CustomCheckDialogState {
  /// Type-conditional parameter fields — one cluster per check kind.

  List<Widget> _typeFields() => [
    if (_type == 'command') ...[
      TextField(
        controller: _run,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.t('Command (runs in guest over SSH)'),
          hintText: 'systemctl is-active docker',
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _expect,
        decoration: InputDecoration(
          labelText: context.t('Expect (optional substring)'),
          hintText: context.t('leave empty = exit code 0 only'),
        ),
      ),
    ] else if (_type == 'manual') ...[
      TextField(
        controller: _run,
        onChanged: (_) => setState(() {}),
        maxLines: 3,
        decoration: InputDecoration(
          labelText: context.t('Instructions (human review — never executed)'),
          hintText: context.t('e.g. Verify GRUB shows the right boot entries'),
        ),
      ),
    ] else if (_type == 'service') ...[
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _param,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: context.t('Service name'),
                hintText: 'ssh',
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _serviceState,
              decoration: InputDecoration(
                labelText: context.t('Expected state'),
              ),
              items: const [
                DropdownMenuItem(value: 'active', child: Text('active')),
                DropdownMenuItem(value: 'enabled', child: Text('enabled')),
              ],
              onChanged: (v) => setState(() => _serviceState = v ?? 'active'),
            ),
          ),
        ],
      ),
    ] else if (_type == 'file') ...[
      TextField(
        controller: _param,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.t('Path'),
          hintText: '/etc/machine-id',
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _param2,
              decoration: InputDecoration(
                labelText: context.t('Contains (optional substring)'),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: TextField(
              controller: _port,
              decoration: InputDecoration(
                labelText: context.t('Mode (opt.)'),
                hintText: '0644',
              ),
            ),
          ),
        ],
      ),
    ] else if (_type == 'port') ...[
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _param,
              decoration: InputDecoration(
                labelText: context.t('Host (empty = 127.0.0.1)'),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: TextField(
              controller: _port,
              onChanged: (_) => setState(() {}),
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: context.t('Port'),
                hintText: '8080',
              ),
            ),
          ),
        ],
      ),
    ] else if (_type == 'http') ...[
      TextField(
        controller: _param,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.t('URL'),
          hintText: 'https://localhost/health',
        ),
      ),
    ] else if (_type == 'package') ...[
      TextField(
        controller: _param,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.t('Package name'),
          hintText: 'qemu-guest-agent',
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _expect,
        decoration: InputDecoration(
          labelText: context.t('Expected version substring (optional)'),
        ),
      ),
    ] else if (_type == 'process') ...[
      TextField(
        controller: _param,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.t('Process pattern (pgrep -f)'),
          hintText: 'sshd',
        ),
      ),
    ] else if (_type == 'metric') ...[
      Row(
        children: [
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<String>(
              initialValue: _metric,
              decoration: InputDecoration(labelText: context.t('Metric')),
              items: [
                for (final m in const [
                  'cpu-count',
                  'mem-total-mb',
                  'mem-avail-mb',
                  'disk-free-pct',
                  'inode-free-pct',
                  'load1',
                ])
                  DropdownMenuItem(value: m, child: Text(m)),
              ],
              onChanged: (v) => setState(() => _metric = v ?? 'disk-free-pct'),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 92,
            child: DropdownButtonFormField<String>(
              initialValue: _op,
              decoration: InputDecoration(labelText: context.t('Op')),
              items: [
                for (final o in const ['<', '<=', '>', '>=', '==', '!='])
                  DropdownMenuItem(value: o, child: Text(o)),
              ],
              onChanged: (v) => setState(() => _op = v ?? '>'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _metricValue,
              onChanged: (_) => setState(() {}),
              keyboardType: TextInputType.number,
              decoration: InputDecoration(labelText: context.t('Threshold')),
            ),
          ),
        ],
      ),
    ] else if (_type == 'tcp') ...[
      // Host-side dial — reaches the forwarded port even
      // when guest SSH is not up yet.
      Row(
        children: [
          Expanded(
            child: TextField(
              controller: _param,
              decoration: InputDecoration(
                labelText: context.t('Host (empty = 127.0.0.1)'),
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 110,
            child: TextField(
              controller: _port,
              onChanged: (_) => setState(() {}),
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: context.t('Port (0 = SSH)'),
                hintText: '0',
              ),
            ),
          ),
        ],
      ),
    ] else if (_type == 'binary') ...[
      TextField(
        controller: _param,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.t('Binary (command -v probe)'),
          hintText: 'nmap',
        ),
      ),
      const SizedBox(height: 8),
      Text(
        context.t(
          'Presence atom — installs the binary via the '
          'package manager when absent.',
        ),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ] else if (_type == 'mount') ...[
      TextField(
        controller: _param,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.t('Mountpoint'),
          hintText: '/mnt/data',
        ),
      ),
    ] else if (_type == 'listener') ...[
      TextField(
        controller: _port,
        onChanged: (_) => setState(() {}),
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: context.t('Local listening port'),
          hintText: '8443',
        ),
      ),
    ] else if (_type == 'dns') ...[
      TextField(
        controller: _param,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.t('Hostname to resolve'),
          hintText: 'db.internal',
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _expect,
        decoration: InputDecoration(
          labelText: context.t('Expected address substring (optional)'),
        ),
      ),
    ] else if (_type == 'version') ...[
      TextField(
        controller: _param,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.t('Binary'),
          hintText: 'docker',
        ),
      ),
      const SizedBox(height: 12),
      Row(
        children: [
          SizedBox(
            width: 92,
            child: DropdownButtonFormField<String>(
              initialValue: _op,
              decoration: InputDecoration(labelText: context.t('Op')),
              items: [
                for (final o in const ['<', '<=', '>', '>=', '==', '!='])
                  DropdownMenuItem(value: o, child: Text(o)),
              ],
              onChanged: (v) => setState(() => _op = v ?? '>'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: TextField(
              controller: _expect,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: context.t('Version (e.g. 20.10)'),
              ),
            ),
          ),
        ],
      ),
    ] else if (_type == 'log') ...[
      TextField(
        controller: _param,
        decoration: InputDecoration(
          labelText: context.t('Journal unit (optional)'),
          hintText: 'nginx.service',
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _metricValue,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(
          labelText: context.t('Window in seconds (0 = last 10 min)'),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        context.t(
          'Fails when the journal holds error-level '
          'entries inside the window.',
        ),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ] else if (_type == 'sysctl') ...[
      TextField(
        controller: _param,
        onChanged: (_) => setState(() {}),
        decoration: InputDecoration(
          labelText: context.t('Kernel knob (sysctl -n)'),
          hintText: 'vm.swappiness',
        ),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _expect,
        decoration: InputDecoration(
          labelText: context.t('Expected value substring (optional)'),
        ),
      ),
    ] else if (_type == 'derive') ...[
      DropdownButtonFormField<String>(
        initialValue: _deriveName,
        decoration: InputDecoration(labelText: context.t('Archetype')),
        items: const [
          DropdownMenuItem(value: 'tool', child: Text('tool')),
          DropdownMenuItem(value: 'service', child: Text('service')),
          DropdownMenuItem(value: 'daemon', child: Text('daemon')),
          DropdownMenuItem(value: 'web-service', child: Text('web-service')),
          DropdownMenuItem(value: 'mount', child: Text('mount')),
        ],
        onChanged: (v) => setState(() => _deriveName = v ?? 'tool'),
      ),
      if (_deriveName == 'web-service') ...[
        const SizedBox(height: 12),
        Row(
          children: [
            SizedBox(
              width: 110,
              child: TextField(
                controller: _port,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(
                  labelText: context.t('Port (0 = 80)'),
                  hintText: '80',
                ),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextField(
                controller: _param2,
                decoration: InputDecoration(
                  labelText: context.t('Probe URL (optional)'),
                ),
              ),
            ),
          ],
        ),
      ],
      if (_deriveName == 'mount') ...[
        const SizedBox(height: 12),
        TextField(
          controller: _param,
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(
            labelText: context.t('Mountpoint'),
            hintText: '/mnt/data',
          ),
        ),
      ],
      const SizedBox(height: 8),
      Text(
        context.t(
          'Expands the atomic stack for the named target — '
          'tool: installed+runnable; service: '
          'running+enabled+no-restart-loop; daemon: both; '
          'web-service: service+listening+responds; '
          'mount: mounted+writable.',
        ),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ] else if (_type == 'qmp' ||
        _type == 'qmp-probe' ||
        _type == 'proc' ||
        _type == 'snapshot' ||
        _type == 'manifest') ...[
      Text(switch (_type) {
        'qmp' => context.t(
          'Host-side: negotiates QMP on the VM socket '
          'and issues guest-ping — no SSH needed.',
        ),
        'qmp-probe' => context.t(
          'Host-side: proves the QMP monitor answers the '
          'handshake even when the guest agent is down.',
        ),
        'snapshot' => context.t(
          'Host-side: qemu-img snapshot -l on the conf '
          'disk — expect names the snapshot to find.',
        ),
        'manifest' => context.t(
          'Host-side: a sealed manifest.json under '
          '.quickprovision/ proves the install finished.',
        ),
        _ => context.t(
          'Host-side: pidfile + kill -0 — proves the '
          'QEMU process is alive, no SSH needed.',
        ),
      }, style: Theme.of(context).textTheme.bodySmall),
      if (_type == 'snapshot') ...[
        const SizedBox(height: 12),
        TextField(
          controller: _expect,
          decoration: InputDecoration(
            labelText: context.t('Expect (snapshot name)'),
            hintText: context.t('leave empty = any snapshot counts'),
          ),
        ),
      ],
    ] else if (_type == 'preset') ...[
      Text(
        context.t(
          'Expands the engine-side catalogue graph — host '
          'probes first (vm-running → ssh-port-open), then '
          'the SSH checks. Declared names that collide with '
          'generated ones fail validation.',
        ),
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  ];

  /// Severity/timeout/retries + guest families + needs/repair.

  List<Widget> _commonFields() => [
    Row(
      children: [
        Expanded(
          child: DropdownButtonFormField<String>(
            initialValue: _severity,
            decoration: InputDecoration(labelText: context.t('Severity')),
            items: [
              for (final s in const ['required', 'warning', 'info'])
                DropdownMenuItem(value: s, child: Text(s)),
            ],
            onChanged: (v) => setState(() => _severity = v ?? 'required'),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 100,
          child: TextField(
            controller: _timeout,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: context.t('Timeout s')),
          ),
        ),
        const SizedBox(width: 8),
        SizedBox(
          width: 80,
          child: TextField(
            controller: _retries,
            keyboardType: TextInputType.number,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(labelText: context.t('Retries')),
          ),
        ),
      ],
    ),
    // Guest families — the engine's platforms[] gate.
    // Empty means every guest; a selection restricts
    // the check to those families (notApplicable
    // elsewhere). Preset markers expand engine-side
    // with their own gates, so the picker hides there.
    if (_type != 'preset') ...[
      const SizedBox(height: 12),
      Text(
        context.t('Guest families (empty = all)'),
        style: Theme.of(context).textTheme.bodySmall,
      ),
      Wrap(
        spacing: 6,
        children: [
          for (final pl in guestPlatformIds)
            FilterChip(
              label: Text(platformLabel(context, pl)),
              selected: _platforms.contains(pl),
              visualDensity: VisualDensity.compact,
              onSelected: (v) => setState(
                () => v ? _platforms.add(pl) : _platforms.remove(pl),
              ),
            ),
        ],
      ),
    ],
    // Dependencies — a failed need marks this check
    // "blocked" instead of running it into the same wall.
    if (_type != 'preset') ...[
      const SizedBox(height: 12),
      TextField(
        controller: _needs,
        decoration: InputDecoration(
          labelText: context.t('Needs (comma-separated earlier check names)'),
          hintText: 'ssh-alive',
          isDense: true,
        ),
      ),
      const SizedBox(height: 12),
      // Repair policy — a corrective command gated by
      // level; `binary` checks self-repair via the
      // package manager, so the level alone matters.
      Row(
        children: [
          Expanded(
            flex: 3,
            child: TextField(
              controller: _repair,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                labelText: context.t('Repair command'),
                hintText: 'systemctl restart sshd',
                isDense: true,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: DropdownButtonFormField<String>(
              initialValue: _repairAs,
              decoration: InputDecoration(
                labelText: context.t('Repair as'),
                isDense: true,
              ),
              items: [
                DropdownMenuItem(value: '', child: Text(context.t('SSH user'))),
                const DropdownMenuItem(value: 'root', child: Text('root')),
              ],
              onChanged: (v) => setState(() => _repairAs = v ?? ''),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _repairLevel,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.t('Repair level'),
                isDense: true,
              ),
              items: [
                DropdownMenuItem(value: '', child: Text(context.t('auto'))),
                for (final l in const [
                  'safe-auto',
                  'safe-confirm',
                  'privileged-confirm',
                  'manual-only',
                ])
                  DropdownMenuItem(value: l, child: Text(l)),
              ],
              onChanged: (v) => setState(() => _repairLevel = v ?? ''),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<String>(
              initialValue: _repairRisk,
              decoration: InputDecoration(
                labelText: context.t('Repair risk'),
                isDense: true,
              ),
              items: [
                DropdownMenuItem(value: '', child: Text(context.t('unset'))),
                for (final r in const ['low', 'medium', 'high'])
                  DropdownMenuItem(value: r, child: Text(r)),
              ],
              onChanged: (v) => setState(() => _repairRisk = v ?? ''),
            ),
          ),
        ],
      ),
    ],
  ];

  // Coded engine-parity issues — the same rules

  // quickprovision validate enforces, predicted live.

  Widget _issuesBanner() => Builder(
    builder: (context) {
      final issues = _compatIssues();
      if (issues.isEmpty) return const SizedBox.shrink();
      return Container(
        width: double.infinity,
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.errorContainer,
          borderRadius: BorderRadius.circular(8),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final issue in issues)
              Row(
                children: [
                  Icon(
                    Icons.error_outline,
                    size: 14,
                    color: Theme.of(context).colorScheme.error,
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      profileIssueText(issue),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
          ],
        ),
      );
    },
  );
}
