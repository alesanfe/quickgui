import 'dart:convert';

import 'package:logging/logging.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';

/// Runs [command]/[arguments] through the structured `--format json`
/// contract ([VirtualizationBackend.runVmJson]) and projects the result
/// onto [ProcResult] for callers that display command output.
///
/// Success carries the command's human payload in stdout — `data.reply`
/// for monitor commands, `data.message` when present, compact JSON for
/// any other non-empty data. Failure carries the typed
/// [AppFailure.userMessage] on stderr with exit code 1 — the same
/// boundary conversion the UI already applies to typed failures
/// (`ProcResult(1, '', '$e')` in the managers).
Future<ProcResult> runVmAction(
  VirtualizationBackend backend,
  String command,
  List<String> arguments,
) async {
  final sw = Stopwatch()..start();
  try {
    final reply = await backend.runVmJson(command, arguments);
    AppLog.event(
      AppLog.backendContract,
      Level.FINE,
      'structured command completed',
      command: command,
      durationMs: sw.elapsedMilliseconds,
      exitCode: 0,
      legacy: false,
    );
    return ProcResult(0, actionOutput(reply.data), '');
  } on AppFailure catch (e) {
    AppLog.event(
      AppLog.backendContract,
      Level.WARNING,
      'structured command failed',
      command: command,
      durationMs: sw.elapsedMilliseconds,
      failureCode: e.code,
      legacy: false,
    );
    return ProcResult(1, '', e.userMessage);
  }
}

/// Best human-readable projection of a command's `data` payload —
/// shared by `runVmAction` and the legacy-fallback wrapper so callers
/// that inspect ProcResult output see the same text either way.
String actionOutput(Map<String, dynamic> data) {
  final reply = data['reply'];
  if (reply is String && reply.trim().isNotEmpty) return reply;
  final message = data['message'];
  if (message is String && message.trim().isNotEmpty) return message;
  return data.isEmpty ? '' : jsonEncode(data);
}
