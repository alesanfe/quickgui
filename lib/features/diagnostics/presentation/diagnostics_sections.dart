// Live probe sections: VFIO scan, inventory and plugin runners.
// Same library (diagnostics_page.dart).
part of 'diagnostics_page.dart';

class _VfioScanSection extends ConsumerStatefulWidget {
  const _VfioScanSection();

  @override
  ConsumerState<_VfioScanSection> createState() => _VfioScanSectionState();
}

class _VfioScanSectionState extends ConsumerState<_VfioScanSection> {
  List<VfioDevice>? _devices;
  bool _busy = false;
  String? _error;

  Future<void> _scan() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final devices = await ref.read(trackedBackendProvider).vfioScan();
      if (mounted) setState(() => _devices = devices);
    } catch (e) {
      if (mounted) setState(() => _error = presentedFailureMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => SectionCard(context.t('VFIO scan'), [
    if (_error != null) InfoTile(context.t('Error'), _error!),
    if (_devices != null && _devices!.isEmpty)
      InfoTile(context.t('Devices'), context.t('No passthrough candidates')),
    for (final d in _devices ?? const <VfioDevice>[]) ...[
      InfoTile(
        d.id ?? d.bdf ?? d.pci ?? context.t('Device'),
        [
          '${d.name ?? d.driver ?? ''}${d.iommuGroup != null ? ' · group ${d.iommuGroup}' : ''}',
          if (d.physfn != null) 'VF of ${d.physfn}',
          if (d.sriovTotalvfs != null)
            'PF: ${d.sriovNumvfs ?? '?'}/${d.sriovTotalvfs} VFs',
        ].join(' · '),
      ),
      // NET-11: surface the two real hazards — a device the host is
      // still driving, and IOMMU-group peers that would cross the
      // passthrough boundary together.
      if (d.inUseByHost && d.isNetwork)
        InfoTile(
          '',
          context.t(
            'Host is using this NIC — passthrough drops host connectivity',
          ),
        ),
      if (d.groupNonVfioPeer)
        InfoTile(
          '',
          context.t(
            'IOMMU group also holds {0} on host drivers — they cross together',
            args: [d.groupPeers.join(', ')],
          ),
        ),
    ],
    ListTile(
      leading: _busy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(),
            )
          : const Icon(Icons.memory),
      title: Text(
        _devices == null
            ? context.t('Scan passthrough devices')
            : context.t('Scan again'),
      ),
      onTap: _busy ? null : _scan,
    ),
  ]);
}

