import 'package:flutter/material.dart';
import 'package:quickgui/shared/widgets/disabled_reason.dart';

/// Wide labelled button used by the download controls (OS / Version /
/// Download). [busy] replaces the text with a progress indicator while
/// a pre-flight check is in flight. [disabledReason] explains a null
/// [onPressed] through the shared disabled-state pattern.
class DownloaderPageButton extends StatelessWidget {
  const DownloaderPageButton({
    required this.text,
    this.label,
    this.onPressed,
    this.busy = false,
    this.disabledReason,
    this.icon,
    this.step,
    this.done = false,
    this.primary = false,
    super.key,
  });

  final String? label;
  final String text;
  final VoidCallback? onPressed;
  final bool busy;
  final String? disabledReason;

  /// QGUI-CREATE-101: picker steps show a chevron, the final step a
  /// download glyph — the button is a navigation/launch action, not a
  /// plain label.
  final IconData? icon;

  /// Flow position (1-based). Renders a `n`/`✓` badge beside the label so
  /// one control carries both the step order and the selection value —
  /// the previous standalone numbered-chip row duplicated these taps.
  final int? step;

  /// Whether this step is already satisfied (badge becomes a check).
  final bool done;

  /// Renders the button as the filled primary CTA (the terminal step) —
  /// keeps the ElevatedButton type but gives it dominant styling.
  final bool primary;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    // Busy swaps the label for a spinner — keep an accessible name.
    final button = Semantics(
      label: busy ? text : null,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          foregroundColor: primary ? cs.onPrimary : cs.onSurface,
          backgroundColor: primary ? cs.primary : cs.surface,
        ),
        onPressed: busy ? null : onPressed,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(0, 16, 0, 16),
          child: busy
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Flexible(
                      child: Text(text, overflow: TextOverflow.ellipsis),
                    ),
                    if (icon != null) ...[
                      const SizedBox(width: 6),
                      Icon(icon, size: 18),
                    ],
                  ],
                ),
        ),
      ),
    );
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.all(4.0),
              child: Center(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (step != null) ...[
                      CircleAvatar(
                        radius: 9,
                        backgroundColor: done
                            ? cs.primary
                            : cs.surfaceContainerHighest,
                        child: done
                            ? Icon(Icons.check, size: 11, color: cs.onPrimary)
                            : Text(
                                '$step',
                                style: TextStyle(
                                  fontSize: 10,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                      ),
                      const SizedBox(width: 6),
                    ],
                    Flexible(
                      child: Text(
                        label?.toUpperCase() ?? '',
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          color: Theme.of(context)
                              .colorScheme
                              .onPrimaryContainer,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            if (disabledReason != null && onPressed == null && !busy)
              DisabledReason(reason: disabledReason!, child: button)
            else
              button,
          ],
        ),
      ),
    );
  }
}
