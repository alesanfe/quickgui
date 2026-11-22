import 'package:flutter/material.dart';

/// Dense label→value row — the value is selectable so users can copy
/// paths, versions and ids straight out of diagnostics surfaces.
class InfoTile extends StatelessWidget {
  const InfoTile(this.label, this.value, {this.icon, super.key});

  final String label;
  final String value;
  final IconData? icon;

  @override
  Widget build(BuildContext context) => ListTile(
    dense: true,
    leading: Icon(icon ?? Icons.info_outline),
    title: Text(label),
    subtitle: SelectableText(value),
  );
}
