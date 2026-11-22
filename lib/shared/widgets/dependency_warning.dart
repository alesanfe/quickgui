import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/app/router/app_router.dart';
import 'package:quickgui/features/diagnostics/domain/backend_preflight.dart';
import 'package:quickgui/features/diagnostics/presentation/diagnostics_page.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';

/// Persistent warning shown when the virtualization backend
/// (quickemu/quickget) is not usable. Lists the specific prerequisites
/// the preflight found missing so portable artifacts (AppImage/.zip/.dmg)
/// — which have no package manager to resolve them — get an actionable
/// message instead of a generic "not found". Offers a path to
/// Diagnostics for the full remediation steps.
class DependencyWarning extends ConsumerWidget {
  const DependencyWarning({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(backendAvailableProvider);
    final preflight = ref.watch(backendPreflightProvider);

    // Show the card only when the backend is confirmed unusable. While
    // either probe is still loading we stay silent to avoid flashing.
    final backendMissing = switch (available) {
      AsyncData(:final value) => !value,
      _ => false,
    };
    final blockers = switch (preflight) {
      AsyncData(:final value) => value.blockers,
      _ => const <PreflightItem>[],
    };
    final showWarning = backendMissing || blockers.isNotEmpty;
    if (!showWarning) return const SizedBox.shrink();

    final scheme = Theme.of(context).colorScheme;
    // Name the concrete gaps when the preflight has them; otherwise fall
    // back to the generic backend message.
    final detail = blockers.isNotEmpty
        ? blockers.map((b) => b.title).join(', ')
        : context.t('Quickemu was not found in your PATH');
    return Padding(
      padding: const EdgeInsets.all(12),
      child: Card(
        color: scheme.errorContainer,
        child: ListTile(
          leading: Icon(Icons.warning_amber, color: scheme.onErrorContainer),
          title: Text(
            context.t('Missing virtualization backend'),
            style: TextStyle(color: scheme.onErrorContainer),
          ),
          subtitle: Text(
            '$detail. '
            '${context.t('Downloads and virtual machines will not work until it is installed. See Diagnostics for fix steps.')}',
            style: TextStyle(color: scheme.onErrorContainer),
          ),
          trailing: TextButton(
            onPressed: () =>
                Navigator.of(context)
                    .push(appRoute<void>(const DiagnosticsPage())),
            child: Text(context.t('Open diagnostics')),
          ),
        ),
      ),
    );
  }
}
