// Report body widgets: parsed report view, section card, info and
// status tiles. Same library (diagnostics_page.dart).
part of 'diagnostics_page.dart';

class _ReportView extends StatelessWidget {
  const _ReportView(this.r);
  final DiagnosticsReport r;

  /// Every failing required check, deduplicated — the "Needs attention"
  /// card at the top makes problems visible without scanning each
  /// section. Optional missing tools are advisories, not failures.
  List<Widget> _needsAttention(BuildContext context) => [
    if (!r.backendAvailable)
      _Status(
        context.t('Backend found'),
        ok: false,
        explanation: context.t(
          'Quickgui drives the quickemu/quickget commands on PATH. Install quickemu and restart Quickgui.',
        ),
      ),
    if (!r.contractCompatible)
      _Status(
        context.t('API contract'),
        ok: false,
        detail: r.contractVersion == null
            ? context.t('None')
            : context.t('version {0}', args: ['${r.contractVersion}']),
        explanation: context.t(
          'The structured JSON command contract between Quickgui and the quickemu backend. Quickgui requires contract v1 — a missing or incompatible contract means VM operations fail until quickemu is updated.',
        ),
      ),
    // REL-003: manifest-vs-runtime skew that breaks or degrades
    // declared capabilities — same attention tier as contract drift.
    for (final f in r.capabilitySkew.where((f) => f.isWarning))
      _Status(
        _skewLabel(context, f),
        ok: false,
        detail: _skewDetail(context, f),
        explanation: _skewExplanation(context, f),
      ),
    if (!r.kvmAvailable)
      _Status(
        'KVM',
        ok: false,
        explanation: context.t(
          'Hardware virtualisation makes guests fast. Enable VT-x/AMD-V in firmware and check /dev/kvm permissions.',
        ),
      ),
    for (final e in r.tools.entries)
      if (!e.value && !_optionalTools.contains(e.key))
        _Status(
          e.key,
          ok: false,
          explanation: _toolExplanations(context, e.key),
        ),
    if ((r.freeSpaceBytes ?? 1 << 40) < (10 << 30))
      _Status(
        context.t('Free space'),
        ok: false,
        detail: r.freeSpaceBytes == null
            ? context.t('Unknown')
            : formatBytes(r.freeSpaceBytes!),
        explanation: context.t(
          'VM creation and resizes need room to grow — free space or move the working directory.',
        ),
      ),
  ];

  @override
  Widget build(BuildContext context) {
    final attention = _needsAttention(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        if (attention.isNotEmpty)
          SectionCard(context.t('Needs attention'), attention),
        const _PreflightSection(),
        SectionCard(context.t('Versions'), [
          InfoTile('Quickgui', r.quickguiVersion),
          InfoTile('quickemu', r.backendVersion ?? context.t('Unknown')),
          _Status(
            // DIAG-101: 'Contract version 1 · OK' read as jargon — name
            // the thing and what happens when it is missing.
            context.t('API contract'),
            ok: r.contractCompatible,
            detail: r.contractVersion == null
                ? context.t('None')
                : context.t('version {0}', args: ['${r.contractVersion}']),
            explanation: context.t(
              'The structured JSON command contract between Quickgui and the quickemu backend. Quickgui requires contract v1 — a missing or incompatible contract means VM operations fail until quickemu is updated.',
            ),
          ),
        ]),
        SectionCard(context.t('Host'), [
          _Status(
            context.t('Backend found'),
            ok: r.backendAvailable,
            explanation: context.t(
              'Quickgui drives the quickemu/quickget commands on PATH. Install quickemu and restart Quickgui.',
            ),
          ),
          _Status(
            'KVM',
            ok: r.kvmAvailable,
            explanation: context.t(
              'Hardware virtualisation makes guests fast. Enable VT-x/AMD-V in firmware and check /dev/kvm permissions.',
            ),
          ),
          InfoTile(context.t('Working directory'), r.workingDirectory),
          InfoTile(
            context.t('Free space'),
            r.freeSpaceBytes == null
                ? context.t('Unknown')
                : formatBytes(r.freeSpaceBytes!),
          ),
        ]),
        SectionCard(context.t('Tools'), [
          // DIAG-103: a missing optional tool is not a broken system —
          // it renders neutral with an explanation instead of red
          // 'Missing'.
          for (final e in r.tools.entries)
            _Status(
              e.key,
              ok: e.value,
              optional: _optionalTools.contains(e.key),
              explanation: _toolExplanations(context, e.key),
            ),
        ]),
        SectionCard(context.t('Backend compatibility'), [
          _Status(
            context.t('Structured contract'),
            ok: r.contractCompatible,
            detail: r.contractVersion?.toString() ?? context.t('None'),
          ),
          // REL-003: every skew finding — warnings repeat the
          // attention card, info findings (degraded flags) live here.
          for (final f in r.capabilitySkew)
            _Status(
              _skewLabel(context, f),
              ok: !f.isWarning,
              optional: !f.isWarning,
              detail: _skewDetail(context, f),
            ),
        ]),
        if (r.capabilities.isNotEmpty)
          SectionCard(context.t('Capabilities'), [
            for (final e in r.capabilities.entries) _Status(e.key, ok: e.value),
          ]),
        if (r.hostInfo.isNotEmpty)
          SectionCard(context.t('Host info'), [
            for (final e in r.hostInfo.entries)
              if (e.value is bool)
                _Status(e.key, ok: e.value as bool)
              else
                InfoTile(e.key, '${e.value}'),
          ]),
        if (r.backendAvailable) const _VfioScanSection(),
        if (r.backendAvailable) const _InventorySection(),
        if (r.backendAvailable) const _PortRegistrySection(),
        if (r.backendAvailable) const _PluginsSection(),
      ],
    );
  }
}

