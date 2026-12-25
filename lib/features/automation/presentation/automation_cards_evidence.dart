part of 'automation_page.dart';

class _DiagnosticsSection extends StatelessWidget {
  const _DiagnosticsSection({required this.run});

  final AutomationRun run;

  @override
  Widget build(BuildContext context) {
    final d = run.diagnostics!;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Text(
          context.t('Diagnostics'),
          style: Theme.of(context).textTheme.titleSmall,
        ),
        if (d.reason.isNotEmpty || d.phase.isNotEmpty)
          Text(
            '${d.reason}${d.phase.isNotEmpty ? ' · ${d.phase}' : ''}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        if (d.serialTail.isNotEmpty)
          _TailTile(
            title: context.t('Serial output'),
            body: d.serialTail,
            truncated: d.serialTruncated,
          ),
        if (d.seedTail.isNotEmpty)
          _TailTile(
            title: context.t('Seed requests'),
            body: d.seedTail,
            truncated: d.seedTruncated,
          ),
        for (final s in d.screenshots)
          ListTile(
            dense: true,
            leading: const Icon(Icons.screenshot_outlined, size: 20),
            title: Text(s),
            trailing: TextButton(
              onPressed: () => _EvidenceSection.openArtifact(run, s),
              child: Text(context.t('Open')),
            ),
          ),
        for (final e in d.errors)
          Text(e, style: TextStyle(color: Theme.of(context).colorScheme.error)),
      ],
    );
  }
}

/// Collapsed tail of a log — the full file stays in the artifact dir.

class _TailTile extends StatelessWidget {
  const _TailTile({
    required this.title,
    required this.body,
    required this.truncated,
  });

  final String title;
  final String body;
  final bool truncated;

