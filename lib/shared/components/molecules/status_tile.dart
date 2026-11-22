import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

/// Pass/fail status row: leading state icon, label, per-row detail and
/// a trailing state word. When [explanation] is given the row becomes
/// an ExpansionTile so failures read as next steps, not just red icons
/// (DIAG-002). [optional] marks advisory checks — a missing optional
/// item renders neutral instead of an error (DIAG-103).
///
/// [remediation] is an optional widget (e.g. a copyable install
/// command) shown under the explanation on failing rows.
class StatusTile extends StatelessWidget {
  const StatusTile(
    this.label, {
    required this.ok,
    this.detail,
    this.explanation,
    this.optional = false,
    this.remediation,
    super.key,
  });

  final String label;
  final bool ok;
  final String? detail;
  final String? explanation;
  final bool optional;
  final Widget? remediation;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final state = ok
        ? context.t('OK')
        : optional
        ? context.t('Not installed (optional)')
        : context.t('Missing');
    final icon = Icon(
      ok
          ? Icons.check_circle
          : optional
          ? Icons.info_outline
          : Icons.cancel,
      color: ok
          ? scheme.primary
          : optional
          ? scheme.onSurfaceVariant
          : scheme.error,
    );
    // Uniform status column: the trailing badge is always just the
    // state word; per-row detail (version, path) lives in the subtitle.
    final stateText = Text(state);
    final d = detail;
    final subtitle = d == null ? null : Text(d);
    if (explanation == null) {
      return MergeSemantics(
        child: ListTile(
          dense: true,
          leading: icon,
          title: Text(label),
          subtitle: subtitle,
          trailing: stateText,
        ),
      );
    }
    // No MergeSemantics here: merging the focusable ExpansionTile
    // header with its children produces an illegal "focusable and
    // unfocusable" semantics node.
    return ExpansionTile(
      dense: true,
      leading: icon,
      title: Text(label),
      subtitle: subtitle,
      trailing: stateText,
      childrenPadding: const EdgeInsets.fromLTRB(56, 0, 16, 12),
      children: [
        Align(
          alignment: Alignment.centerLeft,
          child: Text(
            explanation!,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
        ?remediation,
      ],
    );
  }
}
