import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/features/machines/domain/vom_probe.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';

/// Localized label for a probe verdict. Exhaustive over the known
/// wire vocabulary; anything else renders as "unrecognized" with the
/// raw value preserved (QGUI-P0-004) instead of throwing.
String vomProbeVerdictLabel(BuildContext context, String verdict) =>
    switch (verdict) {
      'os-booted' => context.t('Boot test: OS booted'),
      'guest-active' => context.t('Boot test: guest active'),
      'guest-error' => context.t('Boot test: guest error'),
      'bios-only' => context.t('Boot test: BIOS screen only'),
      'inconclusive' => context.t('Boot test: inconclusive'),
      'qemu-error' => context.t('Boot test: QEMU error'),
      'shutdown' => context.t('Boot test: shutdown'),
      'no-media' => context.t('Boot test: no bootable media'),
      'not-downloaded' => context.t('Boot test: not downloaded'),
      _ => context.t('Boot test: unrecognized ({0})', args: [verdict]),
    };

/// Icon per verdict — distinct shapes so state never rides on colour
/// alone (QGUI-P0-056).
IconData vomProbeIconData(String verdict) => switch (verdict) {
  'os-booted' => Icons.check_circle_outline,
  'guest-active' => Icons.hourglass_empty,
  'guest-error' || 'qemu-error' || 'shutdown' => Icons.error_outline,
  'bios-only' || 'no-media' || 'not-downloaded' => Icons.warning_amber_outlined,
  _ => Icons.help_outline,
};

/// Colour per [VomProbeLevel]; `info` uses the theme's muted tone so
/// neutral verdicts don't read as warnings.
Color vomProbeColor(BuildContext context, VomProbeLevel level) {
  final scheme = Theme.of(context).colorScheme;
  return switch (level) {
    VomProbeLevel.ok => Colors.green,
    VomProbeLevel.info => scheme.onSurfaceVariant,
    VomProbeLevel.warn => Colors.orange,
    VomProbeLevel.bad => scheme.error,
  };
}

/// Compact icon badge for a probe report — tooltip carries the verdict
/// label plus the producer's detail line when present. Renders nothing
/// for a null report so call sites stay unconditional.
class VomProbeBadge extends StatelessWidget {
  const VomProbeBadge({required this.report, super.key});

  final VomProbeReport? report;

  @override
  Widget build(BuildContext context) {
    final report = this.report;
    if (report == null) return const SizedBox.shrink();
    final label = vomProbeVerdictLabel(context, report.verdict);
    final message = report.detail.isEmpty ? label : '$label — ${report.detail}';
    return Tooltip(
      message: message,
      child: Icon(
        vomProbeIconData(report.verdict),
        size: 18,
        color: vomProbeColor(context, report.level),
        semanticLabel: label,
      ),
    );
  }
}

/// ISO date for the report's [VomProbeReport.testedAt], or null.
String? vomProbeDate(VomProbeReport report) {
  final at = report.testedAt;
  if (at == null) return null;
  return '${at.year}-${at.month.toString().padLeft(2, '0')}-'
      '${at.day.toString().padLeft(2, '0')}';
}

/// Detail-pane summary line: verdict label, producer detail and test
/// date joined readably. Shared so the pane and the VM page cannot
/// drift apart.
String vomProbeSummary(BuildContext context, VomProbeReport report) {
  final parts = <String>[vomProbeVerdictLabel(context, report.verdict)];
  if (report.detail.isNotEmpty) parts.add(report.detail);
  final date = vomProbeDate(report);
  if (date != null) parts.add(date);
  return parts.join(' — ');
}

/// Dense tile for the VM overview page — self-hides when the VM has no
/// probe report so call sites stay unconditional.
class VomProbeTile extends ConsumerWidget {
  const VomProbeTile({required this.vmDir, super.key});

  /// VM payload directory holding `.vom-probe.json`.
  final String vmDir;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(vmProbeReportProvider(vmDir)).asData?.value;
    if (report == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: ListTile(
        leading: Icon(
          vomProbeIconData(report.verdict),
          color: vomProbeColor(context, report.level),
        ),
        title: Text(context.t('Boot test')),
        subtitle: Text(vomProbeSummary(context, report)),
        trailing: report.bootScript != null
            ? Text(
                report.bootScript!,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              )
            : null,
      ),
    );
  }
}
