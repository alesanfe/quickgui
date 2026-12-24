import 'dart:io';

import 'package:flutter/material.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:path/path.dart' as p;

import 'package:quickgui/features/diagnostics/application/ports/host_probe.dart';

import 'package:quickgui/features/machines/domain/conf_validation.dart';
import 'package:quickgui/features/machines/presentation/details/conf_issue_messages.dart';

/// The semantic-validation gate shared by every conf-editing surface
/// (QGUI-P0-027): the raw text editor and the structured settings page
/// both validate before persist, and both present the result the same
/// way.
///
/// [blocking] marks the presence of errors — the escape is demoted to
/// a quiet button but never removed: validation reads the host as it
/// is NOW, and a disk on an unmounted external drive is a correct
/// configuration the probe cannot see. Warnings keep the escape
/// primary. Returns true when the save may proceed.
Future<bool?> showConfValidationDialog(
  BuildContext context,
  List<ConfIssue> issues, {
  required bool blocking,
}) {
  final errors = issues
      .where((i) => i.severity == ConfIssueSeverity.error)
      .toList();
  final warnings = issues
      .where((i) => i.severity == ConfIssueSeverity.warning)
      .toList();
  return showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        blocking
            ? context.t(
                '{0} problem(s) in this configuration',
                args: ['${errors.length}'],
              )
            : context.t(
                '{0} warning(s) in this configuration',
                args: ['${warnings.length}'],
              ),
      ),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final issue in [...errors, ...warnings])
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        issue.severity == ConfIssueSeverity.error
                            ? Icons.error_outline
                            : Icons.warning_amber_outlined,
                        size: 18,
                        color: issue.severity == ConfIssueSeverity.error
                            ? Theme.of(context).colorScheme.error
                            : Theme.of(context).colorScheme.tertiary,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(describeConfIssue(context, issue))),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.t('Keep editing')),
        ),
        if (blocking)
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('Save anyway')),
          )
        else
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.t('Save anyway')),
          ),
      ],
    ),
  );
}

/// Gates the save on the shared validation dialog over precomputed
/// [issues]. Returns true when the save may proceed
/// (no issues, or the user chose to save anyway).
///
/// Shared so the editor and the settings page cannot drift apart on
/// what "validate before persist" means.
Future<bool> confirmConfSave(
  BuildContext context,
  List<ConfIssue> issues,
) async {
  if (issues.isEmpty) return true;
  final blocking = issues.any((i) => i.severity == ConfIssueSeverity.error);
  final proceed = await showConfValidationDialog(
    context,
    issues,
    blocking: blocking,
  );
  return proceed == true;
}

/// Assembles the host facts the validator cannot reach on its own —
/// shared so every editing surface probes the same way. Probe failure
/// degrades to absent facts, which skip those checks instead of
/// failing closed.
Future<ConfValidationFacts> assembleConfValidationFacts(
  HostProbe probe,
  String vmDir,
) async {
  int? cores;
  int? ramMb;
  try {
    final r = await probe.hostResources();
    cores = r.cpuCount;
    final bytes = r.ramBytes;
    if (bytes != null) ramMb = bytes ~/ (1024 * 1024);
  } catch (_) {
    // Probe failure → absent facts → host-bound checks skipped.
  }
  return ConfValidationFacts(
    hostCores: cores,
    hostRamMb: ramMb,
    vmDir: vmDir,
    pathExists: (raw) {
      final resolved = p.isAbsolute(raw) ? raw : p.join(vmDir, raw);
      return FileSystemEntity.typeSync(resolved) !=
          FileSystemEntityType.notFound;
    },
    homeDirectory: probe.homeDirectory,
    pathIsSymlink: (raw) {
      final resolved = p.isAbsolute(raw) ? raw : p.join(vmDir, raw);
      // followLinks: false — the entity itself, not its target. A
      // symlink whose target is missing still reports as a link.
      return FileSystemEntity.typeSync(resolved, followLinks: false) ==
          FileSystemEntityType.link;
    },
  );
}
