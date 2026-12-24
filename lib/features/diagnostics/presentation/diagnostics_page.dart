import 'package:file_picker/file_picker.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/app/app_version.dart';
import 'package:quickgui/features/diagnostics/domain/backend_preflight.dart';
import 'package:quickgui/features/diagnostics/domain/capability_skew.dart';
import 'package:quickgui/features/diagnostics/domain/diagnostics_report.dart';
import 'package:quickgui/features/diagnostics/presentation/report_problem_dialog.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/shared/dialogs/plain_text_dialog.dart';
import 'package:quickgui/features/machines/application/structured_action.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/components/molecules/copy_chip.dart';
import 'package:quickgui/shared/components/molecules/info_tile.dart';
import 'package:quickgui/shared/components/molecules/status_tile.dart';
import 'package:quickgui/shared/components/organisms/section_card.dart';
import 'package:quickgui/features/machines/providers/tracked_backend_provider.dart';
import 'package:quickgui/features/machines/presentation/shared/process_output_dialog.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/shared/components/molecules/responsive_action.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';
part 'diagnostics_sections.dart';
part 'diagnostics_widgets.dart';

/// Local diagnostics: backend, contract, tools, KVM, disk and capabilities.
/// Status is conveyed by icon + text, never by colour alone.
class DiagnosticsPage extends ConsumerWidget {
  const DiagnosticsPage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final report = ref.watch(diagnosticsProvider);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.t('Diagnostics')),
        actions: [
          ResponsiveAppAction(
            icon: Icons.refresh,
            label: context.t('Refresh'),
            tooltip: context.t('Refresh'),
            // DIAG-001: no point queueing a second run while one is
            // already collecting. Re-run BOTH the report and the
            // backend preflight — after installing a missing dep the
            // blocker must clear, not stay stale (PREFLIGHT-1202).
            onPressed: report.isLoading
                ? null
                : () {
                    ref.invalidate(diagnosticsProvider);
                    ref.invalidate(backendPreflightProvider);
                  },
          ),
          ResponsiveAppAction(
            icon: Icons.copy,
            label: context.t('Copy'),
            tooltip: context.t('Copy sanitised report'),
            onPressed: report.value == null
                ? null
                : () async {
                    final text = report.value!.toSanitizedText(
                      homeDirectory: ref.read(hostProbeProvider).homeDirectory,
                    );
                    await copyTextToClipboard(
                      context,
                      text,
                      message: context.t('Report copied'),
                    );
                  },
          ),
          ResponsiveAppAction(
            icon: Icons.save_alt,
            label: context.t('Save'),
            tooltip: context.t('Save report'),
            onPressed: report.value == null
                ? null
                : () async {
                    final text = report.value!.toSanitizedText(
                      homeDirectory: ref.read(hostProbeProvider).homeDirectory,
                    );
                    final uri = await FilePicker.saveFile(
                      dialogTitle: context.t('Save diagnostics report'),
                      fileName: 'quickgui-diagnostics.txt',
                      bytes: Uint8List.fromList(text.codeUnits),
                    );
                    if (uri == null || !context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          context.t(
                            'Report saved to {0}',
                            args: [uri.toFilePath()],
                          ),
                        ),
                      ),
                    );
                  },
          ),
          ResponsiveAppAction(
            icon: Icons.bug_report_outlined,
            label: context.t('Report a problem'),
            tooltip: context.t('Report a problem'),
            onPressed: report.value == null
                ? null
                : () => showDialog<void>(
                    context: context,
                    builder: (context) => ReportProblemDialog(
                      report: report.value!,
                      homeDirectory: ref.read(hostProbeProvider).homeDirectory,
                    ),
                  ),
          ),
          ResponsiveAppAction(
            icon: Icons.info_outline,
            label: context.t('About'),
            tooltip: context.t('About QuickGUI'),
            onPressed: () => showAboutDialog(
              context: context,
              applicationName: context.t('QuickGUI'),
              applicationVersion:
                  '${AppVersion.packageInfo?.version ?? 'dev'} (${AppVersion.packageInfo?.buildNumber ?? '?'})',
              applicationLegalese: context.t(
                'A frontend for quickemu — discover, download and manage VMs.',
              ),
            ),
          ),
        ],
      ),
      body: switch (report) {
        AsyncData(:final value) => _ReportView(value),
        // Error e2e: the probe can fail transiently (PATH races at
        // startup) — offer a retry instead of a dead-end message.
        AsyncError(:final error) => Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(presentedFailureMessage(context, error)),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(context.t('Retry')),
                onPressed: () {
                  ref.invalidate(diagnosticsProvider);
                  ref.invalidate(backendPreflightProvider);
                },
              ),
            ],
          ),
        ),
        _ => Center(
          child: CircularProgressIndicator(
            semanticsLabel: context.t('Loading'),
          ),
        ),
      },
    );
  }
}
