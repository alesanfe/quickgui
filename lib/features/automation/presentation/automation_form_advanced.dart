// Advanced options + raw-TOML dialogs for the automation page.
// Same library (`part of` automation_page), extension on
// _AutomationPageState — split out of automation_form.dart.
// ignore_for_file: invalid_use_of_protected_member
part of 'automation_page.dart';

extension on _AutomationPageState {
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
              context.t('Re-verify every min (0 = once, this session)'),
              width: 230,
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
    // AUT-PERF-003: regenerating builds a profile from the form —
    // without a resolved target there is nothing honest to generate
    // (the chip can outlive a re-picked OS that nulled the version).
    if (!_formValid) return;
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
}
