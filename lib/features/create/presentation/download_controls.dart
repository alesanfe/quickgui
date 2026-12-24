import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:quickgui/features/catalog/presentation/os_icon.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/shared/dialogs/message_dialog.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:tuple/tuple.dart';

import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/recommended_version.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/downloads/providers/download_tasks_provider.dart';
import 'package:quickgui/features/activity/presentation/activity_page.dart';
import 'package:quickgui/app/router/app_router.dart';
import 'package:go_router/go_router.dart';
import 'package:quickgui/features/catalog/presentation/operating_system_selection.dart';
import 'package:quickgui/features/catalog/presentation/version_selection.dart';
import 'package:quickgui/features/create/domain/artifact_probe.dart';
import 'package:quickgui/features/create/presentation/downloader_page_button.dart';
import 'package:quickgui/features/create/presentation/museum_metadata_card.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_parser.dart';
import 'package:formz/formz.dart';
import 'package:quickgui/features/machines/domain/forms/vm_inputs.dart';
import 'package:quickgui/features/machines/domain/library_pool.dart';
import 'package:quickgui/features/machines/domain/vm_profile.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_input_messages.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';
import 'package:quickgui/shared/components/molecules/dense_checkbox_tile.dart';
import 'package:quickgui/shared/dialogs/confirm_dialog.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';
part 'download_flow.dart';
part 'download_quickstart.dart';

/// Warn (but do not block) when free space in the working directory is
/// below this many bytes (~16 GB — a Windows/macOS image plus disk).
const int _lowSpaceBytes = 16 * 1024 * 1024 * 1024;

/// The three-step download control: pick an OS, a version, then start
/// the download after pre-flight checks and optional customisation.
class DownloadControls extends ConsumerStatefulWidget {
  const DownloadControls({super.key});

  @override
  ConsumerState<DownloadControls> createState() => _DownloadControlsState();
}

class _DownloadControlsState extends ConsumerState<DownloadControls> {
  OperatingSystem? _selectedOperatingSystem;
  Version? _selectedVersion;
  Option? _selectedOption;
  bool _checking = false;

  @override
  Widget build(BuildContext context) {
    var versionButtonLabel =
        _selectedVersion?.version ?? context.t('Select...');
    if (_selectedOption?.option.isNotEmpty ?? false) {
      versionButtonLabel = "$versionButtonLabel (${_selectedOption!.option})";
    }
    // QGUI-CREATE-002: the flow's progress is visible before picking —
    // completed steps are marked, the current step is highlighted and
    // every step stays tappable to go back without losing selections.
    final steps = <(String, bool, VoidCallback?)>[
      (
        context.t('Operating system'),
        _selectedOperatingSystem != null,
        () {
          Navigator.of(context)
              .push<OperatingSystem>(
                MaterialPageRoute(
                  fullscreenDialog: true,
                  builder: (context) => const OperatingSystemSelection(),
                ),
              )
              .then((selection) {
                if (!mounted) return;
                if (selection != null) _selectOs(selection);
              });
        },
      ),
      (
        context.t('Version'),
        _selectedVersion != null,
        _selectedOperatingSystem == null
            ? null
            : () {
                Navigator.of(context)
                    .push<Tuple2<Version, Option?>>(
                      MaterialPageRoute(
                        fullscreenDialog: true,
                        builder: (context) => VersionSelection(
                          operatingSystem: _selectedOperatingSystem!,
                        ),
                      ),
                    )
                    .then((selection) {
                      if (!mounted) return;
                      if (selection != null) {
                        setState(() {
                          _selectedVersion = selection.item1;
                          _selectedOption = selection.item2;
                        });
                      }
                    });
              },
      ),
      (
        context.t('Download'),
        false,
        _selectedVersion == null ? null : () => _startDownload(context),
      ),
    ];
    return Column(
      children: [
        // Single unified stepper — each button carries its step badge,
        // the selected value and the tap target (the former numbered-chip
        // row duplicated these exact actions). Download is the CTA.
        Row(
          children: [
            DownloaderPageButton(
              label: context.t("Operating system"),
              text: _selectedOperatingSystem?.name ?? context.t('Select...'),
              onPressed: steps[0].$3,
              icon: Icons.chevron_right,
              step: 1,
              done: steps[0].$2,
            ),
            // Disabled steps explain what is missing instead of just
            // greying out (QGUI-CREATE-004 / QGUI-UX-002).
            DownloaderPageButton(
              label: context.t('Version'),
              text: versionButtonLabel,
              onPressed: steps[1].$3,
              disabledReason: context.t('Select an operating system first'),
              icon: Icons.chevron_right,
              step: 2,
              done: steps[1].$2,
            ),
            DownloaderPageButton(
              label: context.t('Download'),
              text: context.t('Download'),
              busy: _checking,
              onPressed: steps[2].$3,
              disabledReason: context.t('Select a version first'),
              icon: Icons.download,
              step: 3,
              primary: true,
            ),
          ],
        ),
        _quickStart(context),
      ],
    );
  }
}
