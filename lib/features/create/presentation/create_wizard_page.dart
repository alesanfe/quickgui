import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:formz/formz.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:go_router/go_router.dart';
import 'package:tuple/tuple.dart';

import 'package:quickgui/app/router/app_router.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/activity/presentation/activity_page.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/presentation/operating_system_selection.dart';
import 'package:quickgui/features/catalog/presentation/os_icon.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';
import 'package:quickgui/features/catalog/presentation/version_selection.dart';
import 'package:quickgui/features/create/presentation/import_image.dart';
import 'package:quickgui/features/create/domain/artifact_probe.dart';
import 'package:quickgui/features/create/domain/wizard_draft.dart';
import 'package:quickgui/features/create/presentation/museum_metadata_card.dart';
import 'package:quickgui/features/downloads/providers/download_tasks_provider.dart';
import 'package:quickgui/infrastructure/quickemu/quickemu_parser.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/domain/forms/vm_inputs.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/features/machines/domain/vm_profile.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_input_messages.dart';
import 'package:quickgui/shared/dialogs/message_dialog.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/shared/widgets/bytes_formatter.dart';
import 'package:quickgui/shared/dialogs/confirm_dialog.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';
part 'create_wizard_steps.dart';

/// Warn (but do not block) when free space is below ~16 GB.
const int _lowSpaceBytes = 16 * 1024 * 1024 * 1024;

/// Guided five-step creation flow:
/// origin → system → resources → integration → review.
/// The final step runs the same pre-flight checks as the inline Create
/// page, then hands the work to the activity centre.
class CreateWizardPage extends ConsumerStatefulWidget {
  const CreateWizardPage({super.key});

  @override
  ConsumerState<CreateWizardPage> createState() => _CreateWizardPageState();
}

class _CreateWizardPageState extends ConsumerState<CreateWizardPage> {
  int _step = 0;

  /// ACC-02: the Back control disappears on step 0 — after any step
  /// transition the focus must land on a control that survives, or it
  /// is stranded on a removed widget (same failure the report wizard
  /// had). A dedicated node on Continue can't work — the Stepper keeps
  /// every step's controls mounted in collapsed cross-fades — so the
  /// transition targets this container; Tab then walks in naturally.
  final _stepFocus = FocusNode(debugLabel: 'create-wizard-step');

  /// QGUI-P0-017: bumped every time a draft is restored or discarded —
  /// the resource TextFormFields key on it, because `initialValue`
  /// only applies at construction and a restored draft must rebuild
  /// them rather than fight their already-committed text.
  var _draftEpoch = 0;

  /// Restoration bookkeeping: set once a draft was applied so the
  /// banner can offer the discard action, plus whether catalogue
  /// re-resolution dropped anything (the catalogue changed since the
  /// draft was saved).
  var _draftRestored = false;
  var _draftCatalogMismatch = false;

  /// Debounce for the keystroke-driven inputs — discrete choices
  /// persist immediately, text edits persist 400ms after the last one.
  Timer? _draftDebounce;

  @override
  void initState() {
    super.initState();
    unawaited(_restoreDraft());
  }

  @override
  void dispose() {
    _draftDebounce?.cancel();
    _stepFocus.dispose();
    super.dispose();
  }

