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
}
