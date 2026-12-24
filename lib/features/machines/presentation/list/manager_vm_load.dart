// VM inventory loading: conf parse, detect, refresh body.
// Extension members on _ManagerState share the library;
// `setState` is @protected on State, hence the same
// ignore_for_file the sibling parts carry.
// ignore_for_file: invalid_use_of_protected_member
part of 'manager.dart';

/// Decodes a JSON object of name → ISO-8601 timestamp. Corrupt or
/// partially corrupt data keeps the valid entries — timestamps are
/// hints for ordering, never worth losing the whole map over.
Map<String, DateTime> decodeTsMap(String? raw) {
  final out = <String, DateTime>{};
  if (raw == null || raw.isEmpty) return out;
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! Map) return out;
    for (final entry in decoded.entries) {
      final ts = DateTime.tryParse('${entry.value}');
      if (ts != null) out['${entry.key}'] = ts;
    }
  } catch (_) {
    /* corrupt pref → empty map, backfill logic takes over */
  }
  return out;
}

/// Inverse of [decodeTsMap] — keys are vm names, values ISO-8601 UTC.
String encodeTsMap(Map<String, DateTime> map) => jsonEncode({
  for (final entry in map.entries) entry.key: entry.value.toIso8601String(),
});

extension on _ManagerState {
  /// ONB-01: show the guided checklist once — only when the library
  /// is actually empty, so real installs and tests with VMs skip it.
  Future<void> _maybeOnboard() async {
    try {
      await _maybeOnboardUnsafe();
    } catch (_) {
      // First-run onboarding is best-effort — prefs/backend/dialog
      // failures must not escape the zone via the unawaited call.
    }
  }

