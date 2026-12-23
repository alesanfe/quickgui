// Wizard step builders for the create flow — origin/system/
// resources/integration/review. Same library (`part of`
// create_wizard_page), extension on the page State.
// Extension members on _CreateWizardPageState are part of the same
// library, but `setState` is @protected on State and the analyzer
// does not treat extension code as State instance members.
// ignore_for_file: invalid_use_of_protected_member
part of 'create_wizard_page.dart';

extension on _CreateWizardPageState {
  Step _originStep() => Step(
    title: Text(context.t('Origin')),
    content: RadioGroup<bool>(
      groupValue: _import,
      onChanged: (v) {
        setState(() => _import = v ?? false);
        _persistDraft();
      },
      child: Column(
        children: [
          RadioListTile<bool>(
            title: Text(context.t('Download with quickget')),
            subtitle: Text(context.t('Pick an image from the catalogue')),
            value: false,
          ),
          RadioListTile<bool>(
            title: Text(context.t('Import a disk image')),
            subtitle: Text(context.t('ISO, qcow2, vdi, vmdk, vhdx or raw')),
            value: true,
          ),
        ],
      ),
    ),
  );

  Step _systemStep() => Step(
    title: Text(context.t('System')),
    content: _import
        ? Text(
            _importDone
                ? context.t('Image imported — continue to review.')
                : context.t('You will pick the disk image at the end.'),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                leading: _os == null
                    ? const Icon(Icons.computer)
                    : OsIcon(
                        code: _os!.code,
                        icons: ref.watch(osIconsProvider),
                        size: 24,
                      ),
                title: Text(context.t('Operating system')),
                subtitle: Text(_os?.name ?? context.t('Select...')),
                onTap: _pickOs,
              ),
              ListTile(
                leading: const Icon(Icons.tag),
                title: Text(context.t('Version')),
                subtitle: Text(
                  _version == null
                      ? context.t('Select...')
                      : '${_version!.version}'
                            '${(_option?.option ?? '').isNotEmpty ? ' (${_option!.option})' : ''}',
                ),
                onTap: _pickVersion,
              ),
            ],
          ),
  );

  Step _resourcesStep() => Step(
    title: Text(context.t('Resources')),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _profile.id,
          decoration: InputDecoration(labelText: context.t('Profile')),
          items: [
            for (final p in vmProfiles)
              DropdownMenuItem(value: p.id, child: Text(p.name)),
          ],
          onChanged: (id) {
            if (id == null) return;
            final p = vmProfiles.firstWhere(
              (e) => e.id == id,
              orElse: () => _profile,
            );
            setState(() {
              _profile = p;
              _profileAuto = false;
              if (p.id != 'custom') {
                _ram = SizeInput.pure(p.ram.isEmpty ? '4G' : p.ram, true);
                _cores = CpuCoresInput.pure(p.cpuCores);
                _disk = SizeInput.pure(
                  p.diskSize.isEmpty ? '64G' : p.diskSize,
                  true,
                );
              }
            });
            _persistDraft();
          },
        ),
        const SizedBox(height: 8),
        // Progressive disclosure: preset profiles show their effective
        // values collapsed under "Advanced options" — expanding keeps
        // them editable (the review step lists them as overrides).
        // The 'custom' profile means "choose every resource yourself",
        // so its fields are never hidden.
        if (_profile.id == 'custom')
          _resourceFields()
        else
          ExpansionTile(
            tilePadding: EdgeInsets.zero,
            childrenPadding: EdgeInsets.zero,
            title: Text(context.t('Advanced options')),
            subtitle: Text(
              [
                _resVal(_ram.value),
                _resVal(_cores.value, ' vCPU'),
                _resVal(_disk.value),
              ].join(' · '),
            ),
            children: [_resourceFields()],
          ),
      ],
    ),
  );

  /// Empty resource fields mean "backend default" — show an honest
  /// dash in the collapsed summary instead of a blank slot.
  String _resVal(String v, [String unit = '']) => v.isEmpty ? '—' : '$v$unit';

  Widget _resourceFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      TextFormField(
        key: ValueKey('w-ram-${_profile.id}-$_draftEpoch'),
        initialValue: _ram.value,
        onChanged: (v) {
          setState(() => _ram = SizeInput.dirty(v, true));
          _persistDraftSoon();
        },
        decoration: InputDecoration(
          labelText: context.t('RAM'),
          errorText: context.sizeError(_ram.displayError),
        ),
      ),
      TextFormField(
        key: ValueKey('w-cores-${_profile.id}-$_draftEpoch'),
        initialValue: _cores.value,
        onChanged: (v) {
          setState(() => _cores = CpuCoresInput.dirty(v));
          _persistDraftSoon();
        },
        decoration: InputDecoration(
          labelText: context.t('CPU cores'),
          errorText: context.cpuCoresError(_cores.displayError),
        ),
      ),
      TextFormField(
        key: ValueKey('w-disk-${_profile.id}-$_draftEpoch'),
        initialValue: _disk.value,
        onChanged: (v) {
          setState(() => _disk = SizeInput.dirty(v, true));
          _persistDraftSoon();
        },
        decoration: InputDecoration(
          labelText: context.t('Disk size'),
          errorText: context.sizeError(_disk.displayError),
        ),
      ),
    ],
  );

  Step _integrationStep() => Step(
    title: Text(context.t('Integration')),
    content: Column(
      children: [
        SwitchListTile(
          title: Text(context.t('Start the machine after creation')),
          value: _startAfter,
          onChanged: (v) {
            setState(() => _startAfter = v);
            _persistDraft();
          },
        ),
        ListTile(
          title: Text(context.t('Display viewer')),
          trailing: DropdownButton<String>(
            value: _viewer,
            items: [
              DropdownMenuItem(value: '', child: Text(context.t('Automatic'))),
              DropdownMenuItem(
                value: 'spicy',
                child: Text(context.t('SPICE (spicy)')),
              ),
              DropdownMenuItem(
                value: 'remote-viewer',
                child: Text(context.t('Remote Viewer (remote-viewer)')),
              ),
              DropdownMenuItem(
                value: 'none',
                child: Text(context.t('No viewer')),
              ),
            ],
            onChanged: (v) {
              setState(() => _viewer = v ?? '');
              _persistDraft();
            },
          ),
        ),
      ],
    ),
  );

  Step _reviewStep() => Step(
    title: Text(context.t('Review')),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_import)
          ListTile(
            leading: const Icon(Icons.upload_file),
            title: Text(context.t('Import a disk image')),
          )
        else ...[
          ListTile(
            leading: const Icon(Icons.download),
            title: Text(
              '${_os?.name ?? ''} ${_version?.version ?? ''}'
              '${(_option?.option ?? '').isNotEmpty ? ' (${_option!.option})' : ''}',
            ),
            subtitle: Text(_profile.name),
          ),
          // Museum metadata recap for curator editions — renders
          // nothing for plain catalogue downloads.
          MuseumMetadataCard(
            detail: _option?.detail,
            slug: _option?.option ?? '',
          ),
          // Typed recap rows for the known overrides; anything else the
          // profile injects (tpm, secureboot…) is listed verbatim so raw
          // keys stay honest instead of pretending to be labels.
          for (final (label, key) in [
            (context.t('Memory'), 'ram'),
            (context.t('CPU cores'), 'cpu_cores'),
            (context.t('Disk size'), 'disk_size'),
            (context.t('Display viewer'), 'viewer'),
          ])
            if (_confOverrides[key] case final v?)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(label),
                trailing: Text(v),
              ),
          for (final e in _confOverrides.entries)
            if (!const {
              'ram',
              'cpu_cores',
              'disk_size',
              'viewer',
            }.contains(e.key))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(e.key),
                trailing: Text(e.value),
              ),
        ],
      ],
    ),
  );
}
