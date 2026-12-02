import 'dart:async';

import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/guest_ip.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/machines/application/ports/forwarding_backend.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/providers/api_routing_backend_provider.dart';

final trackedBackendProvider = Provider<VirtualizationBackend>(
  (ref) => _TrackedBackend(
    ref.watch(apiRoutingBackendProvider),
    <T>(kind, target, action, {retrySpec, onCancel, opTarget}) => ref
        .read(activityProvider.notifier)
        .run<T>(
          kind,
          target,
          action,
          retrySpec: retrySpec,
          onCancel: onCancel,
          opTarget: opTarget,
        ),
    onOperationRegistered: ref
        .read(activityProvider.notifier)
        .startOperationWatch,
  ),
);

typedef _Track = Future<T> Function<T>(
  OperationKind,
  String,
  Future<T> Function(AppOperation operation), {
  RetrySpec? retrySpec,
  Future<void> Function()? onCancel,
  String? opTarget,
});

class _TrackedBackend extends ForwardingVirtualizationBackend {
  _TrackedBackend(super.inner, this.track, {this.onOperationRegistered});
  final _Track track;

  /// Called once a backend `operationId` arrives — subscribes the
  /// activity centre to the live `--op-watch` stream for the VM.
  /// opTarget is the conf stem (path without `.conf`) when the
  /// display target is only a label, not a VM name.
  final void Function(String target, {String? opTarget})? onOperationRegistered;

  /// Commands that are unsafe to interrupt mid-flight — killing the
  /// process could leave the VM config or disks half-modified.
  static const _nonCancellableCommands = {
    'delete-vm',
    'delete-disk',
    'delete-plan',
    'clone',
  };

  /// Read-only queries that must not appear as activity operations —
  /// same policy the raw-args path applied to `--delete-plan`/`--status`.
  static const _untrackedCommands = {'delete-plan', 'status', 'vm-status'};

  @override
  Future<VmJsonReply> runVmJson(
    String command,
    List<String> arguments, {
    Future<void>? cancelSignal,
    void Function(String? operationId)? onMeta,
  }) {
    if (_untrackedCommands.contains(command)) {
      return inner.runVmJson(
        command,
        arguments,
        cancelSignal: cancelSignal,
        onMeta: onMeta,
      );
    }
    // Infer the activity kind/target from the quickemu arg tail — same
    // conventions as runAction.
    final index = arguments.indexOf('--vm');
    final target = index >= 0 && index + 1 < arguments.length
        ? p.basenameWithoutExtension(arguments[index + 1])
        : 'Quickemu';
    final kind = command.startsWith('snapshot-')
        ? OperationKind.snapshot
        : command == 'clone'
        ? OperationKind.clone
        : command == 'disk-resize'
        ? OperationKind.resize
        : command.startsWith('delete-')
        ? OperationKind.delete
        : command == 'kill' || command == 'powerdown' || command == 'stop'
        ? OperationKind.stop
        : command == 'start'
        ? OperationKind.start
        : OperationKind.command;
    final retrySpec = RetrySpec(
      command: command,
      arguments: List.of(arguments),
      regeneratesPlan: kind == OperationKind.delete,
      requiresConfirmation: kind == OperationKind.delete,
      idempotent:
          kind == OperationKind.start ||
          kind == OperationKind.stop ||
          kind == OperationKind.command,
    );
    // Destructive commands get no kill switch — an interrupted delete or
    // clone can leave disks/configs in a worse state than letting it run.
    final cancellable =
        cancelSignal == null && !_nonCancellableCommands.contains(command);
    final cancel = cancellable ? Completer<void>() : null;
    return track<VmJsonReply>(
      kind,
      target,
      (op) => inner.runVmJson(
        command,
        arguments,
        cancelSignal: cancelSignal ?? cancel?.future,
        onMeta: (id) {
          op.backendOperationId = id;
          if (id != null) {
            onOperationRegistered?.call(
              target,
              opTarget: index >= 0 && index + 1 < arguments.length
                  ? p.withoutExtension(arguments[index + 1])
                  : null,
            );
          }
          onMeta?.call(id);
        },
      ),
      retrySpec: retrySpec,
      onCancel: cancel == null ? null : () async => cancel.complete(),
      opTarget: index >= 0 && index + 1 < arguments.length
          ? p.withoutExtension(arguments[index + 1])
          : null,
    );
  }