/// The global VM inventory the backend keeps (vms.json).
class _InventorySection extends ConsumerWidget {
  const _InventorySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inv = ref.watch(backendInventoryProvider);
    return inv.when(
      data: (vms) => vms.isEmpty
          ? const SizedBox.shrink()
          : SectionCard(context.t('Inventory'), [
              for (final e in vms.entries)
                InfoTile(
                  e.value.vm ?? e.key,
                  '${e.value.state ?? 'unknown'} — ${e.value.raw['dir'] ?? ''}',
                ),
            ]),
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}

/// quickemu-plugin-* found on PATH — each row can dispatch the plugin
/// with optional arguments (`--plugin <name> [args]`).
/// QGUI-P1-044: which host ports the cross-instance registry reports
/// as reserved. This is the global view the per-VM conflict check
/// cannot give — a port held by another quickgui instance on this
/// host explains conflicts the machine list alone never surfaces.
class _PortRegistrySection extends ConsumerWidget {
  const _PortRegistrySection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final registry = ref.watch(portRegistryProvider);
    return registry.when(
      data: (state) {
        if (!state.supported) return const SizedBox.shrink();
        if (state.reservations.isEmpty && state.ranges.isEmpty) {
          return SectionCard(context.t('Port registry'), [
            ListTile(
              dense: true,
              leading: const Icon(Icons.lan_outlined),
              title: Text(context.t('No ports reserved')),
              subtitle: Text(
                context.t(
                  'Ports are reserved while machines run and freed when they stop',
                ),
              ),
            ),
          ]);
        }
        return SectionCard(context.t('Port registry'), [
          for (final r in state.reservations)
            ListTile(
              dense: true,
              leading: const Icon(Icons.lan),
              title: Text(context.t('Port {0}', args: ['${r.port}'])),
              subtitle: Text(
                r.instance.isNotEmpty
                    ? context.t(
                        'Held by {0} (pid {1})',
                        args: [r.instance, '${r.pid ?? '?'}'],
                      )
                    : context.t('Held by pid {0}', args: ['${r.pid ?? '?'}']),
              ),
            ),
          for (final range in state.ranges)
            ListTile(
              dense: true,
              leading: const Icon(Icons.linear_scale),
              title: Text(
                context.t(
                  'Ports {0}–{1}',
                  args: ['${range.lo}', '${range.hi}'],
                ),
              ),
              subtitle: Text(range.note.isNotEmpty ? range.note : range.owner),
            ),
        ]);
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}

class _PluginsSection extends ConsumerWidget {
  const _PluginsSection();

  Future<void> _runPlugin(
    BuildContext context,
    WidgetRef ref,
    String name,
  ) async {
    final args = await showPlainTextDialog(
      context,
      title: context.t('Run {0}', args: [name]),
      label: context.t('Arguments (optional)'),
      confirmLabel: context.t('Run'),
    );
    if (args == null || !context.mounted) return;
    final result = await runVmAction(
      ref.read(trackedBackendProvider),
      'plugin',
      [
        '--plugin',
        name,
        // Split on whitespace; the backend resolves plugin names to
        // quickemu-plugin-* on PATH and rejects path components itself.
        ...args.split(RegExp(r'\s+')).where((a) => a.isNotEmpty),
      ],
    );
    if (!context.mounted) return;
    showProcessOutputDialog(context, [result]);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plugins = ref.watch(backendPluginsProvider);
    return plugins.when(
      data: (list) => list.isEmpty
          ? const SizedBox.shrink()
          : SectionCard(context.t('Plugins'), [
              for (final p in list)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.extension),
                  title: Text(p),
                  trailing: TextButton.icon(
                    onPressed: () => _runPlugin(context, ref, p),
                    icon: const Icon(Icons.play_arrow),
                    label: Text(context.t('Run')),
                  ),
                ),
            ]),
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }
}

/// Backend preflight: every host prerequisite with an actionable fix.
/// This is the surface portable artifacts (AppImage/.zip/.dmg) rely on —
/// no package manager resolves these, so each gap carries its own
/// remediation steps (PREFLIGHT-1201/1203).
class _PreflightSection extends ConsumerWidget {
  const _PreflightSection();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final preflight = ref.watch(backendPreflightProvider);
    return preflight.when(
      data: (pf) {
        // Only surface the section when there is something to fix — a
        // fully-healthy host already reads OK in the Tools/Host cards,
        // so an all-green preflight would be redundant noise.
        if (pf.blockers.isEmpty && pf.warnings.isEmpty) {
          return const SizedBox.shrink();
        }
        return SectionCard(context.t('Setup / dependencies'), [
          for (final item in pf.items)
            StatusTile(
              item.title,
              ok: item.isOk,
              detail: item.detail,
              optional: item.severity == PreflightSeverity.optional,
              explanation: item.isOk ? null : _explain(context, item),
              remediation: item.isOk ? null : _remediation(context, item),
            ),
        ]);
      },
      loading: () => const SizedBox.shrink(),
      error: (_, _) => const SizedBox.shrink(),
    );
  }

  String _explain(BuildContext context, PreflightItem item) {
    final base = switch (item.status) {
      PreflightStatus.degraded => context.t(
        'Found on disk but not on PATH — the app cannot run it until it is.',
      ),
      _ => context.t('Missing — required for virtual machines to work.'),
    };
    return item.foundAt == null ? base : '$base\n${item.foundAt}';
  }

  Widget? _remediation(BuildContext context, PreflightItem item) {
    if (item.remediation.isEmpty) return null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [for (final step in item.remediation) _step(context, step)],
    );
  }

  Widget _step(BuildContext context, RemediationStep step) {
    if (step.command != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ActionChip(
          avatar: const Icon(Icons.copy, size: 14),
          visualDensity: VisualDensity.compact,
          label: Text(
            step.command!,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 11.5),
          ),
          tooltip: context.t('Copy install command'),
          onPressed: () => copyTextToClipboard(context, step.command!),
        ),
      );
    }
    if (step.url != null) {
      return Padding(
        padding: const EdgeInsets.only(top: 6),
        child: ActionChip(
          avatar: const Icon(Icons.open_in_new, size: 14),
          visualDensity: VisualDensity.compact,
          label: Text(step.label),
          onPressed: () => launchUrl(Uri.parse(step.url!)),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Text(
        step.note ?? step.label,
        style: Theme.of(context).textTheme.bodySmall,
      ),
    );
  }
}
