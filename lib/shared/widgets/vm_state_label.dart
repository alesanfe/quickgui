import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

/// VM lifecycle state → localized label. `compact` shortens the
/// stale explanation for dense surfaces (dashboard badges).
String vmStateLabel(
  BuildContext context,
  String? state, {
  bool compact = false,
}) => switch (state) {
  'running' => context.t('Running'),
  'paused' => context.t('Paused'),
  'suspended' =>
    compact ? context.t('Suspended') : context.t('Suspended to disk'),
  'stale' =>
    compact
        ? context.t('Stale')
        : context.t('Stale (process exited unexpectedly)'),
  _ => context.t('Stopped'),
};

/// VM lifecycle state → color, matching the details/manager palette.
Color vmStateColor(BuildContext context, String? state) {
  final scheme = Theme.of(context).colorScheme;
  return switch (state) {
    'running' => Colors.green,
    'paused' => scheme.tertiary,
    'suspended' => scheme.tertiary,
    'stale' => scheme.error,
    _ => scheme.onSurfaceVariant,
  };
}

/// Compact dot + label status badge (dashboard metric rows).
class VmStateBadge extends StatelessWidget {
  const VmStateBadge(this.state, {super.key});

  final String state;

  @override
  Widget build(BuildContext context) {
    final color = vmStateColor(context, state);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(
          vmStateLabel(context, state, compact: true),
          style: TextStyle(color: color),
        ),
      ],
    );
  }
}