/// Tools Quickgui can work without — used by DIAG-103 to mark them
/// optional instead of sounding an alarm.
const _optionalTools = {'swtpm', 'spicy', 'zsync', 'socat'};

String? _toolExplanations(BuildContext context, String tool) => switch (tool) {
  'quickemu' || 'quickget' => context.t(
    'Required — the app drives this tool for every VM operation.',
  ),
  'qemu-img' => context.t('Required for disk creation and resizing.'),
  'swtpm' => context.t(
    'Optional — only needed for Windows/macOS guests that use a TPM.',
  ),
  'spicy' => context.t(
    'Optional — opens the console of running machines; another viewer can replace it.',
  ),
  'zsync' => context.t('Optional — speeds up differential downloads.'),
  'socat' => context.t(
    'Optional — used by some networking features and QMP socket probes.',
  ),
  _ => null,
};

/// REL-003 skew finding → display strings. Kinds are stable enum
/// values; every user-visible word goes through `context.t`.
String _skewLabel(BuildContext context, CapabilitySkewFinding f) =>
    switch (f.kind) {
      CapabilitySkewKind.backendBelowMinimum => context.t(
        'Backend below minimum version',
      ),
      CapabilitySkewKind.missingBackendTool => context.t(
        'Missing backend tool: {0}',
        args: [f.subject],
      ),
      CapabilitySkewKind.legacyBackend => context.t('Legacy backend'),
      CapabilitySkewKind.degradedBackendFeatures => context.t(
        'Degraded backend features',
      ),
    };

String? _skewDetail(BuildContext context, CapabilitySkewFinding f) =>
    switch (f.kind) {
      CapabilitySkewKind.backendBelowMinimum => context.t(
        'found {0} — requires {1} or newer',
        args: [f.subject, f.detail ?? '?'],
      ),
      CapabilitySkewKind.missingBackendTool => context.t(
        '{0} implemented capabilities need it',
        args: ['${f.count}'],
      ),
      CapabilitySkewKind.legacyBackend => null,
      CapabilitySkewKind.degradedBackendFeatures => context.t(
        '{0} reported flags are off',
        args: ['${f.count}'],
      ),
    };

String? _skewExplanation(BuildContext context, CapabilitySkewFinding f) =>
    switch (f.kind) {
      CapabilitySkewKind.backendBelowMinimum => context.t(
        'The installed quickemu predates the minimum version this Quickgui build was validated against — update quickemu to restore full capability coverage.',
      ),
      CapabilitySkewKind.missingBackendTool => context.t(
        'The capability manifest declares features that shell out to this tool, but it is not installed — those actions will fail until it is on PATH.',
      ),
      CapabilitySkewKind.legacyBackend => context.t(
        'The backend answered but reported no capability matrix — it predates the structured contract, so Quickgui falls back to slower legacy command parsing.',
      ),
      CapabilitySkewKind.degradedBackendFeatures => null,
    };

/// Debian/Ubuntu package providing each probed tool — shown as a
/// copyable `apt install` command when the tool is missing (DIAG-002).
/// quickget ships inside the quickemu package.
const _toolPackages = {
  'quickemu': 'quickemu',
  'quickget': 'quickemu',
  'qemu-img': 'qemu-utils',
  'swtpm': 'swtpm',
  'spicy': 'spice-client-gtk3',
  'zsync': 'zsync',
  'socat': 'socat',
  'ssh-keygen': 'openssh-client',
};

class _Status extends StatelessWidget {
  const _Status(
    this.label, {
    required this.ok,
    this.detail,
    this.explanation,
    this.optional = false,
  });
  final String label;
  final bool ok;
  final String? detail;
  final bool optional;
  final String? explanation;

  @override
  Widget build(BuildContext context) => StatusTile(
    label,
    ok: ok,
    detail: detail,
    explanation: explanation,
    optional: optional,
    remediation: !ok && _toolPackages.containsKey(label)
        ? _aptChip(context, label)
        : null,
  );
}

/// Remediation affordance: the concrete `apt install` command for a
/// missing tool, copyable — not just "something is missing" (DIAG-002).
Widget _aptChip(BuildContext context, String label) => Align(
  alignment: Alignment.centerLeft,
  child: Padding(
    padding: const EdgeInsets.only(top: 6),
    child: ActionChip(
      avatar: const Icon(Icons.copy, size: 14),
      visualDensity: VisualDensity.compact,
      label: Text(
        'sudo apt install ${_toolPackages[label]}',
        style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
      ),
      tooltip: context.t('Copy install command'),
      onPressed: () => copyTextToClipboard(
        context,
        'sudo apt install ${_toolPackages[label]}',
      ),
    ),
  ),
);
