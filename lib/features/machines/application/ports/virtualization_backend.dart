import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/guest_ip.dart';
import 'package:quickgui/features/machines/domain/port_registry.dart';

import 'proc.dart';

/// Public contract between quickgui and a virtualization backend.
///
/// The domain/presentation layers only see this interface; the concrete
/// implementation (QuickqemuBackend) adapts the external `quickemu` /
/// `quickget` executables. A FakeVirtualizationBackend exists for tests.
abstract class VirtualizationBackend {
  /// True when the backend executables are available on this host.
  Future<bool> checkAvailability();

  /// Installed backend version string, or empty when unavailable.
  Future<String> version();

  /// Machine-readable capability descriptor (`quickemu --capabilities`)
  /// or null when the backend does not publish one.
  Future<BackendCapabilities?> getCapabilities();

  /// OS catalogue entries as raw rows
  /// [displayName, os, release, option, downloader].
  Future<List<List<String>>> listOperatingSystems();

  /// VM names found in the working directory.
  Future<List<String>> listVirtualMachines();

  /// Structured VM state: {name, state, pid}.
  Future<VmInspection> inspectVirtualMachine(String vm);

  /// Snapshots of the VM described by [confPath], as normalized maps
  /// {id, name, date (unix seconds), vm-state-size} from the v1
  /// `vm-snapshots` contract. Empty when the backend does not publish
  /// the contract or the VM has no snapshots.
  Future<List<SnapshotEntry>> listSnapshots(String confPath);

  /// Starts a `quickget` download process for [os] [release] ([option]
  /// may be empty). [flags] appends quickget download modifiers such as
  /// `--unattended` or `--cloud-init`. [workingDirectory] overrides the
  /// download destination (STO-04 pool selection); null means the
  /// configured primary working directory. The caller owns the process:
  /// its streams drive progress, exitCode reports completion, and
  /// kill() cancels it.
  Future<RunningProc> startDownloadImage(
    String os,
    String release,
    String option, {
    List<String> flags = const [],
    String? workingDirectory,
  });

  /// Runs an arbitrary action: start/stop/pause/resume/snapshot/etc.
  /// Arguments are the full quickemu CLI tail (e.g. ['--vm','x.conf',
  /// '--snapshot','create','t1']). Returns exit code and merged output.
  Future<ProcResult> runAction(List<String> arguments);

  /// Runs [arguments] through the structured `--format json` contract
  /// and returns the envelope `data` payload. [command] is the logical
  /// command name the envelope must declare (e.g. 'delete-plan').
  /// Throws `AppFailure` on contract, coherence or backend failures —
  /// callers get typed errors instead of parsing stdout themselves.
  /// `--format json` is appended by the backend; do not repeat it.
  /// [cancelSignal] completes when the caller wants the underlying
  /// process terminated; the executor then throws a `cancelled`
  /// `AppFailure` after graceful-then-forced termination. [onMeta] is
  /// invoked once the envelope arrives with its `meta.operationId`
  /// (null when the backend did not emit one).
  Future<VmJsonReply> runVmJson(
    String command,
    List<String> arguments, {
    Future<void>? cancelSignal,
    void Function(String? operationId)? onMeta,
  });

  /// Queries the backend async-operation registry for [operationId].
  /// Returns the op state map (`state`, `progress`, `type`…) or null
  /// when the backend does not expose the registry / knows no such op.
  Future<BackendOpStatus?> operationStatus(String target, String operationId);

  /// VMs currently in the backend trash (`--trash-list`) — the
  /// structured delete path moves VMs there instead of unlinking.
  Future<List<TrashEntry>> listTrash();

  /// Restores a VM from the backend trash (`--trash-restore <vm>`).
  Future<void> restoreFromTrash(String vm);

  /// Permanently deletes everything in the backend trash
  /// (`--trash-empty`) — destructive; callers must confirm first.
  Future<void> emptyTrash();

  /// Verified backups for [target] (`--backup-list`): path, size and
  /// checksum state per archive.
  Future<List<BackupEntry>> listBackups(String target);

  /// Creates a verified archive of the VM (`--backup`).
  Future<void> createBackup(String target);

  /// Restores the VM from a backup archive (`--backup-restore <file>`).
  Future<void> restoreBackup(String target, String backupFile);

