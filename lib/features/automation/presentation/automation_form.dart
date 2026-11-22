// Form section builders for the automation page (OS pickers, fields,
// checks, actions). Same library, extension on _AutomationPageState.
// ignore_for_file: invalid_use_of_protected_member
part of 'automation_page.dart';

extension on _AutomationPageState {
  /// OS/version picker buttons — version stays disabled until an OS
  /// is picked.
  Widget _osPickers() {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        FilledButton.tonalIcon(
          icon: const Icon(Icons.public),
          label: Text(_os?.name ?? context.t('Operating system')),
          onPressed: () => _pickOs(context),
        ),
        FilledButton.tonalIcon(
          icon: const Icon(Icons.tag),
          label: Text(_version?.version ?? context.t('Version')),
          onPressed: _os == null ? null : () => _pickVersion(context),
        ),
      ],
    );
  }

  /// Basic block: identity + resources — enough to run.
  Widget _basicFields() {
    return Wrap(
      spacing: 12,
      runSpacing: 8,
      children: [
        _field(_name, context.t('Name'), width: 220),
        _field(_cpus, context.t('CPU cores'), width: 110),
        _field(_ram, context.t('RAM'), width: 110),
        _field(_disk, context.t('Disk size'), width: 110),
      ],
    );
  }

  /// Inline note about download size, disk allocation and run time.
  Widget _impactNote(String disk) {
    return Row(
      children: [
        Icon(
          Icons.info_outline,
          size: 16,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            context.t(
              'Downloads an OS image (typically 2–6 GB), allocates a {0} disk and runs an unattended install — usually 5–20 minutes.',
              args: [disk],
            ),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  /// Preset chip labels must be literal msgids — a dynamic
  /// `context.t(key)` never reaches the catalog, so the chip would
  /// render English in every locale.
  /// True when the selected OS's guest platform falls outside the
  /// check's platforms[] gate — the engine would resolve it to
  /// notApplicable, so the chip gets a warning affordance.
  bool _checkIncompatible(AutomationCheck check) =>
      _os != null && !platformsCompatible(_os!.code, check.platforms);

  /// Chip tooltip — the run/expect line plus the guest-family
  /// requirement when the selected OS can't satisfy it.
  String _checkTooltip(BuildContext context, AutomationCheck check) {
    final base = check.expect.isEmpty
        ? context.t('Runs `{0}` in the guest over SSH', args: [check.run])
        : context.t(
            'Runs `{0}` in the guest over SSH and expects "{1}"',
            args: [check.run, check.expect],
          );
    if (check.platforms.isNotEmpty) {
      final families = check.platforms
          .map((p) => _platformLabel(context, p))
          .join(', ');
      return '$base — '
          '${context.t('Guest families: {0}', args: [families])}';
    }
    return base;
  }

  /// platforms[] value → localized family label — every
  /// `guestPlatformIds` value has a `catalogTagLabel` arm.
  String _platformLabel(BuildContext context, String platform) =>
      catalogTagLabel(context, platform);

  String _checkPresetLabel(String preset) => switch (preset) {
    'basic' => context.t('Basic'),
    'standard' => context.t('Standard'),
    'full' => context.t('Full'),
    'production' => context.t('Production'),
    _ => preset,
  };

  /// Post-install check chips — each tooltip explains what actually
  /// runs in the guest (the check name alone doesn't say it).
  Widget _checkChips() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          context.t('Post-install checks'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        // Check bundle presets — "custom" keeps whatever the user
        // toggled manually; picking a preset replaces the selection.
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Wrap(
            spacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (final preset in checkPresets.keys)
                ChoiceChip(
                  label: Text(_checkPresetLabel(preset)),
                  selected:
                      _checks.containsAll(checkPresets[preset]!) &&
                      _checks.length == checkPresets[preset]!.length,
                  onSelected: (_) => setState(
                    () => _checks
                      ..clear()
                      ..addAll(checkPresets[preset]!),
                  ),
                ),
            ],
          ),
        ),
        Wrap(
          spacing: 8,
          children: [
            for (final c in defaultChecks(
              hostname: _hostname.text.trim(),
              os: _os?.code ?? '',
              packages: _csv(_packages),
            ))
              Tooltip(
                message: c.expect.isEmpty
                    ? context.t(
                        'Runs `{0}` in the guest over SSH',
                        args: [c.run],
                      )
                    : context.t(
                        'Runs `{0}` in the guest over SSH and expects "{1}"',
                        args: [c.run, c.expect],
                      ),
                child: FilterChip(
                  label: Text(c.name),
                  selected: _checks.contains(c.name),
                  onSelected: (v) => setState(
                    () => v ? _checks.add(c.name) : _checks.remove(c.name),
                  ),
                ),
              ),
          ],
        ),
        // AUT-VER-002: custom [[verify]] entries — name + run +
        // optional expect substring, serialized by toToml like the
        // presets. Deletable chips keep the list honest.
        if (_customChecks.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Wrap(
              spacing: 8,
              children: [
                for (var i = 0; i < _customChecks.length; i++)
                  Tooltip(
                    message: _checkTooltip(context, _customChecks[i]),
                    child: InputChip(
                      avatar: _checkIncompatible(_customChecks[i])
                          ? Icon(
                              Icons.warning_amber,
                              size: 16,
                              color: Theme.of(context).colorScheme.error,
                            )
                          : null,
                      label: Text(_customChecks[i].name),
                      onDeleted: () =>
                          setState(() => _customChecks.removeAt(i)),
                    ),
                  ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            icon: const Icon(Icons.add, size: 16),
            label: Text(context.t('Add custom check')),
            onPressed: _formValid ? _addCustomCheck : null,
          ),
        ),
      ],
    );
  }

  /// AUT-VER-002: custom check dialog — name (unique), a type picker
  /// switching the parameter fields, plus shared severity/timeout/
  /// retries. The engine compiles typed params to safe shell, so
  /// structured types avoid escaping hazards in the profile.
  Future<void> _addCustomCheck() async {
    final name = TextEditingController();
    final run = TextEditingController();
    final expect = TextEditingController();
    final param =
        TextEditingController(); // service/path/url/host/package/process
    final param2 = TextEditingController(); // contains/mode
    final port = TextEditingController();
    final timeout = TextEditingController();
    final retries = TextEditingController();
    final needs = TextEditingController();
    final metricValue = TextEditingController();
    final repair = TextEditingController();
    var repairAs = '';
    var repairLevel = '';
    var repairRisk = '';
    var type = 'command';
    var serviceState = 'active';
    var severity = 'required';
    var metric = 'disk-free-pct';
    var op = '>';
    var presetName = 'basic';
    var deriveName = 'tool';
    final platforms = <String>{};

    /// Repair metadata without a repair action fails engine-side —
    /// a `binary` check counts: it self-repairs by installing bin.
    bool repairFieldsOk() =>
        (repairAs.isEmpty && repairLevel.isEmpty && repairRisk.isEmpty) ||
        repair.text.trim().isNotEmpty ||
        type == 'binary';

    /// The candidate the engine would validate — only the fields the
    /// coded validator reads, so the mirror predicts rejection before
    /// the profile reaches quickprovision (backend stays authoritative).
    AutomationCheck candidate() => AutomationCheck(
      name: type == 'preset' ? presetName : name.text.trim(),
      type: type,
      run: run.text.trim(),
      expect: expect.text.trim(),
      severity: severity,
      timeoutSec: int.tryParse(timeout.text.trim()) ?? 0,
      retries: int.tryParse(retries.text.trim()) ?? 0,
      platforms: platforms.toList(),
    );

    List<ProfileIssue> compatIssues() =>
        checkCompatibilityIssues(candidate(), 0);

    bool fieldsValid() {
      switch (type) {
        case 'preset':
          return true; // name comes from the preset picker
        case 'qmp':
        case 'qmp-probe':
        case 'proc':
        case 'snapshot':
        case 'manifest':
          return name.text.trim().isNotEmpty;
        case 'derive':
          // name IS the target — the archetype dropdown always holds
          // a valid value; the mount archetype also needs the path.
          if (deriveName == 'mount' && param.text.trim().isEmpty) {
            return false;
          }
          return name.text.trim().isNotEmpty;
        case 'mount':
        case 'sysctl':
        case 'dns':
          return name.text.trim().isNotEmpty && param.text.trim().isNotEmpty;
        case 'listener':
          final p = int.tryParse(port.text.trim()) ?? 0;
          return name.text.trim().isNotEmpty && p > 0 && p <= 65535;
        case 'version':
          return name.text.trim().isNotEmpty &&
              param.text.trim().isNotEmpty &&
              expect.text.trim().isNotEmpty;
        case 'log':
          return name.text.trim().isNotEmpty;
        case 'service':
        case 'file':
        case 'http':
        case 'package':
        case 'process':
        case 'binary':
          return name.text.trim().isNotEmpty && param.text.trim().isNotEmpty;
        case 'port':
          final p = int.tryParse(port.text.trim()) ?? 0;
          return name.text.trim().isNotEmpty && p > 0 && p <= 65535;
        case 'tcp':
          // port 0 = the run's SSH forward — valid and useful.
          final p = int.tryParse(port.text.trim()) ?? 0;
          return name.text.trim().isNotEmpty && p >= 0 && p <= 65535;
        case 'metric':
          return name.text.trim().isNotEmpty &&
              (double.tryParse(metricValue.text.trim()) ?? 0) != 0;
        default: // command + manual
          return name.text.trim().isNotEmpty && run.text.trim().isNotEmpty;
      }
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Custom post-install check')),
          content: SizedBox(
            width: 460,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: type == 'preset'
                            ? DropdownButtonFormField<String>(
                                initialValue: presetName,
                                decoration: InputDecoration(
                                  labelText: context.t('Preset'),
                                ),
                                items: [
                                  for (final p in const [
                                    'basic',
                                    'full',
                                    'production',
                                  ])
                                    DropdownMenuItem(
                                      value: p,
                                      child: Text(_checkPresetLabel(p)),
                                    ),
                                ],
                                onChanged: (v) =>
                                    setDlg(() => presetName = v ?? 'basic'),
                              )
                            : TextField(
                                controller: name,
                                onChanged: (_) => setDlg(() {}),
                                decoration: InputDecoration(
                                  labelText: context.t('Name'),
                                  hintText: context.t('e.g. docker-running'),
                                ),
                              ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 2,
                        child: DropdownButtonFormField<String>(
                          initialValue: type,
                          decoration: InputDecoration(
                            labelText: context.t('Type'),
                          ),
                          items: [
                            for (final t in const [
                              'command',
                              'service',
                              'file',
                              'port',
                              'http',
                              'manual',
                              'metric',
                              'package',
                              'process',
                              'tcp',
                              'qmp',
                              'qmp-probe',
                              'proc',
                              'snapshot',
                              'manifest',
                              'binary',
                              'mount',
                              'listener',
                              'dns',
                              'version',
                              'log',
                              'sysctl',
                              'derive',
                              'preset',
                            ])
                              DropdownMenuItem(value: t, child: Text(t)),
                          ],
                          onChanged: (v) => setDlg(() => type = v ?? 'command'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (type == 'command') ...[
                    TextField(
                      controller: run,
                      onChanged: (_) => setDlg(() {}),
                      decoration: InputDecoration(
                        labelText: context.t(
                          'Command (runs in guest over SSH)',
                        ),
                        hintText: 'systemctl is-active docker',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: expect,
                      decoration: InputDecoration(
                        labelText: context.t('Expect (optional substring)'),
                        hintText: context.t('leave empty = exit code 0 only'),
                      ),
                    ),
                  ] else if (type == 'manual') ...[
                    TextField(
                      controller: run,
                      onChanged: (_) => setDlg(() {}),
                      maxLines: 3,
                      decoration: InputDecoration(
                        labelText: context.t(
                          'Instructions (human review — never executed)',
                        ),
                        hintText: context.t(
                          'e.g. Verify GRUB shows the right boot entries',
                        ),
                      ),
                    ),
                  ] else if (type == 'service') ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: param,
                            onChanged: (_) => setDlg(() {}),
                            decoration: InputDecoration(
                              labelText: context.t('Service name'),
                              hintText: 'ssh',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: serviceState,
                            decoration: InputDecoration(
                              labelText: context.t('Expected state'),
                            ),
                            items: const [
                              DropdownMenuItem(
                                value: 'active',
                                child: Text('active'),
                              ),
                              DropdownMenuItem(
                                value: 'enabled',
                                child: Text('enabled'),
                              ),
                            ],
                            onChanged: (v) =>
                                setDlg(() => serviceState = v ?? 'active'),
                          ),
                        ),
                      ],
                    ),
                  ] else if (type == 'file') ...[
                    TextField(
                      controller: param,
                      onChanged: (_) => setDlg(() {}),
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
                            controller: param2,
                            decoration: InputDecoration(
                              labelText: context.t(
                                'Contains (optional substring)',
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 110,
                          child: TextField(
                            controller: port,
                            decoration: InputDecoration(
                              labelText: context.t('Mode (opt.)'),
                              hintText: '0644',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else if (type == 'port') ...[
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: param,
                            decoration: InputDecoration(
                              labelText: context.t('Host (empty = 127.0.0.1)'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 110,
                          child: TextField(
                            controller: port,
                            onChanged: (_) => setDlg(() {}),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: context.t('Port'),
                              hintText: '8080',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else if (type == 'http') ...[
                    TextField(
                      controller: param,
                      onChanged: (_) => setDlg(() {}),
                      decoration: InputDecoration(
                        labelText: context.t('URL'),
                        hintText: 'https://localhost/health',
                      ),
                    ),
                  ] else if (type == 'package') ...[
                    TextField(
                      controller: param,
                      onChanged: (_) => setDlg(() {}),
                      decoration: InputDecoration(
                        labelText: context.t('Package name'),
                        hintText: 'qemu-guest-agent',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: expect,
                      decoration: InputDecoration(
                        labelText: context.t(
                          'Expected version substring (optional)',
                        ),
                      ),
                    ),
                  ] else if (type == 'process') ...[
                    TextField(
                      controller: param,
                      onChanged: (_) => setDlg(() {}),
                      decoration: InputDecoration(
                        labelText: context.t('Process pattern (pgrep -f)'),
                        hintText: 'sshd',
                      ),
                    ),
                  ] else if (type == 'metric') ...[
                    Row(
                      children: [
                        Expanded(
                          flex: 3,
                          child: DropdownButtonFormField<String>(
                            initialValue: metric,
                            decoration: InputDecoration(
                              labelText: context.t('Metric'),
                            ),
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
                            onChanged: (v) =>
                                setDlg(() => metric = v ?? 'disk-free-pct'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 70,
                          child: DropdownButtonFormField<String>(
                            initialValue: op,
                            decoration: InputDecoration(
                              labelText: context.t('Op'),
                            ),
                            items: [
                              for (final o in const [
                                '<',
                                '<=',
                                '>',
                                '>=',
                                '==',
                                '!=',
                              ])
                                DropdownMenuItem(value: o, child: Text(o)),
                            ],
                            onChanged: (v) => setDlg(() => op = v ?? '>'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: metricValue,
                            onChanged: (_) => setDlg(() {}),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: context.t('Threshold'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else if (type == 'tcp') ...[
                    // Host-side dial — reaches the forwarded port even
                    // when guest SSH is not up yet.
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: param,
                            decoration: InputDecoration(
                              labelText: context.t('Host (empty = 127.0.0.1)'),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        SizedBox(
                          width: 110,
                          child: TextField(
                            controller: port,
                            onChanged: (_) => setDlg(() {}),
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: context.t('Port (0 = SSH)'),
                              hintText: '0',
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else if (type == 'binary') ...[
                    TextField(
                      controller: param,
                      onChanged: (_) => setDlg(() {}),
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
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ] else if (type == 'mount') ...[
                    TextField(
                      controller: param,
                      onChanged: (_) => setDlg(() {}),
                      decoration: InputDecoration(
                        labelText: context.t('Mountpoint'),
                        hintText: '/mnt/data',
                      ),
                    ),
                  ] else if (type == 'listener') ...[
                    TextField(
                      controller: port,
                      onChanged: (_) => setDlg(() {}),
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: context.t('Local listening port'),
                        hintText: '8443',
                      ),
                    ),
                  ] else if (type == 'dns') ...[
                    TextField(
                      controller: param,
                      onChanged: (_) => setDlg(() {}),
                      decoration: InputDecoration(
                        labelText: context.t('Hostname to resolve'),
                        hintText: 'db.internal',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: expect,
                      decoration: InputDecoration(
                        labelText: context.t(
                          'Expected address substring (optional)',
                        ),
                      ),
                    ),
                  ] else if (type == 'version') ...[
                    TextField(
                      controller: param,
                      onChanged: (_) => setDlg(() {}),
                      decoration: InputDecoration(
                        labelText: context.t('Binary'),
                        hintText: 'docker',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        SizedBox(
                          width: 70,
                          child: DropdownButtonFormField<String>(
                            initialValue: op,
                            decoration: InputDecoration(
                              labelText: context.t('Op'),
                            ),
                            items: [
                              for (final o in const [
                                '<',
                                '<=',
                                '>',
                                '>=',
                                '==',
                                '!=',
                              ])
                                DropdownMenuItem(value: o, child: Text(o)),
                            ],
                            onChanged: (v) => setDlg(() => op = v ?? '>'),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: expect,
                            onChanged: (_) => setDlg(() {}),
                            decoration: InputDecoration(
                              labelText: context.t('Version (e.g. 20.10)'),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ] else if (type == 'log') ...[
                    TextField(
                      controller: param,
                      decoration: InputDecoration(
                        labelText: context.t('Journal unit (optional)'),
                        hintText: 'nginx.service',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: metricValue,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: context.t(
                          'Window in seconds (0 = last 10 min)',
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      context.t(
                        'Fails when the journal holds error-level '
                        'entries inside the window.',
                      ),
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ] else if (type == 'sysctl') ...[
                    TextField(
                      controller: param,
                      onChanged: (_) => setDlg(() {}),
                      decoration: InputDecoration(
                        labelText: context.t('Kernel knob (sysctl -n)'),
                        hintText: 'vm.swappiness',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: expect,
                      decoration: InputDecoration(
                        labelText: context.t(
                          'Expected value substring (optional)',
                        ),
                      ),
                    ),
                  ] else if (type == 'derive') ...[
                    DropdownButtonFormField<String>(
                      initialValue: deriveName,
                      decoration: InputDecoration(
                        labelText: context.t('Archetype'),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'tool', child: Text('tool')),
                        DropdownMenuItem(
                          value: 'service',
                          child: Text('service'),
                        ),
                        DropdownMenuItem(
                          value: 'daemon',
                          child: Text('daemon'),
                        ),
                        DropdownMenuItem(
                          value: 'web-service',
                          child: Text('web-service'),
                        ),
                        DropdownMenuItem(value: 'mount', child: Text('mount')),
                      ],
                      onChanged: (v) => setDlg(() => deriveName = v ?? 'tool'),
                    ),
                    if (deriveName == 'web-service') ...[
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          SizedBox(
                            width: 110,
                            child: TextField(
                              controller: port,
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
                              controller: param2,
                              decoration: InputDecoration(
                                labelText: context.t('Probe URL (optional)'),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (deriveName == 'mount') ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: param,
                        onChanged: (_) => setDlg(() {}),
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
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ] else if (type == 'qmp' ||
                      type == 'qmp-probe' ||
                      type == 'proc' ||
                      type == 'snapshot' ||
                      type == 'manifest') ...[
                    Text(switch (type) {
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
                    }, style: Theme.of(ctx).textTheme.bodySmall),
                    if (type == 'snapshot') ...[
                      const SizedBox(height: 12),
                      TextField(
                        controller: expect,
                        decoration: InputDecoration(
                          labelText: context.t('Expect (snapshot name)'),
                          hintText: context.t(
                            'leave empty = any snapshot counts',
                          ),
                        ),
                      ),
                    ],
                  ] else if (type == 'preset') ...[
                    Text(
                      context.t(
                        'Expands the engine-side catalogue graph — host '
                        'probes first (vm-running → ssh-port-open), then '
                        'the SSH checks. Declared names that collide with '
                        'generated ones fail validation.',
                      ),
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: severity,
                          decoration: InputDecoration(
                            labelText: context.t('Severity'),
                          ),
                          items: [
                            for (final s in const [
                              'required',
                              'warning',
                              'info',
                            ])
                              DropdownMenuItem(value: s, child: Text(s)),
                          ],
                          onChanged: (v) =>
                              setDlg(() => severity = v ?? 'required'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 100,
                        child: TextField(
                          controller: timeout,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setDlg(() {}),
                          decoration: InputDecoration(
                            labelText: context.t('Timeout s'),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 80,
                        child: TextField(
                          controller: retries,
                          keyboardType: TextInputType.number,
                          onChanged: (_) => setDlg(() {}),
                          decoration: InputDecoration(
                            labelText: context.t('Retries'),
                          ),
                        ),
                      ),
                    ],
                  ),
                  // Guest families — the engine's platforms[] gate.
                  // Empty means every guest; a selection restricts
                  // the check to those families (notApplicable
                  // elsewhere). Preset markers expand engine-side
                  // with their own gates, so the picker hides there.
                  if (type != 'preset') ...[
                    const SizedBox(height: 12),
                    Text(
                      context.t('Guest families (empty = all)'),
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    Wrap(
                      spacing: 6,
                      children: [
                        for (final pl in guestPlatformIds)
                          FilterChip(
                            label: Text(_platformLabel(ctx, pl)),
                            selected: platforms.contains(pl),
                            visualDensity: VisualDensity.compact,
                            onSelected: (v) => setDlg(
                              () =>
                                  v ? platforms.add(pl) : platforms.remove(pl),
                            ),
                          ),
                      ],
                    ),
                  ],
                  // Dependencies — a failed need marks this check
                  // "blocked" instead of running it into the same wall.
                  if (type != 'preset') ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: needs,
                      decoration: InputDecoration(
                        labelText: context.t(
                          'Needs (comma-separated earlier check names)',
                        ),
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
                            controller: repair,
                            onChanged: (_) => setDlg(() {}),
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
                            initialValue: repairAs,
                            decoration: InputDecoration(
                              labelText: context.t('Repair as'),
                              isDense: true,
                            ),
                            items: [
                              DropdownMenuItem(
                                value: '',
                                child: Text(context.t('SSH user')),
                              ),
                              const DropdownMenuItem(
                                value: 'root',
                                child: Text('root'),
                              ),
                            ],
                            onChanged: (v) => setDlg(() => repairAs = v ?? ''),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: repairLevel,
                            isExpanded: true,
                            decoration: InputDecoration(
                              labelText: context.t('Repair level'),
                              isDense: true,
                            ),
                            items: [
                              DropdownMenuItem(
                                value: '',
                                child: Text(context.t('auto')),
                              ),
                              for (final l in const [
                                'safe-auto',
                                'safe-confirm',
                                'privileged-confirm',
                                'manual-only',
                              ])
                                DropdownMenuItem(value: l, child: Text(l)),
                            ],
                            onChanged: (v) =>
                                setDlg(() => repairLevel = v ?? ''),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            initialValue: repairRisk,
                            decoration: InputDecoration(
                              labelText: context.t('Repair risk'),
                              isDense: true,
                            ),
                            items: [
                              DropdownMenuItem(
                                value: '',
                                child: Text(context.t('unset')),
                              ),
                              for (final r in const ['low', 'medium', 'high'])
                                DropdownMenuItem(value: r, child: Text(r)),
                            ],
                            onChanged: (v) =>
                                setDlg(() => repairRisk = v ?? ''),
                          ),
                        ),
                      ],
                    ),
                  ],
                  // Coded engine-parity issues — the same rules
                  // quickprovision validate enforces, predicted live.
                  Builder(
                    builder: (ctx) {
                      final issues = compatIssues();
                      if (issues.isEmpty) return const SizedBox.shrink();
                      return Container(
                        width: double.infinity,
                        margin: const EdgeInsets.only(top: 8),
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: Theme.of(ctx).colorScheme.errorContainer,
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
                                    color: Theme.of(ctx).colorScheme.error,
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: Text(
                                      profileIssueText(issue),
                                      style: Theme.of(ctx).textTheme.bodySmall,
                                    ),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed:
                  fieldsValid() && repairFieldsOk() && compatIssues().isEmpty
                  ? () => Navigator.of(ctx).pop(true)
                  : null,
              child: Text(context.t('Add')),
            ),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;
    // For presets the effective check name IS the preset name —
    // two "basic" markers would collide engine-side.
    final n = type == 'preset' ? presetName : name.text.trim();
    final declared = <String>{
      ..._checks,
      for (final c in _customChecks) c.name,
    };
    var clash = declared.contains(n);
    String? clashWith;
    if (!clash && (type == 'preset' || type == 'derive')) {
      // A marker also fails engine-side when any declared check
      // carries a name the expansion generates — surface WHICH one
      // so the user knows what to uncheck.
      final generated = type == 'preset'
          ? enginePresetChecks[presetName] ?? const <String>[]
          : deriveCheckNames(n, deriveName);
      for (final gen in generated) {
        if (declared.contains(gen)) {
          clash = true;
          clashWith = gen;
          break;
        }
      }
    }
    if (!clash) {
      clash = defaultChecks(
        hostname: _hostname.text.trim(),
        os: _os?.code ?? '',
        packages: _csv(_packages),
      ).any((c) => c.name == n && type != 'preset');
    }
    if (clash) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            clashWith != null
                ? context.t(
                    '"{0}" also generates "{1}" — uncheck it first',
                    args: [n, clashWith],
                  )
                : context.t('A check named "{0}" already exists', args: [n]),
          ),
        ),
      );
      return;
    }
    setState(
      () => _customChecks.add(
        AutomationCheck(
          name: type == 'preset' ? presetName : n,
          type: type,
          run: run.text.trim(),
          expect: expect.text.trim(),
          severity: severity,
          timeoutSec: int.tryParse(timeout.text.trim()) ?? 0,
          retries: int.tryParse(retries.text.trim()) ?? 0,
          needs: [
            for (final d in needs.text.split(','))
              if (d.trim().isNotEmpty) d.trim(),
          ],
          service: type == 'service' || type == 'log' ? param.text.trim() : '',
          state: type == 'service' ? serviceState : '',
          path:
              type == 'file' ||
                  type == 'mount' ||
                  type == 'sysctl' ||
                  (type == 'derive' && deriveName == 'mount')
              ? param.text.trim()
              : '',
          contains: type == 'file' ? param2.text.trim() : '',
          mode: type == 'file' ? port.text.trim() : '',
          host: type == 'port' || type == 'tcp' || type == 'dns'
              ? param.text.trim()
              : '',
          port:
              type == 'port' ||
                  type == 'tcp' ||
                  type == 'listener' ||
                  (type == 'derive' && deriveName == 'web-service')
              ? int.tryParse(port.text.trim()) ?? 0
              : 0,
          url: type == 'http'
              ? param.text.trim()
              : (type == 'derive' && deriveName == 'web-service'
                    ? param2.text.trim()
                    : ''),
          package: type == 'package' ? param.text.trim() : '',
          process: type == 'process' ? param.text.trim() : '',
          bin: type == 'binary' || type == 'version' ? param.text.trim() : '',
          derive: type == 'derive' ? deriveName : '',
          metric: type == 'metric' ? metric : '',
          op: type == 'metric' || type == 'version' ? op : '',
          metricValue: type == 'metric' || type == 'log'
              ? double.tryParse(metricValue.text.trim()) ?? 0
              : 0,
          platforms: platforms.toList(),
          repair: repair.text.trim(),
          repairAs: repair.text.trim().isNotEmpty && repairAs.isNotEmpty
              ? repairAs
              : '',
          repairLevel: repair.text.trim().isNotEmpty || type == 'binary'
              ? repairLevel
              : '',
          repairRisk: repair.text.trim().isNotEmpty || type == 'binary'
              ? repairRisk
              : '',
        ),
      ),
    );
  }

  /// Advanced block — credentials, packages, services and snapshot
  /// behind disclosure so the default flow stays short.
  Widget _advancedTile(AutomationUiState ui) {
    return ExpansionTile(
      tilePadding: EdgeInsets.zero,
      title: Text(context.t('Advanced options')),
      subtitle: Text(
        context.t('Credentials, packages, services and snapshot'),
        style: Theme.of(context).textTheme.bodySmall,
      ),
      childrenPadding: const EdgeInsets.only(top: 8),
      children: [
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            _field(_hostname, context.t('Hostname'), width: 220),
            _field(_username, context.t('Username'), width: 160),
            _field(_password, context.t('Password'), width: 180, obscure: true),
            _field(_passwordEnvVar, context.t('Password env var'), width: 240),
            _field(_sshKeyFile, context.t('SSH private key file'), width: 260),
            _field(_sshTimeout, context.t('SSH timeout (min)'), width: 140),
            _field(
              _installTimeout,
              context.t('Install timeout (min)'),
              width: 150,
            ),
            _field(
              _recheckInterval,
              context.t('Re-verify every (min, 0 = once)'),
              width: 190,
            ),
            _field(_snapshot, context.t('Snapshot name'), width: 180),
            _field(_keyboard, context.t('Keyboard layout'), width: 140),
            _field(_sshPort, context.t('SSH port (0 = auto)'), width: 140),
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                initialValue: _boot.isEmpty ? null : _boot,
                decoration: InputDecoration(
                  labelText: context.t('Firmware'),
                  isDense: true,
                ),
                items: [
                  DropdownMenuItem(child: Text(context.t('Default'))),
                  for (final b in ['efi', 'legacy', 'secure'])
                    DropdownMenuItem(value: b, child: Text(b)),
                ],
                onChanged: (v) =>
                    setState(() => _boot = v == null || v == '' ? '' : v),
              ),
            ),
          ],
        ),
        SizedBox(
          width: 380,
          child: SwitchListTile(
            dense: true,
            title: Text(context.t('Allow interactive install fallback')),
            subtitle: Text(
              context.t(
                'If the unattended install fails, hand over to the '
                'installer UI instead of aborting',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            value: _visualInstall,
            onChanged: (v) => setState(() => _visualInstall = v),
          ),
        ),
        SizedBox(
          width: 380,
          child: SwitchListTile(
            dense: true,
            title: Text(context.t('Allow password SSH login')),
            subtitle: Text(
              _password.text.isEmpty
                  ? context.t(
                      'Needs a password above — key-only auth otherwise',
                    )
                  : context.t('Less secure than key-only auth'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            value: _allowPwAuth,
            onChanged: _password.text.isEmpty
                ? null
                : (v) => setState(() => _allowPwAuth = v),
          ),
        ),
        SizedBox(
          width: 380,
          child: SwitchListTile(
            dense: true,
            title: Text(context.t('Log straight into the desktop')),
            subtitle: Text(
              context.t(
                'Configures the display manager (gdm/sddm/lightdm) or '
                'Windows autologon so the VM opens on a desktop, not a '
                'login screen',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            value: _autologin,
            onChanged: (v) => setState(() => _autologin = v),
          ),
        ),
        SizedBox(
          width: 380,
          child: SwitchListTile(
            dense: true,
            title: Text(context.t('Auto-approve confirm-level repairs')),
            subtitle: Text(
              context.t(
                'Runs safe-confirm and privileged-confirm repairs '
                'without asking; manual-only repairs are still only '
                'reported',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            value: _repairApprove,
            onChanged: (v) => setState(() => _repairApprove = v),
          ),
        ),
        const SizedBox(height: 8),
        _field(
          _sshKeys,
          context.t('Authorized SSH keys (one per line)'),
          width: 460,
          maxLines: 3,
        ),
        const SizedBox(height: 4),
        Text(
          context.t(
            'Without a password or key the guest keeps key-only SSH auth '
            '(recommended). A password is stored in your session keyring — '
            'never in the profile file.',
          ),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        _field(_packages, context.t('Packages (comma separated)'), width: 460),
        const SizedBox(height: 8),
        _field(
          _services,
          context.t('Services to enable (comma separated)'),
          width: 460,
        ),
        const SizedBox(height: 12),
        // provision.purposes — VM-purpose roles the engine expands
        // into packages + install-if-absent toolchain commands +
        // resource floors + env declarations + smoke checks at load.
        // Selecting one also raises the machine floor the role
        // declares, and appends the role's secret var names to
        // provision.env so values resolve from the keyring at run
        // time (Settings → API keys).
        Text(
          context.t('VM purposes'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        const SizedBox(height: 4),
        for (final cat in purposeCategories.entries) ...[
          Padding(
            padding: const EdgeInsets.only(top: 8, bottom: 2),
            child: Text(
              // Literal msgids so the i18n extractor sees them.
              switch (cat.key) {
                PurposeCategory.development => context.t('Development'),
                PurposeCategory.desktop => context.t('Desktop & office'),
                PurposeCategory.servers => context.t('Servers'),
                PurposeCategory.security => context.t('Security & labs'),
                PurposeCategory.testing => context.t('Testing & rescue'),
                PurposeCategory.ai => context.t('AI & data'),
              },
              style: Theme.of(context).textTheme.labelMedium?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final p in devPurposes.where((p) => p.category == cat.key))
                Tooltip(
                  message: p.needsEnv.isEmpty
                      ? p.desc
                      : '${p.desc}\nenv: ${p.needsEnv.join(', ')}',
                  child: FilterChip(
                    label: Text(p.id),
                    selected: _purposes.contains(p.id),
                    onSelected: (v) => setState(() {
                      if (v) {
                        _purposes.add(p.id);
                        // Mirror the engine's resource floors so the
                        // previewed TOML already shows what will run.
                        final cpus = int.tryParse(_cpus.text.trim()) ?? 2;
                        if (p.minCpus > cpus) {
                          _cpus.text = '${p.minCpus}';
                        }
                        if (p.minGiB > _ramGiB(_ram.text)) {
                          _ram.text = '${p.minGiB}G';
                        }
                        _declareEnvVars(p.needsEnv);
                      } else {
                        _purposes.remove(p.id);
                      }
                    }),
                  ),
                ),
            ],
          ),
        ],
        if (_purposes.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              context.t(
                'Selected roles install missing tools and add their own checks — resource floors raise CPU/RAM where needed.',
              ),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        const SizedBox(height: 8),
        // provision.env — the ONLY channel for API keys: names land in
        // TOML, values come from the keyring at run time.
        _field(
          _env,
          context.t(
            'Host env vars to forward (comma separated — e.g. GEMINI_API_KEY)',
          ),
          width: 460,
        ),
        const SizedBox(height: 4),
        Text(
          context.t(
            'Declared vars are exported inside the guest commands; '
            'values resolve from the runner environment (keyring), '
            'never from this profile.',
          ),
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
        ),
        const SizedBox(height: 8),
        // AUT-FILE-001/AUT-CMD-001: structured editors for the
        // provision lists the form couldn't express before — anything
        // more exotic still goes through Raw TOML.
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton.icon(
              icon: const Icon(Icons.upload_file_outlined, size: 18),
              label: Text(
                context.t('Files to copy ({0})', args: ['${_files.length}']),
              ),
              onPressed: _formValid && !ui.busy ? _editFiles : null,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.terminal, size: 18),
              label: Text(
                context.t('Commands ({0})', args: ['${_commands.length}']),
              ),
              onPressed: _formValid && !ui.busy ? _editCommands : null,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.person_add_outlined, size: 18),
              label: Text(
                context.t('Extra users ({0})', args: ['${_users.length}']),
              ),
              onPressed: _formValid && !ui.busy ? _editUsers : null,
            ),
            OutlinedButton.icon(
              icon: const Icon(Icons.tune, size: 18),
              label: Text(
                context.t('Sysctl ({0})', args: ['${_sysctl.length}']),
              ),
              onPressed: _formValid && !ui.busy ? _editSysctl : null,
            ),
          ],
        ),
        SizedBox(
          width: 260,
          child: SwitchListTile(
            dense: true,
            title: Text(context.t('Shut down when done')),
            value: _shutdown,
            onChanged: (v) => setState(() => _shutdown = v),
          ),
        ),
        SizedBox(
          width: 340,
          child: SwitchListTile(
            dense: true,
            title: Text(context.t('Scrub image before sealing')),
            subtitle: Text(
              context.t(
                'Wipes machine-id, host keys, logs and caches — '
                'clones of the sealed image get unique identity',
              ),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            value: _scrub,
            onChanged: (v) => setState(() => _scrub = v),
          ),
        ),
      ],
    );
  }

  /// AUT-TOML-005: multiset line diff between the hand-edited TOML
  /// and what the form would generate — shown before regenerating so
  /// manual edits are never silently discarded. Lines that look like
  /// secret assignments are masked before display or copy.
  ({List<String> yours, List<String> generated, String text}) _tomlLineDiff(
    String yoursToml,
    String generatedToml,
  ) {
    Map<String, int> counts(String s) {
      final m = <String, int>{};
      for (final l in s.split('\n')) {
        m[l] = (m[l] ?? 0) + 1;
      }
      return m;
    }

    final inGen = counts(generatedToml);
    final onlyYours = <String>[];
    for (final l in yoursToml.split('\n')) {
      final c = inGen[l] ?? 0;
      if (c > 0) {
        inGen[l] = c - 1;
      } else {
        onlyYours.add(l);
      }
    }
    final inYours = counts(yoursToml);
    final onlyGenerated = <String>[];
    for (final l in generatedToml.split('\n')) {
      final c = inYours[l] ?? 0;
      if (c > 0) {
        inYours[l] = c - 1;
      } else {
        onlyGenerated.add(l);
      }
    }
    // Mask anything shaped like a secret assignment — the diff must
    // never become a side channel for a literal password.
    final secretRe = RegExp(
      r'(password|passwd|secret|token|api[_-]?key)\s*=\s*"[^"]*"',
      caseSensitive: false,
    );
    String mask(String l) =>
        l.replaceAllMapped(secretRe, (m) => '${m[1]} = "«redacted»"');
    final buf = StringBuffer()
      ..writeln('# only in your TOML:')
      ..writeln(onlyYours.map((l) => '- ${mask(l)}').join('\n'))
      ..writeln('# only in generated TOML:')
      ..writeln(onlyGenerated.map((l) => '+ ${mask(l)}').join('\n'));
    return (yours: onlyYours, generated: onlyGenerated, text: buf.toString());
  }

  /// AUT-TOML-002/005: dropping the hand-edited TOML reverts to the
  /// form-generated document — the user's edits are lost, so gate it
  /// and show exactly which lines would disappear.
  Future<void> _confirmRegenerateToml() async {
    final ui = ref.read(automationControllerProvider);
    final yours = ui.rawToml;
    final generated = _buildProfile().toToml();
    final diff = yours == null ? null : _tomlLineDiff(yours, generated);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.t('Discard TOML edits?')),
        content: SizedBox(
          width: 560,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(
                    'The profile will be regenerated from the form '
                    'fields — your hand-edited TOML will be '
                    'overwritten.',
                  ),
                ),
                if (diff != null &&
                    (diff.yours.isNotEmpty || diff.generated.isNotEmpty)) ...[
                  const SizedBox(height: 8),
                  Text(
                    context.t(
                      '{0} lines exist only in your TOML, {1} only '
                      'in the generated one:',
                      args: [
                        '${diff.yours.length}',
                        '${diff.generated.length}',
                      ],
                    ),
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: SelectableText(
                      diff.text.length > 4000
                          ? '${diff.text.substring(0, 4000)}\n…'
                          : diff.text,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.t('Cancel')),
          ),
          if (diff != null)
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 16),
              label: Text(context.t('Copy diff')),
              onPressed: () =>
                  Clipboard.setData(ClipboardData(text: diff.text)),
            ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.t('Regenerate')),
          ),
        ],
      ),
    );
    if (ok == true && mounted) {
      ref.read(automationControllerProvider.notifier).setRawToml(null);
    }
  }

  /// AUT-TOML-001/002: raw-TOML escape hatch — the edited document
  /// becomes the profile source of truth until "Regenerate" hands
  /// control back to the form. Validation is the engine's job: the
  /// next plan/run loads the file and reports BAD_PROFILE with the
  /// parser's line/column.
  Future<void> _editToml() async {
    final ui = ref.read(automationControllerProvider);
    final profile = _buildProfile();
    final ctrl = TextEditingController(text: ui.rawToml ?? profile.toToml());
    // AUT-TOML-006/AUT-CMD-003: surface secret literals and risky
    // command patterns while editing — warn, never block.
    List<String> warningsFor(String toml) {
      final w = <String>[];
      if (RegExp(r'^\s*password\s*=\s*"', multiLine: true).hasMatch(toml)) {
        w.add(
          context.t(
            'Literal password detected — prefer password_env so the '
            'secret never lands in the profile file',
          ),
        );
      }
      for (final pat in [
        'rm -rf',
        'mkfs',
        'dd if=',
        '> /dev/',
        'curl ',
        'wget ',
        '| sh',
        '| bash',
        'sudo ',
      ]) {
        if (toml.contains(pat)) {
          w.add(context.t('Suspicious pattern in TOML: {0}', args: [pat]));
        }
      }
      return w;
    }

    var warnings = warningsFor(ctrl.text);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Edit profile TOML')),
          content: SizedBox(
            width: 640,
            height: 460,
            child: Column(
              children: [
                if (warnings.isNotEmpty)
                  Container(
                    width: double.infinity,
                    margin: const EdgeInsets.only(bottom: 8),
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Theme.of(ctx).colorScheme.errorContainer,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final w in warnings)
                          Row(
                            children: [
                              const Icon(Icons.warning_amber, size: 14),
                              const SizedBox(width: 4),
                              Expanded(
                                child: Text(
                                  w,
                                  style: Theme.of(ctx).textTheme.bodySmall,
                                ),
                              ),
                            ],
                          ),
                      ],
                    ),
                  ),
                Expanded(
                  child: TextField(
                    controller: ctrl,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    onChanged: (_) =>
                        setDlg(() => warnings = warningsFor(ctrl.text)),
                    decoration: InputDecoration(
                      border: const OutlineInputBorder(),
                      helperText: context.t(
                        'Full quickprovision schema — fields without a form '
                        'control (provision.files, provision.commands…) go here',
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.t('Use this TOML')),
            ),
          ],
        ),
      ),
    );
    final text = ctrl.text;
    ctrl.dispose();
    if (saved == true && mounted) {
      ref.read(automationControllerProvider.notifier).setRawToml(text);
    }
  }

  /// Export the effective TOML (hand-edited wins over the generated
  /// document, exactly what the run would load) to a user-picked file.
  Future<void> _exportToml() async {
    final ui = ref.read(automationControllerProvider);
    final toml = ui.rawToml ?? _buildProfile().toToml();
    final uri = await FilePicker.saveFile(
      dialogTitle: context.t('Export profile TOML'),
      fileName: '${_buildProfile().slug}.toml',
      bytes: utf8.encode(toml),
    );
    if (uri == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          context.t('Profile saved to {0}', args: [uri.toFilePath()]),
        ),
      ),
    );
  }

  /// Import a profile TOML — the file's content becomes the source
  /// of truth exactly like a hand edit (the modified-TOML chip and
  /// Regenerate still apply). When edits are already in flight the
  /// user confirms before they are replaced.
  Future<void> _importToml() async {
    final ui = ref.read(automationControllerProvider);
    if (ui.rawTomlModified) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(ctx.t('Replace TOML edits?')),
          content: Text(
            ctx.t('Importing a file overwrites the TOML you edited by hand.'),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(ctx.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(ctx.t('Import')),
            ),
          ],
        ),
      );
      if (ok != true || !mounted) return;
    }
    final picked = await FilePicker.pickFiles(
      dialogTitle: context.t('Import profile TOML'),
      type: FileType.custom,
      allowedExtensions: ['toml'],
    );
    final file = picked.firstOrNull;
    if (file == null || !mounted) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    ref
        .read(automationControllerProvider.notifier)
        .setRawToml(utf8.decode(bytes));
  }

  /// Preview/start buttons — the blocked primary action explains what
  /// is missing via DisabledReason (UX-002), and the same reason
  /// appears as on-page text because tooltips are easy to miss.
  Widget _actionRow(AutomationUiState ui) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        OutlinedButton.icon(
          icon: const Icon(Icons.preview),
          label: Text(context.t('Preview plan')),
          onPressed: _formValid && !ui.busy ? _previewPlan : null,
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.code),
          label: Text(context.t('Edit TOML')),
          onPressed: _formValid && !ui.busy ? _editToml : null,
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.upload_file),
          label: Text(context.t('Import')),
          onPressed: ui.busy ? null : _importToml,
        ),
        OutlinedButton.icon(
          icon: const Icon(Icons.save_alt),
          label: Text(context.t('Export')),
          onPressed: _formValid && !ui.busy ? _exportToml : null,
        ),
        // Attach binds to a VM that is already installed — unlike the
        // pipeline run it needs no OS pick, so it stays enabled with
        // an incomplete form.
        OutlinedButton.icon(
          icon: const Icon(Icons.cable),
          label: Text(context.t('Attach to VM')),
          onPressed: ui.busy ? null : _startAttach,
        ),
        if (ui.rawTomlModified)
          ActionChip(
            avatar: const Icon(Icons.edit_note, size: 16),
            label: Text(context.t('TOML modified manually')),
            // AUT-TOML-002: regenerating discards hand edits — confirm
            // rather than silently reverting the source of truth.
            onPressed: _confirmRegenerateToml,
          ),
        if (_formValid && !ui.busy)
          FilledButton.icon(
            icon: Icon(
              ui.plan?.interactive == true
                  ? Icons.touch_app_outlined
                  : Icons.play_arrow,
            ),
            label: Text(
              ui.plan?.interactive == true
                  ? context.t('Download & launch installer')
                  : context.t('Start automation run'),
            ),
            onPressed: _startRun,
          )
        else
          DisabledReason(
            reason: ui.busy
                ? context.t('An operation is in progress')
                : context.t('Pick an operating system, a version and a name'),
            child: FilledButton.icon(
              icon: const Icon(Icons.play_arrow),
              label: Text(context.t('Start automation run')),
              onPressed: null,
            ),
          ),
        if (ui.busy)
          const Padding(
            padding: EdgeInsets.all(8),
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        if (!_formValid && !ui.busy)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              context.t('Pick an operating system and a version to continue'),
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
            ),
          ),
      ],
    );
  }

  /// Latest automation entry from the Activity history, linked so the
  /// user can reopen the full record instead of re-running blindly.
  Widget _lastRunCard(BuildContext context) {
    final history = ref
        .watch(activityProvider)
        .history
        .where((e) => e.kind == OperationKind.automation)
        .toList();
    // Placeholder when there is no history yet — hiding the card leaves
    // a dead area at the bottom of the page.
    if (history.isEmpty) {
      return Card(
        margin: const EdgeInsets.only(top: 16),
        // A border-only card reads as a placeholder, distinct from a
        // card holding real run data (VISTA-037).
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
        ),
        elevation: 0,
        color: Theme.of(context).colorScheme.surfaceContainerLowest,
        child: ListTile(
          leading: Icon(
            Icons.history,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          title: Text(context.t('Last run')),
          subtitle: Text(
            context.t('No automation runs yet — results will appear here.'),
          ),
        ),
      );
    }
    final last = history.last;
    final (icon, color, label) = switch (last.status) {
      OperationStatus.succeeded => (
        Icons.check_circle,
        Colors.green,
        context.t('completed'),
      ),
      OperationStatus.cancelled => (
        Icons.cancel,
        Theme.of(context).colorScheme.onSurfaceVariant,
        context.t('cancelled'),
      ),
      _ => (
        Icons.error,
        Theme.of(context).colorScheme.error,
        context.t('failed'),
      ),
    };
    return Card(
      margin: const EdgeInsets.only(top: 16),
      child: ListTile(
        leading: Icon(icon, color: color),
        title: Text(
          context.t('Last run: {0}', args: [last.target]),
          overflow: TextOverflow.ellipsis,
        ),
        subtitle: Text(
          '${context.t('Automation run')} · $label — '
          '${last.completedAt.toLocal().toString().substring(0, 16)}'
          '${last.message.isEmpty ? '' : '\n${last.message}'}',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: TextButton(
          child: Text(context.t('Open activity')),
          onPressed: () => GoRouter.maybeOf(context)?.go('/activity'),
        ),
      ),
    );
  }

  /// AUT-FILE-001: structured editor for `[[provision.files]]` —
  /// host→guest file staging. Rows edit in a small dialog; the list
  /// lands in the generated TOML verbatim.
  Future<void> _editFiles() async {
    final items = List<ProvisionFile>.of(_files);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Files to copy into the guest')),
          content: SizedBox(
            width: 580,
            height: 420,
            child: Column(
              children: [
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            context.t(
                              'No files — the guest gets packages, '
                              'services and commands only',
                            ),
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        )
                      : ListView(
                          children: [
                            for (var i = 0; i < items.length; i++)
                              ListTile(
                                dense: true,
                                leading: const Icon(
                                  Icons.insert_drive_file_outlined,
                                  size: 18,
                                ),
                                title: Text(
                                  items[i].destination.isEmpty
                                      ? '…'
                                      : items[i].destination,
                                ),
                                subtitle: Text(
                                  '${items[i].source}'
                                  '${items[i].mode.isNotEmpty ? ' · ${items[i].mode}' : ''}'
                                  '${items[i].owner.isNotEmpty ? ' · ${items[i].owner}' : ''}',
                                  style: const TextStyle(fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // AUT-FILE-002: reveal the host
                                    // source in the file manager —
                                    // catches wrong-path mistakes
                                    // before the run does.
                                    if (items[i].source.isNotEmpty)
                                      IconButton(
                                        icon: Icon(
                                          Icons.folder_open,
                                          size: 16,
                                          semanticLabel: context.t(
                                            'Reveal source',
                                          ),
                                        ),
                                        tooltip: context.t('Reveal source'),
                                        onPressed: () => runHost('xdg-open', [
                                          File(items[i].source).parent.path,
                                        ]),
                                      ),
                                    // AUT-FILE-001: explicit reorder —
                                    // upload order matters when files
                                    // overwrite each other.
                                    IconButton(
                                      icon: Icon(
                                        Icons.arrow_upward,
                                        size: 16,
                                        semanticLabel: context.t('Move up'),
                                      ),
                                      tooltip: context.t('Move up'),
                                      onPressed: i == 0
                                          ? null
                                          : () => setDlg(() {
                                              final f = items.removeAt(i);
                                              items.insert(i - 1, f);
                                            }),
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        Icons.arrow_downward,
                                        size: 16,
                                        semanticLabel: context.t('Move down'),
                                      ),
                                      tooltip: context.t('Move down'),
                                      onPressed: i == items.length - 1
                                          ? null
                                          : () => setDlg(() {
                                              final f = items.removeAt(i);
                                              items.insert(i + 1, f);
                                            }),
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        Icons.edit,
                                        size: 16,
                                        semanticLabel: context.t('Edit'),
                                      ),
                                      onPressed: () async {
                                        final f = await _fileDialog(items[i]);
                                        if (f != null) {
                                          setDlg(() => items[i] = f);
                                        }
                                      },
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                        semanticLabel: context.t('Delete'),
                                      ),
                                      onPressed: () =>
                                          setDlg(() => items.removeAt(i)),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(context.t('Add file')),
                    onPressed: () async {
                      final f = await _fileDialog(null);
                      if (f != null) setDlg(() => items.add(f));
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.t('Done')),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        _files
          ..clear()
          ..addAll(items);
      });
      // AUT-FILE-002: warn early about sources that don't exist on
      // this host or destinations that aren't guest-absolute — the
      // engine would fail the run at provision time otherwise.
      final missing = [
        for (final f in items)
          if (!File(f.source).existsSync()) f.source,
      ];
      final badDest = [
        for (final f in items)
          if (!f.destination.startsWith('/')) f.destination,
      ];
      if (missing.isNotEmpty || badDest.isNotEmpty) {
        final parts = <String>[
          if (missing.isNotEmpty)
            context.t('missing host files: {0}', args: [missing.join(', ')]),
          if (badDest.isNotEmpty)
            context.t(
              'non-absolute guest paths: {0}',
              args: [badDest.join(', ')],
            ),
        ];
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(parts.join(' · '))));
      }
    }
  }

  Future<ProvisionFile?> _fileDialog(ProvisionFile? existing) async {
    final source = TextEditingController(text: existing?.source ?? '');
    final dest = TextEditingController(text: existing?.destination ?? '');
    final mode = TextEditingController(text: existing?.mode ?? '0644');
    final owner = TextEditingController(text: existing?.owner ?? 'root');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(context.t('Provision file')),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // AUT-FILE-002: native picker — a typo'd host path
              // surfaces in the dialog, not at provision time.
              PathPickerField(
                controller: source,
                label: context.t('Host path (source)'),
                isDirectory: false,
                allowEmpty: false,
              ),
              _dlgField(dest, context.t('Guest path (absolute)')),
              Row(
                children: [
                  Expanded(child: _dlgField(mode, context.t('Mode'))),
                  const SizedBox(width: 8),
                  Expanded(child: _dlgField(owner, context.t('Owner'))),
                ],
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(context.t('Cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: Text(context.t('Save')),
          ),
        ],
      ),
    );
    final result = ok == true && source.text.trim().isNotEmpty
        ? ProvisionFile(
            source: source.text.trim(),
            destination: dest.text.trim(),
            mode: mode.text.trim(),
            owner: owner.text.trim(),
          )
        : null;
    for (final c in [source, dest, mode, owner]) {
      c.dispose();
    }
    return result;
  }

  /// AUT-CMD-001: structured editor for `[[provision.commands]]` —
  /// named guest commands run over SSH after provisioning.
  Future<void> _editCommands() async {
    final items = List<ProvisionCommand>.of(_commands);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Provisioning commands')),
          content: SizedBox(
            width: 580,
            height: 420,
            child: Column(
              children: [
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            context.t(
                              'No commands — provisioning stops at packages/services/files',
                            ),
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        )
                      : ListView(
                          children: [
                            for (var i = 0; i < items.length; i++)
                              ListTile(
                                dense: true,
                                leading: const Icon(Icons.terminal, size: 18),
                                title: Text(items[i].name),
                                subtitle: Text(
                                  '${items[i].run}'
                                  '${items[i].asUser.isNotEmpty ? ' · as ${items[i].asUser}' : ''}'
                                  '${items[i].platforms.isNotEmpty ? ' · ${items[i].platforms.join(',')}' : ''}',
                                  style: const TextStyle(fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    if (_os != null &&
                                        !platformsCompatible(
                                          _os!.code,
                                          items[i].platforms,
                                        ))
                                      Tooltip(
                                        message: context.t(
                                          'Guest families: {0} — not applicable to {1}',
                                          args: [
                                            items[i].platforms
                                                .map(
                                                  (p) => _platformLabel(
                                                    context,
                                                    p,
                                                  ),
                                                )
                                                .join(', '),
                                            _os!.name,
                                          ],
                                        ),
                                        child: Icon(
                                          Icons.warning_amber,
                                          size: 16,
                                          color: Theme.of(ctx)
                                              .colorScheme
                                              .error,
                                        ),
                                      ),
                                    IconButton(
                                      icon: Icon(
                                        Icons.edit,
                                        size: 16,
                                        semanticLabel: context.t('Edit'),
                                      ),
                                      onPressed: () async {
                                        final c = await _commandDialog(
                                          items[i],
                                        );
                                        if (c != null) {
                                          setDlg(() => items[i] = c);
                                        }
                                      },
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                        semanticLabel: context.t('Delete'),
                                      ),
                                      onPressed: () =>
                                          setDlg(() => items.removeAt(i)),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(context.t('Add command')),
                    onPressed: () async {
                      final c = await _commandDialog(null);
                      if (c != null) setDlg(() => items.add(c));
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.t('Done')),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        _commands
          ..clear()
          ..addAll(items);
      });
    }
  }

  /// AUT-CMD-003: same risky-pattern scan the TOML editor applies —
  /// warns while typing, never blocks (the engine still runs the
  /// command verbatim).
  static const _riskyCommandPatterns = [
    'rm -rf',
    'mkfs',
    'dd if=',
    '> /dev/',
    '| sh',
    '| bash',
    'sudo ',
  ];

  Future<ProvisionCommand?> _commandDialog(ProvisionCommand? existing) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final run = TextEditingController(text: existing?.run ?? '');
    final asUser = TextEditingController(text: existing?.asUser ?? '');
    var reboot = existing?.reboot ?? false;
    final platforms = {...?existing?.platforms};
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          final risky = [
            for (final p in _riskyCommandPatterns)
              if (run.text.contains(p)) p,
          ];
          return AlertDialog(
            title: Text(context.t('Provisioning command')),
            content: SizedBox(
              width: 520,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _dlgField(name, context.t('Name (event/log identity)')),
                  _dlgField(
                    run,
                    context.t('Command (runs in the guest)'),
                    maxLines: 3,
                    onChanged: (_) => setDlg(() {}),
                  ),
                  if (risky.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: Row(
                        children: [
                          Icon(
                            Icons.warning_amber,
                            size: 14,
                            color: Theme.of(ctx).colorScheme.error,
                          ),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              context.t(
                                'Risky pattern(s): {0}',
                                args: [risky.join(', ')],
                              ),
                              style: Theme.of(ctx).textTheme.bodySmall
                                  ?.copyWith(
                                    color: Theme.of(ctx).colorScheme.error,
                                  ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  _dlgField(
                    asUser,
                    context.t('Run as (account name — empty = SSH user)'),
                  ),
                  // Guest families — the engine's platforms[] gate,
                  // picked from the catalogue family tags. Empty
                  // runs on every guest.
                  Text(
                    context.t('Guest families (empty = all)'),
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  Wrap(
                    spacing: 6,
                    children: [
                      for (final pl in guestPlatformIds)
                        FilterChip(
                          label: Text(_platformLabel(ctx, pl)),
                          selected: platforms.contains(pl),
                          visualDensity: VisualDensity.compact,
                          onSelected: (v) => setDlg(
                            () => v ? platforms.add(pl) : platforms.remove(pl),
                          ),
                        ),
                    ],
                  ),
                  CheckboxListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    title: Text(context.t('Reboot after this command')),
                    subtitle: Text(
                      context.t(
                        'Kernel/init changes — the engine reboots the '
                        'guest and re-dials SSH before continuing',
                      ),
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    value: reboot,
                    onChanged: (v) => setDlg(() => reboot = v ?? false),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: Text(context.t('Cancel')),
              ),
              FilledButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: Text(context.t('Save')),
              ),
            ],
          );
        },
      ),
    );
    final result =
        ok == true && name.text.trim().isNotEmpty && run.text.trim().isNotEmpty
        ? ProvisionCommand(
            name: name.text.trim(),
            run: run.text.trim(),
            asUser: asUser.text.trim(),
            reboot: reboot,
            platforms: platforms.toList(),
          )
        : null;
    for (final c in [name, run, asUser]) {
      c.dispose();
    }
    return result;
  }

  /// Structured editor for `[[provision.users]]` — extra guest
  /// accounts with optional groups/shell/sudoers and one
  /// authorized_keys line each.
  Future<void> _editUsers() async {
    final items = List<ProvisionUser>.of(_users);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Extra guest users')),
          content: SizedBox(
            width: 580,
            height: 420,
            child: Column(
              children: [
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            context.t(
                              'No extra users — only the identity '
                              'account above is created',
                            ),
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        )
                      : ListView(
                          children: [
                            for (var i = 0; i < items.length; i++)
                              ListTile(
                                dense: true,
                                leading: const Icon(
                                  Icons.person_outline,
                                  size: 18,
                                ),
                                title: Text(items[i].name),
                                subtitle: Text(
                                  [
                                    if (items[i].shell.isNotEmpty)
                                      items[i].shell,
                                    if (items[i].groups.isNotEmpty)
                                      items[i].groups.join(','),
                                    if (items[i].sudo) 'sudo',
                                    if (items[i].key.isNotEmpty)
                                      context.t('ssh key'),
                                  ].join(' · '),
                                  style: const TextStyle(fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: Icon(
                                        Icons.edit,
                                        size: 16,
                                        semanticLabel: context.t('Edit'),
                                      ),
                                      onPressed: () async {
                                        final u = await _userDialog(items[i]);
                                        if (u != null) {
                                          setDlg(() => items[i] = u);
                                        }
                                      },
                                    ),
                                    IconButton(
                                      icon: Icon(
                                        Icons.delete_outline,
                                        size: 16,
                                        semanticLabel: context.t('Delete'),
                                      ),
                                      onPressed: () =>
                                          setDlg(() => items.removeAt(i)),
                                    ),
                                  ],
                                ),
                              ),
                          ],
                        ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(context.t('Add user')),
                    onPressed: () async {
                      final u = await _userDialog(null);
                      if (u != null) setDlg(() => items.add(u));
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.t('Done')),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        _users
          ..clear()
          ..addAll(items);
      });
    }
  }

  Future<ProvisionUser?> _userDialog(ProvisionUser? existing) async {
    final name = TextEditingController(text: existing?.name ?? '');
    final shell = TextEditingController(text: existing?.shell ?? '');
    final groups = TextEditingController(
      text: existing?.groups.join(', ') ?? '',
    );
    final key = TextEditingController(text: existing?.key ?? '');
    var sudo = existing?.sudo ?? false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Guest user')),
          content: SizedBox(
            width: 520,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _dlgField(name, context.t('Username (POSIX account name)')),
                _dlgField(
                  shell,
                  context.t('Shell (absolute path, empty = default)'),
                ),
                _dlgField(
                  groups,
                  context.t('Supplementary groups (comma separated)'),
                ),
                _dlgField(
                  key,
                  context.t('SSH authorized key (ssh-ed25519 AAAA…)'),
                ),
                CheckboxListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.t('Passwordless sudo')),
                  subtitle: Text(
                    context.t('Adds a sudoers.d NOPASSWD entry'),
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  value: sudo,
                  onChanged: (v) => setDlg(() => sudo = v ?? false),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.t('Save')),
            ),
          ],
        ),
      ),
    );
    final uname = name.text.trim();
    final result = ok == true && uname.isNotEmpty
        ? ProvisionUser(
            name: uname,
            shell: shell.text.trim(),
            groups: [
              for (final g in groups.text.split(','))
                if (g.trim().isNotEmpty) g.trim(),
            ],
            sudo: sudo,
            key: key.text.trim(),
          )
        : null;
    for (final c in [name, shell, groups, key]) {
      c.dispose();
    }
    return result;
  }

  /// Structured editor for `[provision.sysctl]` — key=value rows
  /// persisted to /etc/sysctl.d/99-quickprovision.conf.
  Future<void> _editSysctl() async {
    final items = Map<String, String>.of(_sysctl);
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Kernel parameters (sysctl)')),
          content: SizedBox(
            width: 580,
            height: 420,
            child: Column(
              children: [
                Expanded(
                  child: items.isEmpty
                      ? Center(
                          child: Text(
                            context.t(
                              'No parameters — the guest keeps the '
                              'image defaults',
                            ),
                            style: Theme.of(ctx).textTheme.bodySmall,
                          ),
                        )
                      : ListView(
                          children: [
                            for (final k in items.keys.toList())
                              ListTile(
                                dense: true,
                                leading: const Icon(Icons.tune, size: 18),
                                title: Text(
                                  k,
                                  style: const TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 12,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  items[k]!,
                                  style: const TextStyle(fontSize: 11),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: IconButton(
                                  icon: Icon(
                                    Icons.delete_outline,
                                    size: 16,
                                    semanticLabel: context.t('Delete'),
                                  ),
                                  onPressed: () =>
                                      setDlg(() => items.remove(k)),
                                ),
                              ),
                          ],
                        ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    icon: const Icon(Icons.add, size: 16),
                    label: Text(context.t('Add parameter')),
                    onPressed: () async {
                      final e = await _sysctlDialog();
                      if (e != null) setDlg(() => items[e.$1] = e.$2);
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: Text(context.t('Done')),
            ),
          ],
        ),
      ),
    );
    if (saved == true && mounted) {
      setState(() {
        _sysctl
          ..clear()
          ..addAll(items);
      });
    }
  }

  Future<(String, String)?> _sysctlDialog() async {
    final k = TextEditingController();
    final v = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Sysctl parameter')),
          content: SizedBox(
            width: 460,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _dlgField(
                  k,
                  context.t('Key (e.g. fs.inotify.max_user_watches)'),
                  onChanged: (_) => setDlg(() {}),
                ),
                _dlgField(v, context.t('Value')),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed:
                  RegExp(r'^[A-Za-z0-9_][A-Za-z0-9_.\-]*$')
                      .hasMatch(k.text.trim())
                  ? () => Navigator.of(ctx).pop(true)
                  : null,
              child: Text(context.t('Save')),
            ),
          ],
        ),
      ),
    );
    final result = ok == true ? (k.text.trim(), v.text.trim()) : null;
    for (final c in [k, v]) {
      c.dispose();
    }
    return result;
  }

  Widget _dlgField(
    TextEditingController c,
    String label, {
    int maxLines = 1,
    ValueChanged<String>? onChanged,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: TextField(
      controller: c,
      maxLines: maxLines,
      onChanged: onChanged,
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        border: const OutlineInputBorder(),
      ),
    ),
  );

  Widget _field(
    TextEditingController c,
    String label, {
    double width = 200,
    bool obscure = false,
    int maxLines = 1,
  }) {
    // VISTA-027 V-200-2: the input label lives inside the border — at
    // large text scales a fixed 110px field truncates it ("CPU …").
    // Scale the field width with the text scaler (capped) so the label
    // always fits.
    final scale = MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0);
    return SizedBox(
      width: width * scale,
      child: TextField(
        controller: c,
        obscureText: obscure,
        maxLines: obscure ? 1 : maxLines,
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        onChanged: (_) => setState(() {}),
      ),
    );
  }
}
