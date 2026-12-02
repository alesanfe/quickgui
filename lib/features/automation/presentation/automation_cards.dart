// Aux widgets for the automation page: unavailable notice, plan
// card, run card, status chip and step tile. Same library.
part of 'automation_page.dart';

/// Shown when `quickprovision` is not on PATH — the engine ships with
/// quickemu, so this usually means an older backend install.

class _UnavailableNotice extends StatelessWidget {
  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: EmptyState(
        icon: Icons.auto_awesome,
        title: context.t('The quickprovision binary was not found on PATH.'),
        message: context.t(
          'Automation runs need the quickprovision engine that ships '
          'with quickemu. Install or update quickemu and try again.',
        ),
      ),
    ),
  );
}

/// The resolved plan: target VM, provider, the steps the engine will
/// run and the artefacts it will create (QGUI-AUTO-101).

class PlanCard extends StatelessWidget {
  const PlanCard({required this.plan, required this.profile, super.key});

  final ProvisionPlan plan;
  final AutomationProfile profile;

  @override
  Widget build(BuildContext context) {
    final steps = plan.steps.isNotEmpty ? plan.steps : const <dynamic>[];
    final warnings = plan.warnings.isNotEmpty
        ? plan.warnings
        : const <dynamic>[];
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t('Plan — {0}', args: [plan.provider ?? 'auto']),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 8),
            // Target + resources: what the user is about to create.
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                Chip(
                  avatar: const Icon(Icons.computer, size: 16),
                  label: Text(
                    '${profile.name} — ${profile.os} ${profile.release}',
                  ),
                ),
                Chip(
                  label: Text(
                    context.t(
                      '{0} CPU · {1} RAM',
                      args: ['${profile.cpus}', profile.ram],
                    ),
                  ),
                ),
                Chip(label: Text('${profile.diskSize} disk')),
                if (profile.boot.isNotEmpty)
                  Chip(label: Text('boot ${profile.boot}')),
                if (profile.sshPort > 0)
                  Chip(label: Text('ssh :${profile.sshPort}')),
                if (profile.allowVisualInstall)
                  Chip(
                    avatar: const Icon(Icons.touch_app_outlined, size: 16),
                    label: Text(context.t('visual fallback')),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              context.t('Steps the engine will run:'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 4),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [for (final s in steps) Chip(label: Text('$s'))],
            ),
            const SizedBox(height: 8),
            // ONB-02: say plainly whether the run completes on its own
            // or stops at the graphical installer for the user. The
            // interactive case gets a banner — a run that "completes"
            // by opening a manual installer must not surprise anyone.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: plan.interactive
                    ? Theme.of(context).colorScheme.tertiaryContainer
                    : Theme.of(context).colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Row(
                children: [
                  Icon(
                    plan.interactive
                        ? Icons.touch_app_outlined
                        : Icons.bolt_outlined,
                    size: 16,
                    color: plan.interactive
                        ? Theme.of(context).colorScheme.onTertiaryContainer
                        : Colors.green,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      plan.interactive
                          ? context.t(
                              'Requires interaction — the run downloads '
                              'the image and opens the installer window; '
                              'you finish the setup by hand. No '
                              'provisioning, verify or sealed snapshot.',
                            )
                          // Appliance plans end at launch on purpose —
                          // the pre-imaged disk is the installed system.
                          : (steps.isNotEmpty && steps.last == 'launch')
                          ? context.t(
                              'Boots a ready system — the image is the '
                              'installed OS, nothing to set up.',
                            )
                          : context.t(
                              'Fully unattended — no interaction needed '
                              'until the VM is sealed.',
                            ),
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(
              context.t(
                    'Creates {0}/ with the disk and {0}.conf',
                    args: [profile.name],
                  ) +
                  (profile.snapshot.isNotEmpty
                      ? context.t(
                          ', plus snapshot "{0}"',
                          args: [profile.snapshot],
                        )
                      : '') +
                  (profile.shutdown
                      ? context.t(', and shuts down when done')
                      : ''),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            if (profile.checks.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                context.t(
                  'Post-install checks: {0}',
                  args: [profile.checks.map((c) => c.name).join(', ')],
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
            for (final w in warnings)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Icon(
                      Icons.warning_amber,
                      size: 18,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    const SizedBox(width: 6),
                    Expanded(child: Text('$w')),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Live run view: step list, progress bar, verify results and the
/// event log tail.

Future<void> _confirmReconfigure(BuildContext context, WidgetRef ref) async {
  final ok = await showConfirmDialog(
    context,
    title: context.t('Re-apply provisioning?'),
    message: context.t(
      'This re-runs the packages, services, files, commands and '
      'checks from the profile over SSH on the installed guest. '
      'The VM is booted if needed and keeps running — nothing '
      'is reinstalled.',
    ),
    confirmLabel: context.t('Re-apply'),
  );
  if (ok && context.mounted) {
    try {
      await ref
          .read(automationControllerProvider.notifier)
          .reconfigureCurrent();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }
}

/// Same confirmation for a discovered run — pins --run to that run's
/// id so the engine borrows the right sshPort when several completed
/// runs share the VM dir.

Future<void> _confirmReconfigureExternal(
  BuildContext context,
  WidgetRef ref,
  AutomationRunSummary s,
) async {
  final ok = await showConfirmDialog(
    context,
    title: context.t('Re-apply provisioning?'),
    message: context.t(
      'This re-runs the packages, services, files, commands and '
      'checks from the profile over SSH on {0}. The VM is booted '
      'if needed and keeps running — nothing is reinstalled.',
      args: [s.vmDir],
    ),
    confirmLabel: context.t('Re-apply'),
  );
  if (ok && context.mounted) {
    try {
      await ref
          .read(automationControllerProvider.notifier)
          .reconfigureExternal(s);
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    }
  }
}

/// AUT-RUN-004/007: runs discovered on disk — external (CLI/batch)
/// origins the GUI did not launch. Inspection is read-only; Resume is
/// the only mutating action and goes through the engine's resume.
/// Re-scans on a timer so runs finished elsewhere appear without a
/// manual refresh (AUT-RUN-005).

String _errorHint(BuildContext context, String code) {
  return switch (code) {
    'BAD_PROFILE' => context.t(
      "Fix the profile TOML — Raw TOML mode shows the parser's "
      'line/column — then plan again.',
    ),
    'NO_PROVIDER' => context.t(
      'The engine could not pick an install provider — check '
      'system.os/release or set automation.provider explicitly.',
    ),
    'RESUME_LIVE' => context.t(
      'Another runner still owns this run — wait for it or cancel '
      'it before resuming.',
    ),
    'RESUME' => context.t(
      'Nothing resumable was found — start a new run instead.',
    ),
    'KEYPAIR' || 'PORTS' => context.t(
      'Host resource problem (SSH keypair or free port) — check '
      'the Diagnostics page and retry.',
    ),
    'STEP_FAILED' => context.t(
      'Open Diagnostics for the serial/seed tails, then Resume — '
      'the run continues at the failed step.',
    ),
    'INSTALL_TIMEOUT' => context.t(
      'The installer did not finish in time — check Diagnostics '
      '(serial/seed tails, screenshots) and consider raising '
      'install_timeout_min or enabling the visual fallback.',
    ),
    'NO_MANIFEST' => context.t(
      'No SHA256SUMS manifest in this run — it may predate '
      'integrity sealing or failed before sealing.',
    ),
    'CANCELLED' => '',
    _ => context.t(
      'Check Diagnostics and Evidence for details, then Resume '
      'if the failure is transient.',
    ),
  };
}

/// Action on a needsManualReview check row — records the operator's
/// verdict into `<artifactsDir>/manual-reviews.json` so the human
/// decision lands in the run evidence alongside verify-results.json.

String _readinessLabel(BuildContext context, RunReadiness r) => switch (r) {
  RunReadiness.ready => context.t('Ready'),
  RunReadiness.readyWithWarnings => context.t('Ready with warnings'),
  RunReadiness.unsafeForPurpose => context.t('Unsafe for purpose'),
  RunReadiness.failed => context.t('Failed'),
  RunReadiness.pending => context.t('Pending'),
};

String _readinessShort(BuildContext context, RunReadiness r) => switch (r) {
  RunReadiness.ready => context.t('ready'),
  RunReadiness.readyWithWarnings => context.t('warnings'),
  RunReadiness.unsafeForPurpose => context.t('unsafe'),
  RunReadiness.failed => context.t('failed'),
  RunReadiness.pending => context.t('pending'),
};