  /// Read-only registry query — not a mutating action, so it is
  /// deliberately NOT tracked as an activity operation.
  @override
  Future<BackendOpStatus?> operationStatus(String target, String operationId) =>
      inner.operationStatus(target, operationId);
  @override
  Future<void> restoreFromTrash(String vm) => track<void>(
    OperationKind.restore,
    vm,
    (op) => inner.restoreFromTrash(vm),
  );

  @override
  Future<void> emptyTrash() =>
      track<void>(OperationKind.delete, 'trash', (op) => inner.emptyTrash());
  @override
  Future<void> createBackup(String target) => track<void>(
    OperationKind.command,
    '$target backup',
    (op) => inner.createBackup(target),
    opTarget: target,
  );

  @override
  Future<void> restoreBackup(String target, String backupFile) => track<void>(
    OperationKind.restore,
    '$target from ${p.basename(backupFile)}',
    (op) => inner.restoreBackup(target, backupFile),
    opTarget: target,
  );
  @override
  Future<void> verifyBackup(String target, String backupFile) => track<void>(
    OperationKind.command,
    'backup-verify ${p.basename(backupFile)}',
    (op) => inner.verifyBackup(target, backupFile),
    opTarget: target,
  );

  @override
  Future<List<SnapshotEntry>> snapshotTree(String confPath) =>
      inner.snapshotTree(confPath);

  @override
  Future<void> verifySnapshots(String confPath) => track<void>(
    OperationKind.command,
    'snapshot-verify ${p.basename(confPath)}',
    (op) => inner.verifySnapshots(confPath),
    opTarget: p.withoutExtension(confPath),
  );
  @override
  Future<void> hotplugUsb(
    String confPath,
    String device, {
    bool persist = false,
  }) => track<void>(
    OperationKind.command,
    'hotplug-usb ${p.basename(confPath)}',
    (op) => inner.hotplugUsb(confPath, device, persist: persist),
    opTarget: p.withoutExtension(confPath),
  );

  @override
  Future<void> hotplugDisk(
    String confPath,
    String diskPath, {
    bool persist = false,
  }) => track<void>(
    OperationKind.command,
    'hotplug-disk ${p.basename(confPath)}',
    (op) => inner.hotplugDisk(confPath, diskPath, persist: persist),
    opTarget: p.withoutExtension(confPath),
  );

  @override
  Future<void> hotunplug(String confPath, String device) => track<void>(
    OperationKind.command,
    'hotunplug ${p.basename(confPath)}',
    (op) => inner.hotunplug(confPath, device),
    opTarget: p.withoutExtension(confPath),
  );

  @override
  Future<void> diskCompact(String confPath) => track<void>(
    OperationKind.command,
    'disk-compact ${p.basename(confPath)}',
    (op) => inner.diskCompact(confPath),
    opTarget: p.withoutExtension(confPath),
  );
  @override
  Future<void> moveVm(String confPath, String destination) => track<void>(
    OperationKind.command,
    'move ${p.basename(confPath)}',
    (op) => inner.moveVm(confPath, destination),
    opTarget: p.withoutExtension(confPath),
  );

  @override
  Future<void> renameVm(String confPath, String newName) => track<void>(
    OperationKind.command,
    'rename ${p.basename(confPath)}',
    (op) => inner.renameVm(confPath, newName),
    opTarget: p.withoutExtension(confPath),
  );

