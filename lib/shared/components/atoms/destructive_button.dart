import 'package:flutter/material.dart';

enum _DestructiveKind { filled, tonal, text }

/// Confirm button for destructive actions, painted with the theme's
/// error colors. `DestructiveButton.tonal` softens the fill for a
/// secondary destructive option; `DestructiveButton.text` is the
/// quietest variant for actions like "Force stop" inside dialogs.
class DestructiveButton extends StatelessWidget {
  const DestructiveButton({required this.label, this.onPressed, super.key})
    : _kind = .filled;

  const DestructiveButton.tonal({
    required this.label,
    this.onPressed,
    super.key,
  }) : _kind = .tonal;

  const DestructiveButton.text({required this.label, this.onPressed, super.key})
    : _kind = .text;

  final String label;
  final VoidCallback? onPressed;
  final _DestructiveKind _kind;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final child = Text(label);
    return switch (_kind) {
      .filled => FilledButton(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.error,
          foregroundColor: scheme.onError,
        ),
        onPressed: onPressed,
        child: child,
      ),
      .tonal => FilledButton.tonal(
        style: FilledButton.styleFrom(
          backgroundColor: scheme.errorContainer,
          foregroundColor: scheme.onErrorContainer,
        ),
        onPressed: onPressed,
        child: child,
      ),
      .text => TextButton(
        style: TextButton.styleFrom(foregroundColor: scheme.error),
        onPressed: onPressed,
        child: child,
      ),
    };
  }
}