  Future<void> _maybeOnboardUnsafe() async {
    final seen = await _prefs.getAs<bool>(prefOnboardingDone);
    if (seen == true || !mounted || _currentVms.isNotEmpty) return;
    // The conf scan can miss VMs the backend still knows about (conf
    // outside the working dir) — don't onboard over a real library.
    final known = await ListVms(_backend)();
    if (!mounted) return;
    if (known case Ok(:final value) when value.isNotEmpty) return;
    _prefs.set(prefOnboardingDone, true);
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.t('Welcome to Quickgui')),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _onboardStep(
                context,
                '1',
                context.t('Pick where machines live'),
                context.t(
                  'Set the working directory — VMs, disks and ISOs all go there.',
                ),
              ),
              _onboardStep(
                context,
                '2',
                context.t('Create or download a machine'),
                context.t(
                  'Use Create to fetch any of ~950 OS images with sensible defaults.',
                ),
              ),
              _onboardStep(
                context,
                '3',
                context.t('Open its console'),
                context.t(
                  'VNC is built in; SPICE viewers are detected automatically.',
                ),
              ),
              _onboardStep(
                context,
                '4',
                context.t('Protect it'),
                context.t(
                  'Snapshots, verified backups and a restorable trash live in the VM menu.',
                ),
              ),
              _onboardStep(
                context,
                '5',
                context.t('Automate installs'),
                context.t(
                  'The Automation page installs, provisions and verifies machines hands-free — credentials stay in your keyring.',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () {
              Navigator.pop(context);
              context.go('/automation');
            },
            child: Text(context.t('Open Automation')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context),
            child: Text(context.t('Get started')),
          ),
        ],
      ),
    );
  }

  Future<void> _setNewVmName() async {
    try {
      _newVmNames =
          await _prefs.getAs<List<String>>(prefNewlyInstalledVms) ?? <String>[];
      // Delete prefNewlyInstalledVms to only display once
      await _prefs.set(prefNewlyInstalledVms, <String>[]);
    } catch (_) {
      // Startup probe — a prefs failure must not escape the zone.
    }
  }

  Future<void> _getTerminalEmulator() async {
    try {
      final terminal = await _probe.terminalEmulator();
      if (terminal != null && mounted) {
        setState(() {
          _terminalEmulator = terminal;
        });
      }
    } catch (_) {
      // Probe failure — the emulator field stays null and SSH connect
      // keeps its disabled state instead of an unhandled async error.
    }
  }

  Future<void> _detectSpice() async {
    try {
      final spicy = await _probe.hasTool('spicy');
      final kvm = await _probe.hasKvm();
      if (!mounted) return;
      setState(() {
        _spicy = spicy;
        _hasKvm = kvm;
      });
    } catch (_) {
      // Probe failure — display defaults stay, no unhandled async error.
    }
  }

  /// Edits one or more `key="value"` entries of a VM .conf file.
  VmInfo _parseVmInfo(String name) {
    final VmInfo info = VmInfo();
    final File portsFile = File(path.join(_vmDir(name), '$name.ports'));
    if (portsFile.existsSync()) {
      final List<String> lines = portsFile.readAsLinesSync();
      for (final line in lines) {
        final List<String> parts = line.split(',');
        // .ports is external content — a comma-less line must not
        // crash on parts[1], a trailing empty field is no value, and
        // fields may carry padding ('spice, 5900').
        if (parts.length < 2 || parts[1].trim().isEmpty) {
          continue;
        }
        switch (parts[0].trim()) {
          case 'ssh':
            info.sshPort = parts[1].trim();
          case 'spice':
            info.spicePort = parts[1].trim();
          default:
            info.other.add(parts.sublist(1).join(','));
        }
      }
    }
    return info;
  }

  void _getVms() async {
    // QG-005: a defunct element must never enter the refresh path —
    // `Future.delayed` bootstrap ticks and lifecycle resumes can still
    // arrive during teardown, and neither `setState` nor a resurrected
    // timer is safe there.
    if (!mounted) return;
    if (_getVmsInFlight) {
      // ACT-002: a latched refresh means the data is going stale — but
      // skipping without a rebuild would keep the banner from ever
      // appearing (build() only re-runs on dirty widgets). Nudge one
      // rebuild per in-flight generation once past the stale threshold;
      // before that, skipping stays free.
      final ref = _refreshedAt;
      if (ref != null &&
          _refreshError == null &&
          _nudgedGeneration != _refreshGeneration &&
          clock.now().difference(ref) > managerStaleThreshold) {
        _nudgedGeneration = _refreshGeneration;
        setState(() {});
      }
      return;
    }
    _getVmsInFlight = true;
    _refreshGeneration++;
    try {
      await _getVmsBody();
    } catch (e) {
      // ACT-002: a throwing refresh must not freeze the list — keep
      // the last good data and surface the failure in the banner.
      if (mounted) {
        setState(() => _refreshError = presentedFailureMessage(context, e));
      }
    } finally {
      _getVmsInFlight = false;
    }
  }

  Future<void> _getVmsBody() async {
    final List<String> currentVms = [];
    final Map<String, String> vmConfFiles = {};
    final Map<String, VmInfo> activeVms = {};
    final Map<String, String> vmStates = {};
    final Map<String, DateTime> vmModified = {};
    final Map<String, BootEvidenceSummary> vmEvidence = {};
    final Map<String, DateTime> vmCreated = {};
    final Map<String, DateTime> vmLastUsed = {};

    // ACT-002: probe once per refresh — the canonical availability
    // check. When the backend is gone we skip every doomed spawn
    // (inventory/inspect/ListVms would each fail anyway) and keep the
    // local conf-scan so the list still reflects files on disk; the
    // banner explains the degraded mode.
    final backendUp = await _backend.checkAvailability();
    if (!mounted) return;
    _backendLink = backendUp
        ? BackendLinkState.connected
        : BackendLinkState.disconnected;
    // One inventory call for the whole registry instead of a per-VM
    // inspect spawn (QG-022). The registry is quickemu's own source of
    // truth; an empty registry (pre-launch or a backend without
    // registry support) degrades
    // to the structured per-VM inspect, then the pid-file scan.
    final Map<String, String> backendStates = {};
    if (backendUp) {
      _backendCaps ??= await _backend.getCapabilities();
      final caps = _backendCaps?.capabilities;
      if (caps?['structuredStatus'] == true) {
        try {
          final inventory = await _backend.listInventory();
          for (final entry in inventory.values) {
            if (entry.vm != null && entry.state != null) {
              backendStates[entry.vm!] = entry.state!;
            }
          }
        } catch (_) {
          // Inventory unsupported/failed: fall through to inspect.
        }
        if (backendStates.isEmpty) {
          for (final name in switch (await ListVms(_backend)()) {
            Ok(:final value) => value,
            Err() => const <String>[],
          }) {
            final inspected = await InspectVm(_backend)(_vmConfStem(name));
            if (inspected case Ok(:final value)) {
              backendStates[name] = '${value.state}';
            }
          }
        }
      }
    }

    // listSync instead of the async stream: the sync call also works inside
    // testWidgets/FakeAsync, where real async IO never gets drained. A
    // deleted working directory degrades to an empty list instead of a
    // PathNotFoundException (QGUI-M-005).
    final store = ref.read(vmConfigStoreProvider);
    // STO-04: every registered pool is a library root — the primary
    // working directory first, extras after, deduplicated.
    final extras = parseLibraryDirPref(
      await ref
          .read(preferencesRepositoryProvider)
          .getAs<String>(prefExtraLibraryDirs),
    );
    final poolRoots = [
      for (final poolPath in libraryPoolPaths(
        ref.read(workingDirectoryProvider),
        extras,
      ))
        if (Directory(poolPath).existsSync()) Directory(poolPath),
    ];
    for (final poolRoot in poolRoots) {
      // existsSync passed above, but the pool can vanish in between —
      // an unreadable/stale mount must skip the pool, not abort the
      // whole refresh before any VM is applied.
      final List<FileSystemEntity> poolEntries;
      try {
        poolEntries = poolRoot.listSync();
      } on FileSystemException {
        continue;
      }
      for (final entity in poolEntries) {
        if (!entity.path.endsWith('.conf')) continue;
        // One file pass for the gate + the detail keys — read() re-reads
        // the conf per key, which cost ~9 file reads per VM per refresh.
        final Map<String, String?> details;
        try {
          details = store.readKeys(entity.path, _ManagerState._detailKeys);
        } catch (_) {
          continue;
        }
        final guestOs = details['guest_os'];
        if (guestOs == null || guestOs.isEmpty) continue;
        {
          final String name = path.basenameWithoutExtension(entity.path);
          // QGUI-P0-062: a name already resolved from an earlier pool
          // keeps it — first pool wins everywhere in the app
          // (vmConfPathForProvider, the library scan), so the manager
          // never operates on a different conf than the details page
          // for the same machine name. Shadowed duplicates surface
          // through shadowedLibraryVmsProvider instead.
          if (currentVms.contains(name)) continue;
          currentVms.add(name);
          vmConfFiles[name] = entity.path;
          // QGUI-P0-012: capture the conf mtime in the same pass so
          // the `modified` sort never stats inside the comparator.
          // A broken symlink / vanished file just means "no mtime".
          try {
            vmModified[name] = entity.statSync().modified;
          } on FileSystemException {
            vmModified.remove(name);
          }
          var running = backendStates[name] == 'running';
          var state = backendStates[name] ?? 'stopped';
          // Per-VM fallback: absent from the registry (or no registry at
          // all) → verify the pid file locally, zero process spawns.
          if (!backendStates.containsKey(name)) {
            final File pidFile = File(
              path.join(poolRoot.path, name, '$name.pid'),
            );
            if (pidFile.existsSync()) {
              // Same TOCTOU as the pool listing: the pid file can be
              // removed between existsSync and the read.
              int? pid;
              try {
                pid = int.tryParse(pidFile.readAsStringSync().trim());
              } on FileSystemException {
                pid = null;
              }
              // Ask the host probe whether the recorded process is still
              // alive (kill -0 on the host — works inside Flatpak too).
              running = pid != null && await _probe.isPidAlive(pid);
              // A pid file with a dead process means the VM crashed or was
              // killed outside the app — surface it instead of "stopped".
              state = running ? 'running' : 'stale';
            } else {
              state = 'stopped';
            }
          }
          if (running) {
            if (_activeVms.containsKey(name)) {
              activeVms[name] = _activeVms[name]!;
            } else {
              activeVms[name] = _parseVmInfo(name);
            }
          }
          vmStates[name] = state;
          _vmDetails[name] = details;
        }
      }
    }
    // Surface VMs the backend knows about that our scan missed
    // (e.g. conf outside CWD or naming edge cases) — check every pool.
    for (final name in backendStates.keys) {
      if (currentVms.contains(name) || backendStates[name] != 'running') {
        continue;
      }
      for (final poolRoot in poolRoots) {
        final conf = path.join(poolRoot.path, '$name.conf');
        if (File(conf).existsSync()) {
          currentVms.add(name);
          vmConfFiles[name] = conf;
          activeVms[name] = _parseVmInfo(name);
          break;
        }
      }
    }
    // A migrated VM prefers its .toml - the backend consumes it when
    // both files exist, so every call must point at the newer format.
    for (final name in vmConfFiles.keys.toList()) {
      final toml = '$name.toml';
      // Check next to the resolved conf — with pools the sibling may
      // live outside the primary working directory.
      final confDir = path.dirname(vmConfFiles[name]!);
      final tomlPath = path.join(confDir, toml);
      if (File(tomlPath).existsSync()) {
        vmConfFiles[name] = tomlPath;
        // The effective document is the .toml now — its mtime is the
        // meaningful one for the modified sort.
        try {
          vmModified[name] = File(tomlPath).statSync().modified;
        } on FileSystemException {
          vmModified.remove(name);
        }
      }
    }
    currentVms.sort();
    // QGUI-P0-011/012: one evidence pass over the full inventory —
    // covers the conf-scan machines and the backend-registry fallback
    // alike. Everything here is evidence, not configuration: corrupt
    // or unreadable files degrade to "no data" rather than breaking
    // the refresh.
    final prefs0 = ref.read(preferencesRepositoryProvider);
    Map<String, DateTime> firstSeen = {};
    Map<String, DateTime> lastBoot = {};
    try {
      final fsRaw = await prefs0.getAs<String>(prefVmFirstSeen);
      final lbRaw = await prefs0.getAs<String>(prefVmLastBoot);
      firstSeen = decodeTsMap(fsRaw);
      lastBoot = decodeTsMap(lbRaw);
    } catch (_) {
      /* prefs unreadable — treat every timestamp as unknown */
    }
    var firstSeenDirty = false;
    for (final name in currentVms) {
      final confDir = path.dirname(vmConfFiles[name] ?? '');
      final vmDir = path.join(confDir, name);
      // Boot evidence: newest of the catalog probe and the user-run
      // verification boot.
      VomProbeReport? probeReport;
      DateTime? probeAt;
      try {
        final probeFile = File(path.join(vmDir, '.vom-probe.json'));
        if (probeFile.existsSync()) {
          final decoded = jsonDecode(probeFile.readAsStringSync());
          if (decoded is Map<String, dynamic>) {
            probeReport = vomProbeReportFromMap(decoded);
          }
          probeAt = probeFile.statSync().modified;
        }
      } catch (_) {
        probeReport = null;
      }
      final verdict = BootVerificationRunner.readStableVerdict(vmDir);
      DateTime? verdictAt;
      if (verdict != null) {
        try {
          verdictAt = File(BootVerificationRunner.stableVerdictPath(vmDir))
              .statSync()
              .modified;
        } on FileSystemException {
          verdictAt = null;
        }
      }
      final evidence = mergeBootEvidence(
        probe: probeReport,
        probeTestedAt: probeAt,
        verification: verdict,
        verificationTestedAt: verdictAt,
      );
      if (evidence != null) vmEvidence[name] = evidence;
      // created: first-seen pref, backfilled with the conf mtime the
      // scan already captured so pre-existing machines order sensibly
      // instead of sharing the instant of this upgrade.
      if (!firstSeen.containsKey(name)) {
        firstSeen[name] = vmModified[name] ?? clock.now();
        firstSeenDirty = true;
      }
      final seen = firstSeen[name];
      if (seen != null) vmCreated[name] = seen;
      // lastused: quickgui-recorded boots win; the serial log mtime
      // covers machines booted outside the app (absent for never-
      // booted machines, which then sort last — honest).
      DateTime? used = lastBoot[name];
      try {
        final logFile = File(path.join(vmDir, 'serial.log'));
        if (logFile.existsSync()) {
          final logAt = logFile.statSync().modified;
          if (used == null || logAt.isAfter(used)) used = logAt;
        }
      } on FileSystemException {
        /* no serial log — keep the pref-only answer */
      }
      if (used != null) vmLastUsed[name] = used;
    }
    if (firstSeenDirty) {
      unawaited(prefs0.set(prefVmFirstSeen, encodeTsMap(firstSeen)));
    }

    // SEC-04: refresh the app-level lock set alongside the inventory so
    // the menu shows lock/unlock correctly.
    final prefs = ref.read(preferencesRepositoryProvider);
    _lockedVms.removeWhere((n) => !currentVms.contains(n));
    for (final name in currentVms) {
      if (VmLock.isLocked(await prefs.get(VmLock.keyFor(name)))) {
        _lockedVms.add(name);
      }
    }
    // QGUI-P0-022: the scan's pid-file truth shortcuts the shutdown
    // orchestrator's own inventory poll — a pending shutdown whose VM
    // left the running state for ANY reason (guest finished, qemu
    // crashed, external kill in a terminal) completes immediately.
    // 'paused' still counts as alive: the process exists. VMs missing
    // from the scan keep the orchestrator's own poll as backstop —
    // a scan miss is not proof of exit.
    final shutdowns = ref.read(shutdownOrchestratorProvider);
    if (shutdowns.isNotEmpty) {
      final orchestrator = ref.read(shutdownOrchestratorProvider.notifier);
      for (final name in shutdowns.keys) {
        final s = vmStates[name];
        if (s != null && s != 'running' && s != 'paused') {
          orchestrator.notifyVmExited(name);
        }
      }
    }
    if (!mounted) return;
    setState(() {
      _refreshedAt = clock.now();
      _refreshError = null;
      _selection.removeWhere((name) => !currentVms.contains(name));
      _currentVms = currentVms;
      _vmConfFiles = vmConfFiles;
      _activeVms = activeVms;
      _vmModified
        ..clear()
        ..addAll(vmModified);
      _vmBootEvidence
        ..clear()
        ..addAll(vmEvidence);
      _vmCreated
        ..clear()
        ..addAll(vmCreated);
      _vmLastUsed
        ..clear()
        ..addAll(vmLastUsed);
      // GUEST-04: scheduled guest commands — one tick per minute with
      // the freshly probed running set.
      final now = DateTime.now();
      if (_lastScheduleTick == null ||
          now.difference(_lastScheduleTick!).inSeconds >= 60) {
        _lastScheduleTick = now;
        unawaited(
          ref.read(guestSchedulerProvider.notifier).tick({
            for (final vm in _activeVms.keys) vm: _confOf(vm),
          }),
        );
        unawaited(_tickIdleWatcher());
      }
      _vmStates = vmStates;
      _vmDetails.removeWhere((name, _) => !currentVms.contains(name));
      if (_selectedVm == null || !currentVms.contains(_selectedVm)) {
        _selectedVm = currentVms.isEmpty ? null : currentVms.first;
      }
    });
    unawaited(_maybeOnboard());
  }

  Future<bool> _detectSsh(int port) => _probe.isSshAlive(port);
}
