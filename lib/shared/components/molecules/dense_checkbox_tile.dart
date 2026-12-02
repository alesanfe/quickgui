import 'package:flutter/material.dart';

/// Dense checkbox row — the house style for option lists inside
/// dialogs, filter sheets and provisioning forms (dense + zero content
/// padding). Wraps [CheckboxListTile] so the repeated flag pair lives
/// in one place; [controlAffinity] stays null (platform default)
/// unless a leading checkbox is wanted.
class DenseCheckboxTile extends StatelessWidget {
  const DenseCheckboxTile({
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
    this.secondary,
    this.controlAffinity,
    super.key,
  });

  final Widget title;
  final bool? value;
  final ValueChanged<bool?>? onChanged;
  final Widget? subtitle;
  final Widget? secondary;
  final ListTileControlAffinity? controlAffinity;

  @override
  Widget build(BuildContext context) {
    return CheckboxListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      controlAffinity: controlAffinity,
      title: title,
      subtitle: subtitle,
      secondary: secondary,
      value: value,
      onChanged: onChanged,
    );
  }
}
