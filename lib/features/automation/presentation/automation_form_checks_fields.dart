// Same library (`part of` automation_page), extension on
// _AutomationPageState — setState/friends stay legal inside these parts.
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
    return InlineNote(
      icon: Icons.info_outline,
      crossAxisAlignment: CrossAxisAlignment.center,
      child: Text(
        context.t(
          'Downloads an OS image (typically 2–6 GB), allocates a {0} disk and runs an unattended install — usually 5–20 minutes.',
          args: [disk],
        ),
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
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
          .map((p) => platformLabel(context, p))
          .join(', ');
      return '$base — '
          '${context.t('Guest families: {0}', args: [families])}';
    }
    return base;
  }

  /// platforms[] value → localized family label — every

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
                  label: Text(checkPresetLabel(context, preset)),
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
        // presets. Deletable chips keep the list honest, and the add
        // action sits inside the same Wrap so it never detaches from
        // the collection it mutates.
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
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
                    onDeleted: () => setState(() => _customChecks.removeAt(i)),
                  ),
                ),
              ActionChip(
                avatar: const Icon(Icons.add, size: 16),
                label: Text(context.t('Add custom check')),
                onPressed: _formValid ? _addCustomCheck : null,
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// AUT-VER-002: custom check dialog — name (unique), a type picker
  /// switching the parameter fields, plus shared severity/timeout/
  /// retries. The engine compiles typed params to safe shell, so
  /// structured types avoid escaping hazards in the profile.
}

/// Display label for a check-bundle preset — shared by the preset
/// chips and the custom-check dialog's preset dropdown.
String checkPresetLabel(BuildContext context, String preset) =>
    switch (preset) {
      'basic' => context.t('Basic'),
      'standard' => context.t('Standard'),
      'full' => context.t('Full'),
      'production' => context.t('Production'),
      _ => preset,
    };

/// Display label for a guest platform id — shared by the platform
/// chips in the automation form and the custom-check dialog.
String platformLabel(BuildContext context, String platform) =>
    catalogTagLabel(context, platform);
