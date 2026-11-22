import 'package:flutter/material.dart';

/// Card that groups related rows under a Semantics header title —
/// the recurring "named section" surface used by diagnostics, settings
/// and detail panes.
class SectionCard extends StatelessWidget {
  const SectionCard(this.title, this.children, {super.key});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 12),
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: Semantics(
              header: true,
              child: Text(
                title,
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
          ),
          ...children,
        ],
      ),
    ),
  );
}
