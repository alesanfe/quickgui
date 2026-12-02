import 'package:flutter/material.dart';

/// Inline notice row shared by page banners: tinted icon, bold title,
/// small subtitle and an optional trailing action. Callers pick the
/// surface — `Material` strip under an app bar or a `Card` inside a
/// list — so the inner layout stays identical either way.
class NoticeBanner extends StatelessWidget {
  const NoticeBanner({
    required this.icon,
    required this.color,
    required this.title,
    this.subtitle,
    this.action,
    super.key,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final body = Row(
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
              if (subtitle != null)
                Text(subtitle!, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
        ?action,
      ],
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      child: body,
    );
  }
}