  void _goToStep(int step) {
    setState(() => _step = step);
    _persistDraft();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _stepFocus.requestFocus();
    });
  }

  bool _import = false;
  bool _importDone = false;
  bool _checking = false;

  OperatingSystem? _os;
  Version? _version;
  Option? _option;
  late VmProfile _profile = vmProfiles.first;
  // ONB-04: while the profile came from recommendedProfileFor (not the
  // user's dropdown choice) it may be re-derived once the release is
  // known — e.g. Windows 7 must not keep the TPM/Secure Boot profile.
  var _profileAuto = true;
  var _ram = const SizeInput.pure('4G', true);
  var _cores = const CpuCoresInput.pure('4');
  var _disk = const SizeInput.pure('64G', true);
  String _viewer = '';
  bool _startAfter = true;

  bool _stepValid(int step) => switch (step) {
    0 => true,
    1 => _import || _version != null,
    2 => Formz.validate([_ram, _cores, _disk]),
    3 => true,
    4 => true,
    _ => false,
  };

  Map<String, String> get _confOverrides => {
    if (_ram.value.trim().isNotEmpty) 'ram': _ram.value.trim().toUpperCase(),
    if (_cores.value.trim().isNotEmpty) 'cpu_cores': _cores.value.trim(),
    if (_disk.value.trim().isNotEmpty)
      'disk_size': _disk.value.trim().toUpperCase(),
    if (_viewer.isNotEmpty) 'viewer': _viewer,
    ..._profile.extraConf,
  };

  /// S-09 precedence: profile recommendation > global default >
  /// hardcoded. Prefills the resource inputs from [p].
  void _applyProfileDefaults(VmProfile p) {
    final d = ref.read(uiPreferencesProvider);
    _ram = SizeInput.pure(
      p.ram.isNotEmpty
          ? p.ram
          : (d.vmDefaultRam.isNotEmpty ? d.vmDefaultRam : '4G'),
      true,
    );
    _cores = CpuCoresInput.pure(
      p.cpuCores.isNotEmpty ? p.cpuCores : d.vmDefaultCpuCores,
    );
    _disk = SizeInput.pure(
      p.diskSize.isNotEmpty
          ? p.diskSize
          : (d.vmDefaultDiskSize.isNotEmpty ? d.vmDefaultDiskSize : '64G'),
      true,
    );
  }

  /// Re-derives the recommended profile now that the release is known
  /// — only while the user hasn't picked a profile manually.
  void _refreshRecommendedProfile() {
    if (!_profileAuto || _os == null) return;
    final p = recommendedProfileFor(_os!.code, release: _version?.version);
    if (p.id == _profile.id) return;
    _profile = p;
    _applyProfileDefaults(p);
  }

  // ---- QGUI-P0-017: draft persistence ----

  WizardDraft get _draft => WizardDraft(
    step: _step,
    importImage: _import,
    osCode: _os?.code,
    version: _version?.version,
    option: _option?.option,
    profileId: _profile.id,
    profileAuto: _profileAuto,
    ram: _ram.value,
    cores: _cores.value,
    disk: _disk.value,
    viewer: _viewer,
    startAfter: _startAfter,
    savedAt: DateTime.now().toUtc(),
  );

  /// Immediate persist for discrete choices (origin, os/version,
  /// profile, viewer, toggles, step moves). Best-effort: a failed
  /// prefs write must never break the wizard itself.
  void _persistDraft() {
    unawaited(
      ref
          .read(preferencesRepositoryProvider)
          .set(prefCreateWizardDraft, _draft.encode())
          .catchError((_) {}),
    );
  }

  /// Debounced persist for the keystroke-driven resource inputs —
  /// one write per editing pause instead of one per character.
  void _persistDraftSoon() {
    _draftDebounce?.cancel();
    _draftDebounce = Timer(const Duration(milliseconds: 400), _persistDraft);
  }

  Future<void> _clearDraft() async {
    _draftDebounce?.cancel();
    try {
      await ref
          .read(preferencesRepositoryProvider)
          .remove(prefCreateWizardDraft);
    } catch (_) {
      /* best-effort — a stuck draft is a nuisance, not a failure */
    }
  }

  /// Discard affordance from the restored-draft banner: wipes the
  /// stored draft AND resets the in-memory state, so "discard" never
  /// means "keep editing the draft I just threw away".
  Future<void> _discardDraft() async {
    await _clearDraft();
    if (!mounted) return;
    setState(() {
      _draftEpoch++;
      _draftRestored = false;
      _draftCatalogMismatch = false;
      _step = 0;
      _import = false;
      _importDone = false;
      _os = null;
      _version = null;
      _option = null;
      _profile = vmProfiles.first;
      _profileAuto = true;
      _applyProfileDefaults(_profile);
      _viewer = '';
      _startAfter = true;
    });
  }

  /// Restores the persisted draft if one exists. Catalogue selections
  /// serialize as codes and must re-resolve against the CURRENT
  /// catalogue — that is how catalogue changes are detected: a code
  /// that no longer resolves drops out of the restored state (with
  /// the mismatch banner) instead of resurrecting a stale download.
  Future<void> _restoreDraft() async {
    final String? raw;
    try {
      raw = await ref
          .read(preferencesRepositoryProvider)
          .getAs<String>(prefCreateWizardDraft);
    } catch (_) {
      return; // prefs unreadable — start blank
    }
    if (raw == null || !mounted) return;
    final draft = WizardDraft.tryDecode(raw);
    if (draft == null) {
      // Corrupt or future-schema draft — drop it so it does not
      // shadow every future session.
      await _clearDraft();
      return;
    }

    var mismatch = false;
    OperatingSystem? os;
    Version? version;
    Option? option;
    if (draft.osCode != null) {
      final catalogueFuture = ref.read(osCatalogueProvider);
      final catalogue = catalogueFuture == null
          ? null
          : await catalogueFuture.catchError((_) => <OperatingSystem>[]);
      if (!mounted) return;
      if (catalogue == null) {
        // No backend/catalogue at all — the selection cannot be
        // re-validated, so it cannot be honestly restored either.
        mismatch = true;
      } else {
        os = catalogue.where((e) => e.code == draft.osCode).firstOrNull;
        if (os == null) {
          mismatch = true;
        } else if (draft.version != null) {
          version = os.versions
              .where((v) => v.version == draft.version)
              .firstOrNull;
          if (version == null) {
            mismatch = true;
          } else if (draft.option != null && draft.option!.isNotEmpty) {
            option = version.options
                .where((o) => o.option == draft.option)
                .firstOrNull;
            if (option == null) mismatch = true;
          }
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _draftEpoch++;
      _draftRestored = true;
      _draftCatalogMismatch = mismatch;
      _step = draft.step;
      _import = draft.importImage;
      _os = os;
      _version = version;
      _option = option;
      _profile =
          vmProfiles.where((p) => p.id == draft.profileId).firstOrNull ??
          vmProfiles.first;
      _profileAuto = draft.profileAuto;
      _ram = SizeInput.pure(draft.ram, true);
      _cores = CpuCoresInput.pure(draft.cores);
      _disk = SizeInput.pure(draft.disk, true);
      _viewer = draft.viewer;
      _startAfter = draft.startAfter;
    });
  }

  Future<void> _pickOs() async {
    final selection = await Navigator.of(context).push<OperatingSystem>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => const OperatingSystemSelection(),
      ),
    );
    if (selection == null) return;
    setState(() {
      _os = selection;
      _profileAuto = true;
      final single =
          selection.versions.length == 1 &&
          selection.versions.firstOrNull?.options.length == 1;
      _profile = recommendedProfileFor(
        selection.code,
        release: single ? selection.versions.first.version : null,
      );
      _applyProfileDefaults(_profile);
      if (single) {
        _version = selection.versions.first;
        _option = selection.versions.first.options.first;
      } else {
        _version = null;
        _option = null;
      }
    });
    _persistDraft();
  }

  Future<void> _pickVersion() async {
    if (_os == null) return;
    final selection = await Navigator.of(context)
        .push<Tuple2<Version, Option?>>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (context) => VersionSelection(operatingSystem: _os!),
          ),
        );
    if (selection == null) return;
    setState(() {
      _version = selection.item1;
      _option = selection.item2;
      _refreshRecommendedProfile();
    });
    _persistDraft();
  }

  /// Guarded entry — the flow below awaits prefs/probes/backend calls
  /// that can throw; fired unawaited from the finish button, a failure
  /// must surface as a dialog, not a zone escape.
  Future<void> _finish() async {
    try {
      await _finishFlow();
    } catch (e) {
      if (mounted) await showPresentedFailureDialog(context, e);
    }
  }

  Future<void> _finishFlow() async {
    if (_import) {
      _importDone = true;
      await importImageWithPicker(context, ref);
      return;
    }
    final prefDir = await ref
        .read(preferencesRepositoryProvider)
        .getAs<String>(prefWorkingDirectory);
    // Every ref.read after an await needs the widget still alive.
    if (!mounted) return;
    final String dir = prefDir ?? ref.read(workingDirectoryProvider);
    final writable = await ref.read(hostProbeProvider).canWriteToDirectory(dir);
    if (!mounted) return;
    if (!writable) {
      await _error('Could not write to the working directory.');
      return;
    }
    final free = await ref.read(hostProbeProvider).freeSpaceBytes(dir);
    if (!mounted) return;
    if (free != null && free < _lowSpaceBytes) {
      final proceed = await showConfirmDialog(
        context,
        title: context.t('Low disk space'),
        message: context.t(
          'Only {0} is free in the working directory.',
          args: [formatBytes(free)],
        ),
        confirmLabel: context.t('Continue anyway'),
      );
      if (!proceed) return;
      if (!mounted) return;
    }
    setState(() => _checking = true);
    final check = await ref.read(backendProvider).runQuickget([
      '--check-json',
      _os!.code,
      _version!.version,
      if (_option != null && _option!.option.isNotEmpty) _option!.option,
    ]);
    if (mounted) setState(() => _checking = false);
    if (!mounted) return;
    if (check.exitCode != 0) {
      final probes = parseCheckJsonResults('${check.stdout}');
      final reason = probes == null
          ? null
          : firstBlockingReason(probes) ??
                (probes.isNotEmpty && probes.first.reason.isNotEmpty
                    ? probes.first.reason
                    : null);
      await _error(
        reason == null || reason.isEmpty
            ? context.t('The selected image is currently unavailable.')
            : context.t(
                'The selected image is currently unavailable: {0}',
                args: [reason],
              ),
      );
      return;
    }
    ref
        .read(downloadTasksProvider)
        .start(
          os: _os!.code,
          release: _version!.version,
          edition: _option?.option ?? '',
          configuration: _confOverrides,
          startAfter: _startAfter,
        );
    // Creation handed off — the draft has served its purpose. The
    // check-json above is also the revalidation the persistence
    // contract demands before start: a draft restored against a
    // changed catalogue can never launch a stale download unchecked.
    unawaited(_clearDraft());
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(context.t('Download started — track it in Activity')),
      ),
    );
    final router = GoRouter.maybeOf(context);
    if (router != null) {
      router.go('/activity');
    } else {
      Navigator.of(
        context,
        rootNavigator: true,
      ).push(appRoute<void>(const ActivityPage()));
    }
  }

  Future<void> _error(String message) =>
      showMessageDialog(context, title: context.t('Error'), message: message);

  @override
  Widget build(BuildContext context) {
    final steps = [
      _originStep(),
      _systemStep(),
      _resourcesStep(),
      _integrationStep(),
      _reviewStep(),
    ];
    return Scaffold(
      appBar: AppBar(title: Text(context.t('Create a virtual machine'))),
      body: Column(
        children: [
          if (_draftRestored)
            MaterialBanner(
              content: Text(
                _draftCatalogMismatch
                    ? context.t(
                        'Draft restored — the catalogue changed, review the system selection',
                      )
                    : context.t('Draft restored from your previous session'),
              ),
              leading: const Icon(Icons.restore),
              actions: [
                TextButton(
                  onPressed: () {
                    setState(() => _draftRestored = false);
                  },
                  child: Text(context.t('Keep editing')),
                ),
                TextButton(
                  onPressed: _discardDraft,
                  child: Text(context.t('Discard draft')),
                ),
              ],
            ),
          Expanded(
            child: Focus(
              focusNode: _stepFocus,
              child: Stepper(
                currentStep: _step,
                onStepContinue: () {
                  if (_step == steps.length - 1) {
                    _finish();
                  } else if (_stepValid(_step)) {
                    _goToStep(_step + 1);
                  }
                },
                onStepCancel: _step == 0 ? null : () => _goToStep(_step - 1),
                controlsBuilder: (context, details) => Padding(
                  padding: const EdgeInsets.only(top: 16),
                  child: Row(
                    children: [
                      FilledButton(
                        onPressed: _checking || !_stepValid(_step)
                            ? null
                            : details.onStepContinue,
                        child: Text(
                          _step == steps.length - 1
                              ? context.t('Create')
                              : context.t('Continue'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (details.onStepCancel != null)
                        TextButton(
                          onPressed: details.onStepCancel,
                          child: Text(context.t('Back')),
                        ),
                    ],
                  ),
                ),
                steps: steps,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
