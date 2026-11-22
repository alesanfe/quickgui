import 'package:flutter/material.dart';

/// Empty-collection placeholder: large muted icon + title + message,
/// plus an optional call-to-action [action] (e.g. a "Create" button).
/// Callers own the surrounding surface — wrap in `Card`/`Center`/`Padding`
/// as the layout requires.
class EmptyState extends StatelessWidget {
  const EmptyState({
    required this.icon,
    required this.title,
    required this.message,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String message;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Icon(
          icon,
          size: 48,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: 12),
        Text(title, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 8),
        Text(message, textAlign: TextAlign.center),
        ?action,
      ],
    );
  }
}