  /// Keeps the newest [keep] archives for the VM (`--backup-prune`).
  Future<void> pruneBackups(String target, {int keep = 5});

  /// Re-checks the archive checksum (`--backup-verify <file>`).
  Future<void> verifyBackup(String target, String backupFile);

  /// Snapshot dependency tree (`--snapshot-tree`): parents/branches so
  /// the UI can show lineage instead of a flat list.
  Future<List<SnapshotEntry>> snapshotTree(String confPath);

  /// Integrity check over the VM's snapshots (`--snapshot-verify`).
  Future<void> verifySnapshots(String confPath);

  /// Hot-plug a USB device into a running VM (`--hotplug-usb <dev>`).
  /// [persist] adds `--persist` so the device is recorded in the conf.
  Future<void> hotplugUsb(
    String confPath,
    String device, {
    bool persist = false,
  });

  /// Hot-plug a disk image into a running VM (`--hotplug-disk <path>`).
  /// [persist] adds `--persist` so the device is recorded in the conf.
  Future<void> hotplugDisk(
    String confPath,
    String diskPath, {
    bool persist = false,
  });

  /// Detaches a hot-plugged device by its QMP id (`--hotunplug <id>`).
  Future<void> hotunplug(String confPath, String device);

  /// Compacts the VM disk in place (`--disk-compact`).
  Future<void> diskCompact(String confPath);

  /// IOMMU/VFIO passthrough devices (`--vfio-scan`) — the structured
  /// scan lists candidates the user could assign to a VM.
  Future<List<VfioDevice>> vfioScan();

  /// Moves the VM directory to [destination] (`--move <dir>`).
  Future<void> moveVm(String confPath, String destination);

  /// Renames the VM (`--rename <newName>`).
  Future<void> renameVm(String confPath, String newName);

  /// Writes `<vm>.toml` next to the `.conf` (`--migrate-conf`, original
  /// kept). Once the .toml exists the backend consumes it instead.
  Future<TomlMigration> migrateConfToToml(String confPath);

  /// Host inventory from `--host-info` (kernel, KVM, IOMMU, qemu and
  /// dependency flags in one machine-readable call). Null when the
  /// backend predates the structured contract.
  Future<HostInfo?> hostInfo();

  /// Lists every async operation the backend registry holds for
  /// [target] (`{operationId,type,state,progress,startedAt}` entries).
  /// Empty when the backend has no registry.
  Future<List<OperationEntry>> listOperations(String target);

  /// Cancels a registered async operation — the backend marks it
  /// cancelled and terminates its worker when possible.
  Future<void> cancelOperation(String target, String operationId);

  /// Structured VM event tail (`--events <cursor>`): JSONL records with
  /// `seq > cursor` for resumable reading. Empty when unsupported.
  Future<List<JournalEvent>> readEvents(String target, {int cursor = 0});

  /// Runs a quickget action (e.g. ['--create-config','name','/path.iso']).
  /// [workingDirectory] overrides the spawn cwd — quickget writes the
  /// generated .conf there, which is how STO-04 pool targets work.
  Future<ProcResult> runQuickget(
    List<String> arguments, {
    String? workingDirectory,
  });

  /// Exports the VM disk and config as `vmName.tar.gz`.
  Future<ProcResult> exportVm(String vmName);

  /// Verifies the downloaded image at [isoPath] with `chunkcheck`.
  Future<ProcResult> verifyImage(String isoPath);

  /// Force-stops the VM via `killall`, the legacy fallback for backends
  /// too old for `--kill`. [confPath] locates the pidfile when the conf
  /// lives outside the primary working directory (extra pools, STO-04).
  Future<ProcResult> killVmProcess(String vmName, {String? confPath});

  /// Opens the VM directory in the host file manager.
  Future<ProcResult> openVmFolder(String vmName);

  /// Launches the SPICE viewer attached to [spicePort].
  Future<ProcResult> launchSpiceViewer(
    String spicePort, {
    String viewer = 'spicy',
    bool fullscreen = false,
  });

  /// Removes the stale known_hosts entry for the VM's SSH port, e.g.
  /// when a new guest reuses the port of a deleted VM.
  Future<ProcResult> forgetSshHostKey(String sshPort);

