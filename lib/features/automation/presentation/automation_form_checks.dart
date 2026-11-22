// Check/preset section builders for the automation page (OS pickers, basic fields, check chips, custom check).
// Same library (`part of` automation_page), extension on
// _AutomationPageState — split out of automation_form.dart.
// ignore_for_file: invalid_use_of_protected_member
part of 'automation_page.dart';

extension on _AutomationPageState {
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
      _os != null && !platformsCompatible(_os?.code ?? '', check.platforms);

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
}
