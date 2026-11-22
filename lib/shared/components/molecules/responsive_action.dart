import 'package:flutter/material.dart';
import 'package:quickgui/shared/layout/app_breakpoints.dart';

/// App-bar action that shows a visible label at desktop widths —
/// icon-only action rows are ambiguous, so ≥1150px they render as
/// labelled text buttons and compact mode keeps icon + tooltip.
/// Shared by the machine manager (M-12) and diagnostics (VISTA-037).
class ResponsiveAppAction extends StatelessWidget {
  const ResponsiveAppAction({
    required this.icon,
    required this.label,
    required this.tooltip,
    this.onPressed,
    super.key,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    if (context.showsActionLabels) {
      // Tooltip kept on the labelled variant — a11y name stays stable
      // and tests/tooling can still find the action by its tooltip.
      return Tooltip(
        message: tooltip,
        child: TextButton.icon(
          onPressed: onPressed,
          icon: Icon(icon, size: 18),
          label: Text(label),
        ),
      );
    }
    return IconButton(
      tooltip: tooltip,
      icon: Icon(icon, semanticLabel: tooltip),
      onPressed: onPressed,
    );
  }
}
