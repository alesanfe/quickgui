import 'package:flutter/material.dart';

/// Small inline advisory note — tinted icon + wrapped text, used for
/// hints, impact notes and warnings inside cards and dialogs. Icon
/// size, gap and cross-axis alignment stay caller-controlled so
/// existing layouts keep their exact metrics.
class InlineNote extends StatelessWidget {
  const InlineNote({
    required this.icon,
    required this.child,
    this.color,
    this.iconSize = 16,
    this.gap = 6,
    this.crossAxisAlignment = CrossAxisAlignment.start,
    super.key,
  });

  final IconData icon;
  final Widget child;
  final Color? color;
  final double iconSize;
  final double gap;
  final CrossAxisAlignment crossAxisAlignment;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: crossAxisAlignment,
      children: [
        Icon(
          icon,
          size: iconSize,
          color: color ?? Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        SizedBox(width: gap),
        Expanded(child: child),
      ],
    );
  }
}
