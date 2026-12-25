import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:flutter/services.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:go_router/go_router.dart';
import 'package:tuple/tuple.dart';

import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/automation/application/ports/automation_backend.dart';
import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/domain/dev_purposes.dart';
import 'package:quickgui/features/automation/domain/guest_platforms.dart';
import 'package:quickgui/features/automation/domain/profile_validation.dart';
import 'package:quickgui/features/catalog/presentation/catalog_labels.dart';
import 'package:quickgui/features/automation/domain/automation_run.dart';
import 'package:quickgui/features/automation/domain/ppm_image.dart';
import 'package:quickgui/features/automation/providers/automation_providers.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/presentation/operating_system_selection.dart';
import 'package:quickgui/features/catalog/presentation/version_selection.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/shared/components/molecules/empty_state.dart';
import 'package:quickgui/shared/forms/path_picker_field.dart';
import 'package:quickgui/shared/widgets/app_failure_snackbar.dart';
import 'package:quickgui/shared/widgets/disabled_reason.dart';
import 'package:quickgui/shared/components/molecules/filter_search_field.dart';
import 'package:quickgui/shared/components/molecules/dense_checkbox_tile.dart';
import 'package:quickgui/shared/components/molecules/inline_note.dart';
import 'package:quickgui/shared/components/atoms/labeled_icon_button.dart';
import 'package:quickgui/shared/components/atoms/dialog_cancel_button.dart';
import 'package:quickgui/shared/dialogs/confirm_dialog.dart';
import 'package:quickgui/core/io/atomic_file_io.dart';
part 'automation_cards.dart';
part 'automation_cards_run.dart';
part 'automation_cards_run_sections.dart';
part 'automation_cards_external.dart';
part 'automation_cards_evidence.dart';
part 'automation_form.dart';
part 'automation_form_advanced.dart';
part 'automation_form_toml.dart';
part 'automation_form_checks.dart';
part 'automation_form_checks_fields.dart';
part 'automation_form_checks_dialog.dart';
part 'automation_form_checks_dialog_fields.dart';
part 'automation_form_provision.dart';
part 'automation_form_provision_files.dart';
part 'automation_form_provision_commands.dart';
part 'automation_form_provision_users.dart';
part 'automation_form_provision_sysctl.dart';
part 'automation_ppm_preview.dart';

/// Automation section: describe a machine, let `quickprovision` obtain,
/// install, provision, verify and seal it — the pipeline that turns a
/// cloud/ISO image into a ready-to-use VM in the working directory.
class AutomationPage extends ConsumerStatefulWidget {
  const AutomationPage({super.key});

  @override
  ConsumerState<AutomationPage> createState() => _AutomationPageState();
}