  /// Opens [terminalEmulator] running an ssh session into the VM as
  /// [user] on [sshPort]. [host] defaults to `localhost` (the
  /// forwarded-port path); a bridged guest address reported by the
  /// agent may be passed instead — it is validated before reaching
  /// the shell string (QG-051).
  ///
  /// GUEST-06 credential profile: [identityFile] adds `ssh -i`, and
  /// [askpassScript] points at an `SSH_ASKPASS` helper (exported with
  /// `SSH_ASKPASS_REQUIRE=force`) so a keyring-stored password feeds
  /// the prompt without touching argv or disk.
  Future<ProcResult> connectSsh({
    required String terminalEmulator,
    required String user,
    required String sshPort,
    String? host,
    String? identityFile,
    String? askpassScript,
  });

  /// Non-interactive SSH reachability/auth probe (GUEST-06 "test
  /// credential"): `ssh … true` with a short connect timeout, host-key
  /// auto-accept, `BatchMode` when there is no [askpassScript] and a
  /// single password prompt when there is. The exit code distinguishes
  /// reachable (0) from auth/network failures.
  Future<ProcResult> probeSsh({
    required String user,
    required String sshPort,
    String? host,
    String? identityFile,
    String? askpassScript,
  });

  /// NET-06: applies the conf's `port_forwards` rules (`hostPort:
  /// guestPort`, tcp+udp pairs) to the live user netdev via HMP —
  /// adds what's missing, removes stale user rules (never the
  /// tcp-only SSH forward), and reports each action in stdout. The VM
  /// must be running.
  Future<ProcResult> reconcilePortForwards(String target, List<String> rules);

  /// Runs the backend's diagnostics report (`quickreport`).
  Future<ProcResult> diagnosticsReport();

  /// Converts the disk image at [inputPath] to qcow2 at [outputPath]
  /// (`qemu-img convert`). Used when importing foreign image formats.
  Future<ProcResult> convertDiskImage(String inputPath, String outputPath);

  /// Streams op-state changes (`--op-watch`); replaces --op-list polling.
  Stream<OperationEntry> watchOperations(String target);

  /// Sends an HMP command to the VM's QEMU monitor socket
  /// (`--monitor-cmd`). Returns the command output — the VM must be
  /// running and the backend must expose `monitorCommands`.
  Future<ProcResult> monitorCommand(String target, String command);

  /// Per-VM QMP metrics (`--stats`).
  Future<VmStats?> vmStats(String target);

  /// STO-10: re-opens every block device whose io-status is
  /// failed/nospace (`--reconnect-disks` → `blockdev-reopen` per
  /// node). For a dead remote-disk transport (nbd/iscsi/rbd) this is
  /// the only QEMU-supported retry short of a reboot. Exit code 0
  /// means every failed device reopened.
  Future<ProcResult> reconnectDisks(String target);

  /// Guest network addresses via the QEMU Guest Agent
  /// (`quickemu guest ip` → `vm.ip`). Returns `{ipv4, ipv6, iface}` —
  /// or null when the backend predates the guest verbs. Typed QGA
  /// failures (`channel_missing`, `agent_not_ready`…) propagate as
  /// AppFailure so callers can distinguish "no agent" from
  /// "no address yet" (QG-050).
  Future<GuestIpInfo?> guestIpInfo(String confPath);

  /// Agent liveness probe (`guest ping` → `guest.ping`); returns
  /// `{vm, alive}` or null when the backend lacks the guest verbs.
  Future<GuestPing?> guestPing(String confPath);

  /// Guest OS facts reported by the agent (`guest info` →
  /// `guest.info`) — hostname, osinfo, uptime, logged-in users.
  /// Null when the envelope carries no data payload; contract
  /// failures propagate as AppFailure.
  Future<GuestInfo?> guestInfo(String confPath);

  /// Runs [argv] inside the guest (`guest exec --vm <conf> -- <argv>`
  /// → `guest.exec`). Returns the captured result map
  /// `{exitCode, stdout, stderr, exited, truncated}` — a non-zero
  /// guest exit is a *result*, not a transport failure. Null on old
  /// backends; agent-missing codes propagate as AppFailure.
  ///
  /// [shell] routes argv through the guest's `/bin/sh -c`. Default is
  /// direct exec (safe — argv elements can never re-expand inside the
  /// guest): opt in only for user-typed command lines that need pipes
  /// or redirects (the scheduler does). Windows guests have no /bin/sh:
  /// an argv like `['powershell', '-NoProfile', '-Command', …]` already
  /// runs directly under the safe default.
  Future<GuestExecResult?> guestExec(
    String confPath,
    List<String> argv, {
    bool shell = false,
  });

