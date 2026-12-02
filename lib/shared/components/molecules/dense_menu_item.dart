import 'package:flutter/material.dart';

/// Dense [PopupMenuItem] row shared by the action menus — icon + label
/// in a zero-padding [ListTile] so iconed entries scan faster than
/// bare text lines. [color] tints both for destructive entries;
/// [iconSize] shrinks the glyph on compact menus.
PopupMenuItem<String> denseMenuItem(
  BuildContext context, {
  required String value,
  required IconData icon,
  required String label,
  Color? color,
  double? iconSize,
}) => PopupMenuItem(
  value: value,
  child: ListTile(
    leading: Icon(icon, color: color, size: iconSize),
    title: Text(label, style: color == null ? null : TextStyle(color: color)),
    dense: true,
    contentPadding: EdgeInsets.zero,
  ),
);
