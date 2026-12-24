import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/downloads/domain/download_failure.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/start_gate_check.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/machines/application/start_vm.dart';
import 'package:quickgui/features/machines/domain/vm_start_gate.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/core/errors/app_failure_presenter.dart';

final downloadTasksProvider = Provider<DownloadTasks>(DownloadTasks.new);

/// Caps the persisted download history — every successful download
/// appended a line and nothing trimmed it, so the pref grew without
/// bound. Keeps the newest [_downloadHistoryLimit] entries.
const int _downloadHistoryLimit = 100;

List<String> boundedDownloadHistory(List<String> entries) =>
    entries.length <= _downloadHistoryLimit
    ? entries
    : entries.sublist(entries.length - _downloadHistoryLimit);

class DownloadTasks {
  DownloadTasks(this.ref);
  final Ref ref;

  /// Serializes the post-download preference writes — the
  /// read-modify-write on newly-installed/history drops entries when
  /// two downloads finish together.
  Future<void> _persistQueue = Future<void>.value();

  AppOperation start({
    required String os,
    required String release,
    String edition = '',
    Map<String, String> configuration = const {},
    List<String> flags = const [],
    String? directory,
    bool startAfter = false,
    String? retryOf,
  }) {
    // STO-04: an explicit pool directory wins over the primary working
    // directory — both the quickget cwd and the post-download conf
    // discovery resolve inside it.
    final String targetDirectory =
        directory ?? ref.read(workingDirectoryProvider);
    final target = '$os-$release';
    // Activity/history display target: include the edition so museum
    // machines — hundreds of slugs under a single "vom-latest" release —
    // stay distinguishable in the operation list. `target` itself still
    // drives the generated-.conf lookup below.
    final displayTarget = edition.isEmpty ? target : '$target-$edition';
    RunningProc? process;
    var cancelled = false;
    final activity = ref.read(activityProvider.notifier);
    final operation = activity.start(
      OperationKind.download,
      displayTarget,
      onCancel: () async {
        cancelled = true;
        // Cooperative first, forced after the grace window, group-wide
        // where the spawn could lead one — the full P0-032 contract
        // lives behind the port so this layer never touches dart:io.
        await process?.terminate();
      },
      // P0-031: the retry spec carries the structured parameters the
      // flow needs to rebuild the identical request — never re-parsed
      // out of CLI flags. `arguments` mirrors the real quickget
      // invocation for the transparency dialog.
      retrySpec: RetrySpec(
        command: 'quickget',
        arguments: [os, release, if (edition.isNotEmpty) edition, ...flags],
        parameters: {
          'os': os,
          'release': release,
          if (edition.isNotEmpty) 'edition': edition,
          if (flags.isNotEmpty) 'flags': flags,
          'directory': targetDirectory,
          if (configuration.isNotEmpty) 'configuration': configuration,
          if (startAfter) 'startAfter': true,
        },
        // quickget resumes the .part staging file on re-run —
        // repeating the same download never re-downloads intact bytes.
        idempotent: true,
      ),
      retryOf: retryOf,
    );
    final backend = ref.read(backendProvider);
    final store = ref.read(vmConfigStoreProvider);
    final prefs = ref.read(preferencesRepositoryProvider);
    unawaited(() async {
      var output = '';
      void capture(String chunk) {
        output += chunk;
        if (output.length > 65536) {
          output = output.substring(output.length - 65536);
        }
        final matches = RegExp(r'([0-9]+(?:\.[0-9]+)?)%')
            .allMatches(chunk)
            .toList();
        final last = matches.isEmpty ? null : matches.last[1];
        final parsed = last == null ? null : double.tryParse(last);
        final progress = parsed == null ? null : parsed / 100;
        activity.update(
          operation,
          cancelled
              ? const OperationState.cancelling()
              : OperationState.running(progress: progress?.clamp(0, 1)),
          output: output,
        );
      }

      try {
        process = await backend.startDownloadImage(
          os,
          release,
          edition,
          flags: flags,
          workingDirectory: targetDirectory,
        );
        // The cancel landed while the spawn was still in flight — the
        // onCancel hook found no process yet, so terminate here with
        // the same escalating contract instead of a bare kill.
        if (cancelled) unawaited(process!.terminate());
        // allowMalformed: download output can carry non-UTF-8 bytes
        // (locale text, filenames) — a strict decoder would fail the
        // Future.wait before the exit code is even read, marking a
        // successful download as failed.
        final stdout = process!.stdout
            .transform(const Utf8Decoder(allowMalformed: true))
            .forEach(capture);
        final stderr = process!.stderr
            .transform(const Utf8Decoder(allowMalformed: true))
            .forEach(capture);
        final exit = await process!.exitCode;
        await Future.wait([stdout, stderr]);
        if (cancelled || exit < 0) {
          activity.update(
            operation,
            const OperationState.cancelled(),
            output: output,
          );
          return;
        }
        if (exit != 0) {
          // E10: classify instead of storing the raw exit code plus a
          // 64 KB output blob — the row shows a one-line summary, the
          // full output stays in the tile's detail buffer, and the
          // retryable flag drives the retry affordance honestly.
          final failure = classifyDownloadFailure(
            exitCode: exit,
            output: output,
          );
          activity.update(
            operation,
            OperationState.failed(
              code: failure.code,
              message: downloadFailureMessage(failure, output),
              retryable: failure.retryable,
            ),
            output: output,
          );
          return;
        }
        // Prefer the conventional quickget name — the conf sits next
        // to the VM dir as <os>-<release>[-<edition>].conf (edition
        // downloads never produce the bare name); fall back to the
        // newest .conf only when it is absent.
        final expected = '$displayTarget.conf';
        final confs =
            Directory(targetDirectory)
                .listSync()
                .whereType<File>()
                .where((f) => f.path.endsWith('.conf'))
                .toList()
              ..sort(
                (a, b) => b.lastModifiedSync().compareTo(a.lastModifiedSync()),
              );
        File? conf = confs.isEmpty ? null : confs.first;
        for (final f in confs) {
          if (p.basename(f.path) == expected) {
            conf = f;
            break;
          }
        }
        if (conf == null) {
          throw StateError(
            'The expected configuration was not generated: $expected',
          );
        }
        if (configuration.isNotEmpty) {
          store.writeAll(conf.path, configuration);
        }
        final vmName = p.basenameWithoutExtension(conf.path);
        final persist = _persistQueue.then((_) async {
          final newlyInstalled =
              await prefs.getAs<List<String>>(prefNewlyInstalledVms) ?? [];
          await prefs.set(
            prefNewlyInstalledVms,
            {...newlyInstalled, vmName}.toList(),
          );
          final history =
              await prefs.getAs<List<String>>(prefDownloadHistory) ?? [];
          await prefs.set(
            prefDownloadHistory,
            boundedDownloadHistory([
              ...history,
              '$vmName — ${DateTime.now().toIso8601String()}',
            ]),
          );
        });
        // Keep the chain alive if one persist fails — the op's own
        // catch still sees the error through `persist`.
        _persistQueue = persist.catchError((_) {});
        await persist;
        activity.update(
          operation,
          const OperationState.succeeded(null),
          output: output,
        );
        if (startAfter) {
          unawaited(_startAfterDownload(vmName));
        }
      } catch (error) {
        activity.update(
          operation,
          OperationState.failed(
            code: 'download.failed',
            message: appFailurePresenter.present(error).userMessage,
          ),
          output: output.isEmpty ? '$error' : output,
        );
      }
    }());
    return operation;
  }