class _AutomationPageState extends ConsumerState<AutomationPage>
    with WidgetsBindingObserver {
  OperatingSystem? _os;
  Version? _version;
  Option? _option;

  final _name = TextEditingController();
  final _hostname = TextEditingController();
  final _username = TextEditingController(text: 'dev');
  final _password = TextEditingController();
  final _passwordEnvVar = TextEditingController(
    text: AutomationProfile.defaultPasswordEnvVar,
  );
  final _sshKeys = TextEditingController();
  final _sshKeyFile = TextEditingController();
  final _cpus = TextEditingController(text: '2');
  final _ram = TextEditingController(text: '4G');
  final _disk = TextEditingController(text: '32G');
  final _packages = TextEditingController(text: 'git, curl, qemu-guest-agent');
  final _services = TextEditingController(text: 'qemu-guest-agent');
  final _snapshot = TextEditingController(text: 'prepared');
  final _sshTimeout = TextEditingController(text: '30');
  // Install phase deadline — the engine default (45) fits most Linux
  // answerfiles but macOS recovery/full installs run far longer.
  final _installTimeout = TextEditingController(text: '45');
  // Periodic re-verification (degradation watch): 0 keeps the
  // verify-once-at-completion behavior; >0 re-runs reconfigure on
  // the live VM at that cadence.
  final _recheckInterval = TextEditingController(text: '0');
  final _keyboard = TextEditingController();
  final _sshPort = TextEditingController();
  String _boot = '';
  bool _shutdown = true;
  bool _visualInstall = false;
  bool _allowPwAuth = true;
  // identity.autologin — the detected display manager signs the
  // identity user straight into a session at boot ("desktop" purpose
  // covers the session-files/DM presence checks).
  bool _autologin = false;
  // Repair policy: true pre-approves the confirm-gated repair
  // levels (safe-confirm/privileged-confirm) so they run without a
  // confirmation step; manual-only repairs never auto-run.
  bool _repairApprove = false;
  // Debounced plan preview: once OS+version resolve the plan runs on
  // its own so "interactive" outcomes (visual installs that end at
  // launch) are known before Start, not mid-run.
  Timer? _autoPreview;
  final _checks = <String>{
    'vm-running',
    'ssh-port-open',
    'ssh-alive',
    'hostname',
    'network-dns',
    'root-filesystem-writable',
    'disk-space',
    'machine-id',
    'tools-present',
  };
  // AUT-VER-002: user-defined [[verify]] entries — preset chips cover
  // the common cases; custom checks carry their own run+expect.
  final _customChecks = <AutomationCheck>[];
  final _files = <ProvisionFile>[];
  final _commands = <ProvisionCommand>[];
  final _users = <ProvisionUser>[];
  // Ordered so the emitted [provision.sysctl] table is stable —
  // insertion order matters for readable diffs.
  final _sysctl = <String, String>{};
  // provision.purposes — dev-environment roles the engine expands
  // into packages/install-commands/checks at load (purposes.go).
  final _purposes = <String>{};
  final _env = TextEditingController();
  bool _scrub = false;

  @override
  void initState() {
    super.initState();
    // AUT-STA-004: suspend the journal status poll while the window
    // is hidden/minimized — the 3 s timer keeps ticking but skips the
    // status() call until the app is visible again.
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _autoPreview?.cancel();
    for (final c in [
      _name,
      _hostname,
      _username,
      _password,
      _passwordEnvVar,
      _sshKeys,
      _sshKeyFile,
      _cpus,
      _ram,
      _disk,
      _packages,
      _services,
      _snapshot,
      _sshTimeout,
      _installTimeout,
      _recheckInterval,
      _keyboard,
      _sshPort,
      _env,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    ref.read(automationControllerProvider.notifier).pollingPaused =
        state != AppLifecycleState.resumed;
  }

  List<String> _csv(TextEditingController c) => [
    for (final s in c.text.split(','))
      if (s.trim().isNotEmpty) s.trim(),
  ];

  /// Splice a purpose's secret var names into the provision.env
  /// field — deduped — so the keyring injection picks them up at
  /// run time (Settings → API keys stores the values).
  void _declareEnvVars(List<String> vars) {
    final have = _csv(_env).toSet();
    final add = vars.where((v) => !have.contains(v));
    if (add.isEmpty) return;
    final base = _env.text.trim();
    _env.text = base.isEmpty ? add.join(', ') : '$base, ${add.join(', ')}';
  }

  /// "8G"/"8192M" → GiB for the purpose-floor comparison; 0 on miss.
  int _ramGiB(String s) {
    final t = s.trim().toUpperCase();
    if (t.endsWith('G')) return int.tryParse(t.substring(0, t.length - 1)) ?? 0;
    if (t.endsWith('M')) {
      return (int.tryParse(t.substring(0, t.length - 1)) ?? 0) ~/ 1024;
    }
    return 0;
  }

  List<AutomationCheck> _selectedChecks(String hostname, String osCode) {
    final all = defaultChecks(
      hostname: hostname,
      os: osCode,
      packages: _csv(_packages),
    );
    return [
      for (final c in all)
        if (_checks.contains(c.name)) c,
      ..._customChecks,
    ];
  }

  AutomationProfile _buildProfile({bool forAttach = false}) {
    // AUT-PERF-003: single centralized precondition — every non-attach
    // caller needs a resolved OS+version. A descriptive StateError
    // beats scattered `!` assertions: UI gates (_formValid) make this
    // unreachable in practice, but a future ungated caller fails
    // loudly and clearly instead of on a bare null check.
    if (!forAttach && (_os == null || _version == null)) {
      throw StateError(
        'automation profile requires an OS and version selection',
      );
    }
    final osCode = _os?.code ?? '';
    final release = _version?.version ?? '';
    final slug = _name.text.trim().isNotEmpty
        ? _name.text.trim()
        : _os != null && _version != null
        ? '$osCode-$release'
        : 'attach-run';
    // Attach never synthesizes a hostname: writing one would rename
    // a VM the profile didn't install — only an explicit field value
    // may do that.
    final hostname = _hostname.text.trim().isNotEmpty
        ? _hostname.text.trim()
        : forAttach
        ? ''
        : slug;
    return AutomationProfile(
      // Attach tolerates empty os/release (the engine derives them
      // from the VM's conf); a declared pair stays as the expectation
      // that triggers the OS_MISMATCH warning on a family mismatch.
      // Non-attach never reaches here without the guard above.
      os: osCode,
      release: release,
      edition: _option?.option ?? '',
      name: slug,
      cpus: int.tryParse(_cpus.text.trim()) ?? 2,
      ram: _ram.text.trim().isEmpty ? '4G' : _ram.text.trim().toUpperCase(),
      diskSize: _disk.text.trim().isEmpty
          ? '32G'
          : _disk.text.trim().toUpperCase(),
      hostname: hostname,
      username: _username.text.trim().isEmpty ? 'dev' : _username.text.trim(),
      password: _password.text,
      passwordEnvVar: _passwordEnvVar.text.trim().isEmpty
          ? AutomationProfile.defaultPasswordEnvVar
          : _passwordEnvVar.text.trim(),
      allowPwAuth: _allowPwAuth,
      autologin: _autologin,
      sshAuthorizedKeys: [
        for (final l in _sshKeys.text.split('\n'))
          if (l.trim().isNotEmpty) l.trim(),
      ],
      sshKeyFile: _sshKeyFile.text.trim(),
      keyboard: _keyboard.text.trim(),
      boot: _boot,
      sshPort: int.tryParse(_sshPort.text.trim()) ?? 0,
      allowVisualInstall: _visualInstall,
      sshTimeoutMin: int.tryParse(_sshTimeout.text.trim()) ?? 30,
      installTimeoutMin: int.tryParse(_installTimeout.text.trim()) ?? 45,
      recheckIntervalMin: int.tryParse(_recheckInterval.text.trim()) ?? 0,
      repairApprove: _repairApprove,
      packages: _csv(_packages),
      services: _csv(_services),
      purposes: List.unmodifiable(_purposes.toList()..sort()),
      env: _csv(_env),
      users: List.unmodifiable(_users),
      sysctl: Map.unmodifiable(_sysctl),
      files: List.unmodifiable(_files),
      commands: List.unmodifiable(_commands),
      checks: _selectedChecks(hostname, osCode),
      shutdown: _shutdown,
      snapshot: _snapshot.text.trim(),
      scrub: _scrub,
    );
  }

  bool get _formValid =>
      _os != null && _version != null && _username.text.trim().isNotEmpty;

  @override
  Widget build(BuildContext context) {
    final ui = ref.watch(automationControllerProvider);
    final available = ref.watch(automationAvailableProvider);
    return Scaffold(
      appBar: AppBar(title: Text(context.t('Automation'))),
      body: switch (available) {
        AsyncData(:final value) when !value => _UnavailableNotice(),
        AsyncError() || AsyncData() => _buildBody(context, ui),
        _ => const Center(child: CircularProgressIndicator()),
      },
    );
  }

  Widget _buildBody(BuildContext context, AutomationUiState ui) {
    final run = ui.run;
    // AUT-RUN-004: when the work dir resolves, scan once for runs
    // created outside this session (CLI/batch/prov-e2e).
    ref.listen(automationWorkDirProvider, (_, next) {
      next.whenData((dir) {
        if (ui.externalRuns.isEmpty) {
          ref.read(automationControllerProvider.notifier).discoverRuns(dir);
        }
      });
    });
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Text(
          context.t(
            'Describe the machine you want; quickprovision obtains the image, '
            'installs it, provisions it, verifies the result and seals a '
            'snapshot — a ready-to-use VM appears in Machines.',
          ),
          style: Theme.of(context).textTheme.bodyMedium,
        ),
        const SizedBox(height: 16),
        if (run == null) ...[
          _buildForm(context, ui),
          // _formValid gates the card too: a stale plan must not
          // render against a target the user has since changed
          // (re-picking an OS nulls _version until reselected).
          if (ui.plan != null && _formValid)
            PlanCard(plan: ui.plan!, profile: _buildProfile()),
          if (ui.externalRuns.isNotEmpty)
            _ExternalRunsCard(runs: ui.externalRuns),
        ] else
          _RunCard(
            run: run,
            log: ui.log,
            logDropped: ui.logDropped,
            profilePath: ui.profilePath,
          ),
      ],
    );
  }

  Widget _buildForm(BuildContext context, AutomationUiState ui) {
    final disk = _disk.text.trim().isEmpty
        ? '32G'
        : _disk.text.trim().toUpperCase();
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              context.t('Machine'),
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            _osPickers(),
            const SizedBox(height: 12),
            _basicFields(),
            const SizedBox(height: 12),
            // Storage/time impact before committing — the run downloads
            // an OS image on top of the allocated disk, and an
            // unattended install takes a while even on fast hardware.
            _impactNote(disk),
            const SizedBox(height: 12),
            _checkChips(),
            // Advanced block (QGUI-AUTO-001): specialised fields hide
            // behind disclosure so the default flow stays short.
            _advancedTile(ui),
            const SizedBox(height: 12),
            _actionRow(ui),
            // Fill the dead space under the actions with the last
            // recorded run — the Activity history already persists it.
            _lastRunCard(context),
          ],
        ),
      ),
    );
  }

  Future<void> _pickOs(BuildContext context) async {
    final selection = await Navigator.of(context).push<OperatingSystem>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (context) => const OperatingSystemSelection(),
      ),
    );
    if (selection == null) return;
    setState(() {
      _os = selection;
      _version = null;
      _option = null;
      if (selection.versions.length == 1 &&
          selection.versions.first.options.length == 1) {
        _version = selection.versions.first;
        _option = selection.versions.first.options.first;
      }
      if (_name.text.trim().isEmpty) {
        _name.text = '${selection.code}-dev';
      }
    });
    _scheduleAutoPreview();
  }

  /// Re-runs `quickprovision plan` shortly after the target changes —
  /// the interactive/unattended verdict must be visible before the
  /// user commits to a run, not discovered when the installer opens.
  void _scheduleAutoPreview() {
    _autoPreview?.cancel();
    if (!_formValid) return;
    _autoPreview = Timer(const Duration(milliseconds: 400), () {
      if (mounted && _formValid) _previewPlan();
    });
  }

  Future<void> _pickVersion(BuildContext context) async {
    final os = _os;
    if (os == null) return;
    final selection = await Navigator.of(context)
        .push<Tuple2<Version, Option?>>(
          MaterialPageRoute(
            fullscreenDialog: true,
            builder: (context) => VersionSelection(operatingSystem: os),
          ),
        );
    if (selection == null) return;
    setState(() {
      _version = selection.item1;
      _option = selection.item2;
    });
    _scheduleAutoPreview();
  }

  /// Resolves the automation work dir, surfacing provider failures as
  /// a snackbar instead of an unhandled async error.
  Future<String?> _workDir() async {
    try {
      return await ref.read(automationWorkDirProvider.future);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              context.t('Could not resolve the working directory.'),
            ),
          ),
        );
      }
      return null;
    }
  }

  Future<void> _previewPlan() async {
    final dir = await _workDir();
    if (dir == null || !mounted) return;
    final ProvisionPlan? plan;
    try {
      plan = await ref
          .read(automationControllerProvider.notifier)
          .previewPlan(_buildProfile(), dir);
    } catch (e) {
      if (mounted) {
        showAppFailureSnackBar(context, e);
      }
      return;
    }
    if (!mounted) return;
    if (plan == null) {
      // AUT-TOML-003: prefer the engine's structured error (BAD_PROFILE
      // carries the parser's line/column) over a generic message.
      final err = ref.read(automationControllerProvider).planError;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            err != null && err.isNotEmpty
                ? err
                : context.t('quickprovision could not resolve this profile.'),
          ),
        ),
      );
    }
  }

  Future<void> _startRun() async {
    final dir = await _workDir();
    if (dir == null || !mounted) return;
    try {
      await ref
          .read(automationControllerProvider.notifier)
          .start(_buildProfile(), dir);
    } catch (e) {
      if (mounted) {
        showAppFailureSnackBar(context, e);
      }
    }
  }

  /// Every .conf the engine could resolve as an --attach target under
  /// [dir] — the flat `name.conf` layout plus the nested
  /// `name/name.conf` one, same resolution order as
  /// resolveAttachTarget. Async I/O only (AUT-PERF-001): a slow or
  /// huge workdir must never stall the UI isolate, and symlinked
  /// entries are not followed.
  Future<List<String>> _attachTargets(String dir) async {
    final seen = <String>{};
    final out = <String>[];
    final root = Directory(dir);
    // Async on purpose (AUT-PERF-001): a huge workdir must never
    // stall the UI isolate.
    // ignore: avoid_slow_async_io
    if (!await root.exists()) return out;
    // The dir can be deleted between exists() and list() — a missing
    // pool must not abort the scan (same contract as vm_library).
    try {
      // asyncscan:deliberate — user-triggered flow, no widget test
      // pumps it; see test/architecture/no_async_scan_io_test.dart.
      await for (final e in root.list(followLinks: false)) {
        if (e is File && e.path.endsWith('.conf')) {
          // Strip only the trailing suffix — replaceAll would also eat
          // '.conf' occurrences inside the name ('a.conf.b.conf').
          final file = e.uri.pathSegments.last;
          final name = file.substring(0, file.length - '.conf'.length);
          if (seen.add(name)) out.add(name);
        } else if (e is Directory) {
          final name = e.uri.pathSegments.where((s) => s.isNotEmpty).last;
          final nested = File('${e.path}${Platform.pathSeparator}$name.conf');
          // ignore: avoid_slow_async_io — same reason as above.
          if (await nested.exists() && seen.add(name)) out.add(name);
        }
      }
    } on FileSystemException {
      // Partial scan is fine — whatever was collected still lists.
    }
    out.sort();
    return out;
  }

  /// Attach picker: choose one of the workDir's existing VMs and run
  /// provision+verify against it. Credentials come from the identity
  /// section (ssh_key_file / password) — the dialog warns when neither
  /// is set because the engine would reject the run.
  Future<void> _startAttach() async {
    final dir = await _workDir();
    if (dir == null || !mounted) return;
    final targets = await _attachTargets(dir);
    if (!mounted) return;
    var chosen = targets.isNotEmpty ? targets.first : '';
    final custom = TextEditingController();
    final credsMissing =
        _password.text.isEmpty && _sshKeyFile.text.trim().isEmpty;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) => AlertDialog(
          title: Text(context.t('Attach to an existing VM')),
          content: SizedBox(
            width: 440,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  context.t(
                    'Runs provision + verify on an already-installed VM — '
                    'no install, no seal, the VM keeps running.',
                  ),
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                if (targets.isNotEmpty)
                  DropdownButtonFormField<String>(
                    initialValue: chosen,
                    decoration: InputDecoration(
                      labelText: context.t('VM'),
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (final t in targets)
                        DropdownMenuItem(value: t, child: Text(t)),
                    ],
                    onChanged: (v) => setDlg(() => chosen = v ?? chosen),
                  )
                else
                  Text(
                    context.t(
                      'No VMs found in the working directory — enter a '
                      'name or .conf path below.',
                    ),
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                const SizedBox(height: 8),
                TextField(
                  controller: custom,
                  onChanged: (_) => setDlg(() {}),
                  decoration: InputDecoration(
                    labelText: context.t('VM name, directory or .conf path'),
                    border: const OutlineInputBorder(),
                  ),
                ),
                if (credsMissing) ...[
                  const SizedBox(height: 12),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.warning_amber, size: 16),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          context.t(
                            'No credentials: set an SSH private key file '
                            'or a password in the Identity section — '
                            'attach cannot use the ephemeral run key.',
                          ),
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(context.t('Cancel')),
            ),
            FilledButton(
              onPressed: (custom.text.trim().isNotEmpty || chosen.isNotEmpty)
                  ? () => Navigator.pop(ctx, true)
                  : null,
              child: Text(context.t('Attach')),
            ),
          ],
        ),
      ),
    );
    final typed = custom.text.trim();
    custom.dispose();
    if (ok != true || !mounted) return;
    final target = typed.isNotEmpty ? typed : chosen;
    try {
      await ref
          .read(automationControllerProvider.notifier)
          .attach(_buildProfile(forAttach: true), dir, target);
    } catch (e) {
      if (mounted) {
        showAppFailureSnackBar(context, e);
      }
    }
  }
}
