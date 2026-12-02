import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';

/// ListTile for a failed async surface: error icon, title, reason and
/// a labelled refresh action. Keeps "could not load X — retry" tiles
/// identical across pages.
class ErrorRetryTile extends StatelessWidget {
  const ErrorRetryTile({
    required this.title,
    required this.subtitle,
    required this.onRetry,
    this.actionLabel,
    super.key,
  });

  final String title;
  final String subtitle;
  final VoidCallback onRetry;

  /// Tooltip/semantics of the trailing button — defaults to
  /// 'Refresh'; callers retrying a failed operation pass 'Retry'.
  final String? actionLabel;

  @override
  Widget build(BuildContext context) {
    final label = actionLabel ?? context.t('Refresh');
    return ListTile(
      leading: const Icon(Icons.error_outline),
      title: Text(title),
      subtitle: Text(subtitle),
      trailing: LabeledIconButton(
        icon: Icons.refresh,
        label: label,
        onPressed: onRetry,
      ),
    );
  }
}