  @override
  Widget build(BuildContext context) {
    return ExpansionTile(
      dense: true,
      tilePadding: EdgeInsets.zero,
      title: Text(
        truncated ? '$title (${context.t('tail')})' : title,
        style: Theme.of(context).textTheme.bodyMedium,
      ),
      children: [
        SizedBox(
          width: double.infinity,
          child: SelectableText(
            body,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
      ],
    );
  }
}

/// AUT-EVI-005: typed artifact inventory from the `artifacts` event —
/// sealed badge, per-file type/size/hash and safe open actions. Paths
/// are validated against the artifact directory before use (AUT-SEC-003).

class _EvidenceSection extends ConsumerStatefulWidget {
  const _EvidenceSection({required this.run});

  final AutomationRun run;

  /// Rejects traversal/absolute paths smuggled through the event —
  /// only plain basenames under artifactDirectory may be opened.
  static bool safeName(String path) => isSafeArtifactName(path);

  static Future<void> openArtifact(AutomationRun run, String name) async {
    final dir = run.artifactDirectory.isNotEmpty
        ? run.artifactDirectory
        : run.artifactsDir;
    if (dir.isEmpty || !safeName(name)) return;
    try {
      await runHost('xdg-open', ['$dir/$name']);
    } catch (_) {
      // No opener / spawn failure — nothing sensible to surface here.
    }
  }

  static Future<void> openDir(AutomationRun run) async {
    final dir = run.artifactDirectory.isNotEmpty
        ? run.artifactDirectory
        : run.artifactsDir;
    if (dir.isEmpty) return;
    try {
      await runHost('xdg-open', [dir]);
    } catch (_) {
      // No opener / spawn failure — nothing sensible to surface here.
    }
  }

  @override
  ConsumerState<_EvidenceSection> createState() => _EvidenceSectionState();
}

class _EvidenceSectionState extends ConsumerState<_EvidenceSection> {
  AutomationIntegrityResult? _verdict;
  bool _verifying = false;

  /// AUT-EVI-001: type filter — screenshots/logs/checksums group
  /// separately so the inventory stays scannable on big runs.
  String _typeFilter = '';

  Future<void> _verify() async {
    setState(() {
      _verifying = true;
      _verdict = null;
    });
    AutomationIntegrityResult? result;
    try {
      result = await ref
          .read(automationControllerProvider.notifier)
          .verifyArtifacts();
    } catch (_) {
      result = null;
    }
    if (!mounted) return;
    setState(() {
      _verifying = false;
      _verdict = result;
    });
    if (result == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(context.t('Integrity check unavailable'))),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final run = widget.run;
    final dir = run.artifactDirectory.isNotEmpty
        ? run.artifactDirectory
        : run.artifactsDir;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(),
        Row(
          children: [
            Expanded(
              child: Text(
                context.t('Evidence'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
            if (run.artifactSealed)
              const Icon(Icons.verified, size: 16, color: Colors.green),
            if (dir.isNotEmpty) ...[
              TextButton.icon(
                icon: _verifying
                    ? const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.fact_check_outlined, size: 16),
                label: Text(context.t('Verify integrity')),
                onPressed: _verifying ? null : _verify,
              ),
              LabeledIconButton(
                icon: Icons.folder_open,
                label: context.t('Open artifacts folder'),
                iconSize: 18,
                onPressed: () => _EvidenceSection.openDir(run),
              ),
            ],
          ],
        ),
        if (_verdict != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Text(
              _verdict!.isValid
                  ? context.t(
                      'Integrity OK — {0}/{1} files match SHA256SUMS',
                      args: ['${_verdict!.ok}', '${_verdict!.checked}'],
                    )
                  : context.t(
                      'Integrity FAILED — {0}/{1} files bad or missing',
                      args: ['${_verdict!.bad}', '${_verdict!.checked}'],
                    ),
              style: TextStyle(
                color: _verdict!.isValid ? Colors.green : Colors.red,
                fontSize: 12,
              ),
            ),
          ),
        // Type filter — only rendered when the run has >6 artifacts
        // of mixed types (small runs don't need the chrome).
        if (run.artifacts.length > 6 &&
            run.artifacts.map((a) => a.type).toSet().length > 1)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: DropdownButtonHideUnderline(
              child: DropdownButton<String>(
                isDense: true,
                value: _typeFilter,
                hint: Text(
                  context.t('All types'),
                  style: const TextStyle(fontSize: 12),
                ),
                items: [
                  DropdownMenuItem(
                    value: '',
                    child: Text(context.t('All types')),
                  ),
                  for (final t
                      in run.artifacts.map((a) => a.type).toSet().toList()
                        ..sort())
                    DropdownMenuItem(value: t, child: Text(t)),
                ],
                onChanged: (v) => setState(() => _typeFilter = v ?? ''),
              ),
            ),
          ),
        for (final a in run.artifacts)
          if (_EvidenceSection.safeName(a.path) &&
              (_typeFilter.isEmpty || a.type == _typeFilter))
            ListTile(
              dense: true,
              leading: Icon(switch (a.type) {
                'screenshot' => Icons.screenshot_outlined,
                'serial-log' ||
                'http-log' ||
                'event-log' => Icons.article_outlined,
                'checksums' => Icons.fingerprint,
                'summary' => Icons.summarize_outlined,
                _ => Icons.insert_drive_file_outlined,
              }, size: 20),
              title: Text(a.path),
              subtitle: Text(
                '${a.type} · ${a.size} B'
                '${a.sha256.isNotEmpty ? ' · ${a.sha256.substring(0, a.sha256.length > 12 ? 12 : a.sha256.length)}…' : ''}',
                style: const TextStyle(fontSize: 11),
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // AUT-EVI-006: screenshots preview in-app (PPM
                  // decoded natively); "Open" stays the external
                  // escape hatch for every artifact type.
                  if (a.type == 'screenshot' && dir.isNotEmpty)
                    LabeledIconButton(
                      icon: Icons.image_outlined,
                      label: context.t('Preview'),
                      iconSize: 16,
                      onPressed: () =>
                          showPpmPreview(context, '$dir/${a.path}'),
                    ),
                  LabeledIconButton(
                    icon: Icons.open_in_new,
                    label: context.t('Open'),
                    iconSize: 16,
                    onPressed: () => _EvidenceSection.openArtifact(run, a.path),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.run});

  final AutomationRun run;

  @override
  Widget build(BuildContext context) {
    final (label, color) = switch (run.status) {
      AutomationRunStatus.running => (
        context.t('Running'),
        Theme.of(context).colorScheme.primary,
      ),
      AutomationRunStatus.completed => (context.t('Completed'), Colors.green),
      AutomationRunStatus.failed => (
        context.t('Failed'),
        Theme.of(context).colorScheme.error,
      ),
      AutomationRunStatus.cancelled => (
        context.t('Cancelled'),
        Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      AutomationRunStatus.idle => (
        context.t('Idle'),
        Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    };
    return Chip(
      label: Text(label),
      side: BorderSide(color: color),
    );
  }
}

class _StepTile extends StatelessWidget {
  const _StepTile({required this.step});

  final AutomationStep step;

  @override
  Widget build(BuildContext context) {
    final (icon, color) = switch (step.status) {
      AutomationStepStatus.pending => (
        Icons.radio_button_unchecked,
        Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      AutomationStepStatus.running => (
        Icons.hourglass_top,
        Theme.of(context).colorScheme.primary,
      ),
      AutomationStepStatus.done => (Icons.check_circle, Colors.green),
      AutomationStepStatus.failed => (
        Icons.error,
        Theme.of(context).colorScheme.error,
      ),
    };
    return ListTile(
      dense: true,
      leading: Icon(icon, color: color, size: 20),
      title: Text('${step.index}. ${step.id}'),
      subtitle: step.error.isNotEmpty
          ? Text(
              step.error,
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            )
          : step.message.isNotEmpty
          ? Text(step.message, maxLines: 1, overflow: TextOverflow.ellipsis)
          : null,
    );
  }
}

/// AUT-ERR-003: structured error code → the action that resolves it.
/// Returns '' for codes that need no hint (CANCELLED is self-explanatory)
/// and a generic pointer for anything the engine adds later.

class _ManualReviewAction extends StatefulWidget {
  const _ManualReviewAction({required this.check, required this.artifactsDir});

  final VerifyResult check;
  final String artifactsDir;

  @override
  State<_ManualReviewAction> createState() => _ManualReviewActionState();
}

class _ManualReviewActionState extends State<_ManualReviewAction> {
  String _verdict = '';

  Future<void> _record(String verdict) async {
    final f = File('${widget.artifactsDir}/manual-reviews.json');
    var rows = <Map<String, Object?>>[];
    try {
      rows = (jsonDecode(f.readAsStringSync()) as List)
          .cast<Map<String, Object?>>();
    } catch (_) {}
    rows.add({
      'check': widget.check.name,
      'verdict': verdict,
      'at': DateTime.now().toUtc().toIso8601String(),
    });
    try {
      // Verdicts are user-generated evidence — atomic write, never a torn
      // JSON the next review session fails to parse.
      writeStringAtomicSync(
        f.path,
        const JsonEncoder.withIndent('  ').convert(rows),
      );
    } catch (_) {
      return; // unwritable artifacts dir — the verdict stays unsaved.
    }
    if (mounted) setState(() => _verdict = verdict);
  }

  @override
  Widget build(BuildContext context) {
    if (_verdict.isNotEmpty) {
      return Text(
        _verdict == 'approved'
            ? context.t('reviewed ✓')
            : context.t('rejected ✗'),
      );
    }
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        LabeledIconButton(
          icon: Icons.check_circle_outline,
          label: context.t('Mark reviewed'),
          iconSize: 20,
          onPressed: () => _record('approved'),
        ),
        LabeledIconButton(
          icon: Icons.cancel_outlined,
          label: context.t('Mark rejected'),
          iconSize: 20,
          onPressed: () => _record('rejected'),
        ),
      ],
    );
  }
}

// ── Readiness (AUT-VER-005) ──────────────────────────────────────

Color _readinessColor(BuildContext context, RunReadiness r) => switch (r) {
  RunReadiness.ready => Colors.green,
  RunReadiness.readyWithWarnings => Colors.orange,
  RunReadiness.unsafeForPurpose => Colors.purple,
  RunReadiness.failed => Theme.of(context).colorScheme.error,
  RunReadiness.pending => Theme.of(context).disabledColor,
};

Widget _readinessChip(BuildContext context, RunReadiness r) => Chip(
  avatar: Icon(
    switch (r) {
      RunReadiness.ready => Icons.check_circle,
      RunReadiness.readyWithWarnings => Icons.warning_amber,
      RunReadiness.unsafeForPurpose => Icons.gpp_bad,
      RunReadiness.failed => Icons.error,
      RunReadiness.pending => Icons.hourglass_empty,
    },
    size: 12,
    color: _readinessColor(context, r),
  ),
  label: Text(
    _readinessLabel(context, r),
    style: const TextStyle(fontSize: 11),
  ),
  visualDensity: VisualDensity.compact,
  side: BorderSide(color: _readinessColor(context, r)),
);