  @override
  Future<TomlMigration> migrateConfToToml(String confPath) => track(
    OperationKind.convert,
    '${p.basename(confPath)} → toml',
    (op) => inner.migrateConfToToml(confPath),
    opTarget: p.withoutExtension(confPath),
  );
  @override
  Future<ProcResult> runQuickget(
    List<String> arguments, {
    String? workingDirectory,
  }) => arguments.contains('--create-config')
      ? track(
          OperationKind.import,
          arguments.length > 1 ? arguments[1] : '',
          (op) =>
              inner.runQuickget(arguments, workingDirectory: workingDirectory),
        )
      : inner.runQuickget(arguments, workingDirectory: workingDirectory);
  @override
  Future<ProcResult> exportVm(String vmName) => track(
    OperationKind.export,
    vmName,
    (op) => inner.exportVm(vmName),
    opTarget: vmName,
  );
  @override
  Future<ProcResult> verifyImage(String isoPath) => track(
    OperationKind.verify,
    p.basename(isoPath),
    (op) => inner.verifyImage(isoPath),
  );
  @override
  Future<ProcResult> killVmProcess(String vmName, {String? confPath}) => track(
    OperationKind.stop,
    vmName,
    (op) => inner.killVmProcess(vmName, confPath: confPath),
    opTarget: confPath == null ? null : p.withoutExtension(confPath),
  );
  @override
  Future<ProcResult> launchSpiceViewer(
    String spicePort, {
    String viewer = 'spicy',
    bool fullscreen = false,
  }) => track(
    OperationKind.command,
    'SPICE :$spicePort',
    (op) => inner.launchSpiceViewer(
      spicePort,
      viewer: viewer,
      fullscreen: fullscreen,
    ),
  );
  @override
  Future<ProcResult> connectSsh({
    required String terminalEmulator,
    required String user,
    required String sshPort,
    String? host,
    String? identityFile,
    String? askpassScript,
  }) => track(
    OperationKind.command,
    'SSH ${host ?? 'localhost'}:$sshPort',
    (op) => inner.connectSsh(
      terminalEmulator: terminalEmulator,
      user: user,
      sshPort: sshPort,
      host: host,
      identityFile: identityFile,
      askpassScript: askpassScript,
    ),
  );
  @override
  Future<ProcResult> probeSsh({
    required String user,
    required String sshPort,
    String? host,
    String? identityFile,
    String? askpassScript,
  }) => track(
    OperationKind.command,
    'SSH probe ${host ?? 'localhost'}:$sshPort',
    (op) => inner.probeSsh(
      user: user,
      sshPort: sshPort,
      host: host,
      identityFile: identityFile,
      askpassScript: askpassScript,
    ),
  );
  @override
  Future<ProcResult> reconcilePortForwards(String target, List<String> rules) =>
      track(
        OperationKind.command,
        'Port forwards $target',
        (op) => inner.reconcilePortForwards(target, rules),
      );
  @override
  Future<ProcResult> diagnosticsReport() => track(
    OperationKind.command,
    'Quickemu report',
    (op) => inner.diagnosticsReport(),
  );
  @override
  Future<ProcResult> convertDiskImage(String inputPath, String outputPath) =>
      track(
        OperationKind.convert,
        p.basename(outputPath),
        (op) => inner.convertDiskImage(inputPath, outputPath),
      );

  /// Read-only guest query — same policy as vmStats: no activity op.
  @override
  /// Read-only guest query — same policy as vmStats: no activity op.
  @override
  Future<GuestIpInfo?> guestIpInfo(String confPath) =>
      inner.guestIpInfo(confPath);
  @override
  Future<void> linkedClone(String target, String destination) => track<void>(
    OperationKind.clone,
    '$target → ${p.basename(destination)}',
    (op) => inner.linkedClone(target, destination),
    opTarget: target,
  );

  @override
  Future<void> startWithProfile(String target, String profile) => track<void>(
    OperationKind.start,
    '$target ($profile)',
    (op) => inner.startWithProfile(target, profile),
    opTarget: target,
  );
}
