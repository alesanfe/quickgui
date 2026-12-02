import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';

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
        process?.kill();
      },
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
        if (cancelled) process!.kill();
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
          activity.update(
            operation,
            OperationState.failed(code: 'download.exit_$exit', message: output),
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
      } catch (error) {
        activity.update(
          operation,
          OperationState.failed(code: 'download.failed', message: '$error'),
          output: output,
        );
      }
    }());
    return operation;
  }
}
