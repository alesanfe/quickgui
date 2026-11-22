import 'package:flutter/material.dart';

/// Wraps an icon in a Semantics label so icon-only buttons expose an
/// accessible name — `IconButton.tooltip` sits on a sibling node the
/// Linux AT-SPI bridge never merges into the button's name (verified
/// live with Orca; see the arch_test a11y contract). Use as the
/// `icon:` argument: `icon: labeledIcon(Icon(...), context.t(label))`.
Widget labeledIcon(Widget icon, String label) =>
    Semantics(label: label, child: icon);