  /// Streams a file over the guest agent (`guest push|pull` →
  /// `guest.push`/`guest.pull`). Returns `{bytes, sha256, verified,
  /// truncated}`. [push] writes [localPath] into [guestPath] inside
  /// the VM (restricted mode — absolute/deep paths may be refused);
  /// otherwise reads [guestPath] out to [localPath] ([force] allows
  /// overwriting an existing local file). Null when the envelope
  /// carries no data payload; agent-missing codes propagate as
  /// AppFailure.
  Future<GuestTransferResult?> guestTransfer(
    String confPath, {
    required bool push,
    required String localPath,
    required String guestPath,
    bool force = false,
  });

  /// Graceful power action over the guest agent
  /// (`guest shutdown|reboot|halt` → `guest.<action>`). The backend
  /// falls back to the ACPI monitor path when the agent is absent.
  Future<ProcResult> guestPower(String confPath, String action);

  /// Filesystem freeze state (`guest fsfreeze status|freeze|thaw` →
  /// `guest.fsfreeze`) — quiesce the guest before consistent
  /// snapshots/backups. Returns `{vm, state}` or null when the
  /// envelope carries no data payload.
  Future<GuestFsFreezeResult?> guestFsFreeze(String confPath, String sub);

  /// Opens [terminalEmulator] running an interactive backend session —
  /// `quickemu <tool> --vm <conf>`. Interactive tools (sftp, scp with
  /// prompts, telnet consoles) need a real TTY; [tool] is validated
  /// before reaching the `sh -c` string.
  Future<ProcResult> launchVmToolInTerminal(
    String terminalEmulator,
    String tool,
    String confPath,
  );

  /// Writes a `~/.ssh/config` stanza for the VM
  /// (`quickemu ssh-config --vm <conf>` → `vm.ssh_config`).
  Future<ProcResult> sshConfig(String confPath);

  /// GUEST-03: offline guest-filesystem access needs libguestfs on
  /// the host — probes `virt-ls` + `virt-copy-out`. False means the
  /// UI should hide the entry or explain what to install.
  Future<bool> offlineDiskToolsAvailable();

  /// `virt-filesystems -a <disk> --filesystems` — one filesystem
  /// device per line (`/dev/sda1`, `/dev/vg/root`); the caller picks
  /// which partition to browse on multi-partition/LVM disks.
  Future<ProcResult> offlineDiskPartitions(String diskPath);

  /// `virt-ls -l -a <disk> [-m dev=<device>] -- <dir>` — an
  /// `ls -l`-style listing of one directory inside a *stopped* VM's
  /// disk image. Read-only by construction; libguestfs never mounts
  /// the image writable. [device] selects the partition on
  /// multi-filesystem disks; null lets libguestfs pick the root.
  Future<ProcResult> offlineDiskList(
    String diskPath,
    String dir, {
    String? device,
  });

  /// `virt-copy-out -a <disk> [-m dev=<device>] <guestPath> <destDir>`
  /// — extracts one file or directory tree from the stopped VM into
  /// a host folder.
  Future<ProcResult> offlineDiskPull(
    String diskPath,
    String guestPath,
    String destDir, {
    String? device,
  });

  /// Global VM inventory (`--inventory` -> vms.json).
  Future<VmInventory> listInventory();

  /// COW clone via qcow2 backing-file (`--linked-clone`).
  Future<void> linkedClone(String target, String destination);

  /// Reusable profile preset (`--profile`).
  Future<void> startWithProfile(String target, String profile);

  /// quickemu-plugin-* on PATH (`--plugins`).
  Future<List<String>> listPlugins();

  /// QGUI-P1-044: the cross-instance port registry snapshot. Backends
  /// without the registry tool report `supported: false` — never an
  /// error, since absence of the feature must not break diagnostics.
  Future<PortRegistryState> listPortReservations();

  /// Finds an unreserved port in `[lo, hi]` consulting the global
  /// registry (and the host's bound sockets where the backend checks
  /// them). Null when the range is exhausted or the tool is absent.
  Future<int?> findFreeRegistryPort({required int lo, required int hi});
}
