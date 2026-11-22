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
import 'package:quickgui/features/create/application/import_image.dart';
import 'package:quickgui/features/create/domain/artifact_probe.dart';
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

  @override
  void dispose() {
    _stepFocus.dispose();
    super.dispose();
  }

  void _goToStep(int step) {
    setState(() => _step = step);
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
  }

  Future<void> _finish() async {
    if (_import) {
      _importDone = true;
      await importImageWithPicker(context, ref);
      return;
    }
    final String dir =
        await ref
            .read(preferencesRepositoryProvider)
            .getAs<String>(prefWorkingDirectory) ??
        ref.read(workingDirectoryProvider);
    if (!await ref.read(hostProbeProvider).canWriteToDirectory(dir)) {
      if (!mounted) return;
      await _error('Could not write to the working directory.');
      return;
    }
    final free = await ref.read(hostProbeProvider).freeSpaceBytes(dir);
    if (!mounted) return;
    if (free != null && free < _lowSpaceBytes) {
      final proceed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(context.t('Low disk space')),
          content: Text(
            context.t(
              'Only {0} is free in the working directory.',
              args: [formatBytes(free)],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(context.t('Continue anyway')),
            ),
          ],
        ),
      );
      if (proceed != true) return;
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
        );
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
      body: Focus(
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
    );
  }

  Step _originStep() => Step(
    title: Text(context.t('Origin')),
    content: RadioGroup<bool>(
      groupValue: _import,
      onChanged: (v) => setState(() => _import = v ?? false),
      child: Column(
        children: [
          RadioListTile<bool>(
            title: Text(context.t('Download with quickget')),
            subtitle: Text(context.t('Pick an image from the catalogue')),
            value: false,
          ),
          RadioListTile<bool>(
            title: Text(context.t('Import a disk image')),
            subtitle: Text(context.t('ISO, qcow2, vdi, vmdk, vhdx or raw')),
            value: true,
          ),
        ],
      ),
    ),
  );

  Step _systemStep() => Step(
    title: Text(context.t('System')),
    content: _import
        ? Text(
            _importDone
                ? context.t('Image imported — continue to review.')
                : context.t('You will pick the disk image at the end.'),
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ListTile(
                leading: _os == null
                    ? const Icon(Icons.computer)
                    : OsIcon(
                        code: _os!.code,
                        icons: ref.watch(osIconsProvider),
                        size: 24,
                      ),
                title: Text(context.t('Operating system')),
                subtitle: Text(_os?.name ?? context.t('Select...')),
                onTap: _pickOs,
              ),
              ListTile(
                leading: const Icon(Icons.tag),
                title: Text(context.t('Version')),
                subtitle: Text(
                  _version == null
                      ? context.t('Select...')
                      : '${_version!.version}'
                            '${(_option?.option ?? '').isNotEmpty ? ' (${_option!.option})' : ''}',
                ),
                onTap: _pickVersion,
              ),
            ],
          ),
  );

  Step _resourcesStep() => Step(
    title: Text(context.t('Resources')),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _profile.id,
          decoration: InputDecoration(labelText: context.t('Profile')),
          items: [
            for (final p in vmProfiles)
              DropdownMenuItem(value: p.id, child: Text(p.name)),
          ],
          onChanged: (id) {
            if (id == null) return;
            final p = vmProfiles.firstWhere(
              (e) => e.id == id,
              orElse: () => _profile,
            );
            setState(() {
              _profile = p;
              _profileAuto = false;
              if (p.id != 'custom') {
                _ram = SizeInput.pure(p.ram.isEmpty ? '4G' : p.ram, true);
                _cores = CpuCoresInput.pure(p.cpuCores);
                _disk = SizeInput.pure(
                  p.diskSize.isEmpty ? '64G' : p.diskSize,
                  true,
                );
              }
            });
          },
        ),
        const SizedBox(height: 8),
        TextFormField(
          key: ValueKey('w-ram-${_profile.id}'),
          initialValue: _ram.value,
          onChanged: (v) => setState(() => _ram = SizeInput.dirty(v, true)),
          decoration: InputDecoration(
            labelText: context.t('RAM'),
            errorText: context.sizeError(_ram.displayError),
          ),
        ),
        TextFormField(
          key: ValueKey('w-cores-${_profile.id}'),
          initialValue: _cores.value,
          onChanged: (v) => setState(() => _cores = CpuCoresInput.dirty(v)),
          decoration: InputDecoration(
            labelText: context.t('CPU cores'),
            errorText: context.cpuCoresError(_cores.displayError),
          ),
        ),
        TextFormField(
          key: ValueKey('w-disk-${_profile.id}'),
          initialValue: _disk.value,
          onChanged: (v) => setState(() => _disk = SizeInput.dirty(v, true)),
          decoration: InputDecoration(
            labelText: context.t('Disk size'),
            errorText: context.sizeError(_disk.displayError),
          ),
        ),
      ],
    ),
  );

  Step _integrationStep() => Step(
    title: Text(context.t('Integration')),
    content: Column(
      children: [
        SwitchListTile(
          title: Text(context.t('Start the machine after creation')),
          value: _startAfter,
          onChanged: (v) => setState(() => _startAfter = v),
        ),
        ListTile(
          title: Text(context.t('Display viewer')),
          trailing: DropdownButton<String>(
            value: _viewer,
            items: [
              DropdownMenuItem(value: '', child: Text(context.t('Automatic'))),
              const DropdownMenuItem(
                value: 'spicy',
                child: Text('SPICE (spicy)'),
              ),
              const DropdownMenuItem(
                value: 'remote-viewer',
                child: Text('Remote Viewer (remote-viewer)'),
              ),
              DropdownMenuItem(
                value: 'none',
                child: Text(context.t('No viewer')),
              ),
            ],
            onChanged: (v) => setState(() => _viewer = v ?? ''),
          ),
        ),
      ],
    ),
  );

  Step _reviewStep() => Step(
    title: Text(context.t('Review')),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_import)
          ListTile(
            leading: const Icon(Icons.upload_file),
            title: Text(context.t('Import a disk image')),
          )
        else ...[
          ListTile(
            leading: const Icon(Icons.download),
            title: Text(
              '${_os?.name ?? ''} ${_version?.version ?? ''}'
              '${(_option?.option ?? '').isNotEmpty ? ' (${_option!.option})' : ''}',
            ),
            subtitle: Text(_profile.name),
          ),
          // Typed recap rows for the known overrides; anything else the
          // profile injects (tpm, secureboot…) is listed verbatim so raw
          // keys stay honest instead of pretending to be labels.
          for (final (label, key) in [
            (context.t('Memory'), 'ram'),
            (context.t('CPU cores'), 'cpu_cores'),
            (context.t('Disk size'), 'disk_size'),
            (context.t('Display viewer'), 'viewer'),
          ])
            if (_confOverrides[key] case final v?)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(label),
                trailing: Text(v),
              ),
          for (final e in _confOverrides.entries)
            if (!const {
              'ram',
              'cpu_cores',
              'disk_size',
              'viewer',
            }.contains(e.key))
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(e.key),
                trailing: Text(e.value),
              ),
        ],
      ],
    ),
  );
}
