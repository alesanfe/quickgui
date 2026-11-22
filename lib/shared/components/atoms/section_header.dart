import 'package:flutter/material.dart';

/// Titled row that opens a content section — Semantics header for a11y.
///
/// Two densities: the default [prominent] = false renders compact
/// `titleSmall` in the primary colour (settings-section style);
/// `prominent` = true renders `titleMedium` with an optional trailing
/// widget (activity-section style).
class SectionHeader extends StatelessWidget {
  const SectionHeader(
    this.title, {
    this.trailing,
    this.prominent = false,
    super.key,
  });

  final String title;
  final Widget? trailing;
  final bool prominent;

  @override
  Widget build(BuildContext context) {
    final style = prominent
        ? Theme.of(context).textTheme.titleMedium
        : Theme.of(context).textTheme.titleSmall
              ?.copyWith(color: Theme.of(context).colorScheme.primary);
    return Padding(
      padding: prominent
          ? const EdgeInsets.only(bottom: 8)
          : const EdgeInsets.only(top: 8, bottom: 4),
      child: Row(
        children: [
          Expanded(
            child: Semantics(header: true, child: Text(title, style: style)),
          ),
          ?trailing,
        ],
      ),
    );
  }
}
