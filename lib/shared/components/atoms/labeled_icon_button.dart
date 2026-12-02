import 'package:flutter/material.dart';
import 'package:quickgui/shared/widgets/labeled_icon.dart';

/// Icon-only action button whose tooltip and a11y label are the same
/// string — `tooltip` does not merge into the button's accessible name
/// on the Linux AT-SPI bridge, so the label also wraps the icon via
/// [labeledIcon]. One parameter keeps the two in sync by construction.
class LabeledIconButton extends StatelessWidget {
  const LabeledIconButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.iconSize,
    this.color,
    this.isSelected = false,
    this.visualDensity,
    this.padding,
    super.key,
  });

  final IconData icon;

  /// Tooltip text AND accessible name — pass a localized string.
  final String label;
  final VoidCallback? onPressed;
  final double? iconSize;
  final Color? color;
  final bool isSelected;
  final VisualDensity? visualDensity;
  final EdgeInsetsGeometry? padding;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    icon: labeledIcon(Icon(icon, size: iconSize), label),
    isSelected: isSelected,
    color: color,
    visualDensity: visualDensity,
    padding: padding,
    onPressed: onPressed,
  );
}