  /// P0-031: retries a failed download by re-entering the full flow
  /// with the exact parameters the original attempt used — disk-space
  /// preflight, catalogue resolution and quickget's own .part resume
  /// all re-run by construction, never re-parsed out of CLI flags.
  /// The new attempt links back through [OperationHistoryEntry] so the
  /// activity centre reconciles the original failure on completion.
  void retryDownload(OperationHistoryEntry entry) {
    final spec = entry.retrySpec;
    final params = spec?.parameters;
    if (spec == null || params == null || !entry.retryable) {
      throw StateError('${entry.target} is not retryable');
    }
    final activity = ref.read(activityProvider.notifier);
    if (activity.retryInFlight(entry)) {
      throw StateError('${entry.target} already has an operation in flight');
    }
    activity.setLifecycle(entry, OperationLifecycle.retrying);
    final configuration = params['configuration'];
    final flags = params['flags'];
    start(
      os: '${params['os']}',
      release: '${params['release']}',
      edition: '${params['edition'] ?? ''}',
      configuration: configuration is Map
          ? {for (final e in configuration.entries) '${e.key}': '${e.value}'}
          : const {},
      flags: flags is List ? [for (final f in flags) '$f'] : const [],
      directory: params['directory'] is String
          ? params['directory'] as String
          : null,
      startAfter: params['startAfter'] == true,
      retryOf: entry.id,
    );
  }

  /// Wizard "start after download": the completion is unattended, so
  /// admission control cannot be a dialog — a blocked or failed start
  /// surfaces as its own activity operation with the gate reason,
  /// next to the succeeded download it belongs to.
  Future<void> _startAfterDownload(String vmName) async {
    final activity = ref.read(activityProvider.notifier);
    final startOp = activity.start(OperationKind.start, vmName);
    try {
      await ref.read(uiPreferencesProvider.notifier).ensureLoaded();
      final limits = ref.read(uiPreferencesProvider);
      final decision =
          await StartGateCheck(
            ref.read(backendProvider),
            ref.read(hostProbeProvider),
          ).evaluate(
            vmName,
            maxRunning: limits.maxRunningVms,
            reserveMb: limits.hostRamReserveMb,
          );
      if (!decision.allowed) {
        activity.update(
          startOp,
          OperationState.failed(
            code: 'vm.start_blocked',
            message: switch (decision.reason) {
              StartBlockReason.cap => 'The configured maximum of simultaneous machines is already running.',
              StartBlockReason.memory => 'Not enough memory available on the host for this machine and the configured reserve.',
              StartBlockReason.portConflict =>
                'A host port this machine needs is already taken: ${(decision.conflicts ?? const []).map((c) => '${c.service} ${c.port}').join(', ')}.',
              null => 'Start blocked.',
            },
          ),
        );
        return;
      }
      final result = await StartVm(ref.read(backendProvider))(vmName);
      if (result is Err) {
        activity.update(
          startOp,
          OperationState.failed(
            code: 'vm.start_failed',
            message: result.failure.message,
          ),
        );
        return;
      }
      activity.update(startOp, const OperationState.succeeded(null));
    } catch (error) {
      activity.update(
        startOp,
        OperationState.failed(
          code: 'vm.start_failed',
          message: appFailurePresenter.present(error).userMessage,
        ),
        output: '$error',
      );
    }
  }
}
