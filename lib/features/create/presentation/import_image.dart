import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:gettext_i18n/gettext_i18n.dart';
import 'package:path/path.dart' as p;

import 'package:quickgui/features/create/application/conversion_slots.dart';
import 'package:quickgui/features/settings/providers/ui_preferences_providers.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/create/domain/os_detect.dart';
import 'package:quickgui/features/create/domain/ovf_descriptor.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/application/structured_action.dart';
import 'package:quickgui/features/machines/domain/forms/vm_inputs.dart';
import 'package:quickgui/features/machines/domain/library_pool.dart';
import 'package:quickgui/features/machines/presentation/shared/vm_input_messages.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/shared/dialogs/validated_text_dialog.dart';
import 'package:quickgui/shared/models/operation_state.dart';

/// Extensions imported directly (used as the VM image as-is).
const passthroughExtensions = {'iso', 'img', 'qcow2'};

/// Extensions converted to qcow2 with qemu-img before import.
const convertibleExtensions = {'vdi', 'vmdk', 'vhdx', 'raw'};

/// Appliance archives handled by the backend OVA importer (STO-12).
const applianceExtensions = {'ova'};

/// Picks a disk image and runs the import flow (shared by Create and
/// the wizard's "import" origin).
Future<void> importImageWithPicker(BuildContext context, WidgetRef ref) async {
  final List<PlatformFile> files;
  try {
    files = await FilePicker.pickFiles(
      dialogTitle: context.t('Select a disk image to import'),
      type: FileType.custom,
      allowedExtensions: [
        ...passthroughExtensions,
        ...convertibleExtensions,
        ...applianceExtensions,
      ],
    );
  } catch (_) {
    return;
  }
  final imagePath = files.isNotEmpty ? files.single.path : null;
  if (imagePath == null || imagePath.isEmpty || !context.mounted) {
    return;
  }
  await importImageFile(context, ref, imagePath);
}

/// Imports [imagePath]: asks for a VM name, converts to qcow2 when the
/// format needs it, then creates the VM via `quickget --create-config`.
/// All long work is tracked in the activity centre.
Future<void> importImageFile(
  BuildContext context,
  WidgetRef ref,
  String imagePath,
) async {
  if (!context.mounted) return;
  final ext = p.extension(imagePath).replaceAll('.', '').toLowerCase();
  // STO-12: .ova appliances take the backend path — the archive's own
  // OVF decides the VM name and hardware, the user only confirms.
  if (applianceExtensions.contains(ext)) {
    await importOvaFile(context, ref, imagePath);
    return;
  }
  final convertible =
      !passthroughExtensions.contains(ext) &&
      convertibleExtensions.contains(ext);

  final vmName = await showValidatedTextDialog<VmNameError>(
    context: context,
    title: context.t('Import a disk image'),
    label: context.t('Virtual machine name'),
    confirmLabel: context.t('Import'),
    initialValue: p.basenameWithoutExtension(imagePath),
    dirty: VmNameInput.dirty,
    message: (context, e) => context.vmNameError(e),
    description: Text(
      convertible
          ? context.t(
              'The image will be converted to qcow2, then moved into a new virtual machine folder inside the working directory.',
            )
          : context.t(
              'The file will be moved into a new virtual machine folder inside the working directory.',
            ),
    ),
  );
  if (vmName == null || vmName.isEmpty || !context.mounted) return;

  // STO-04: pick the target pool when more than one is registered —
  // quickget writes the generated .conf into its spawn cwd.
  List<LibraryPool> pools;
  try {
    pools = await ref.read(libraryPoolsProvider.future);
  } catch (_) {
    pools = const []; // pool scan failed — fall back to the working dir.
  }
  if (!context.mounted) return;
  final targetDir = await _pickImportPool(
    context,
    pools,
    ref.read(workingDirectoryProvider),
  );
  if (targetDir == null || !context.mounted) return;

  var effectivePath = imagePath;
  if (convertible) {
    // qemu-img conversion is tracked in the activity centre: it can
    // take minutes for large images.
    final output = p.join(targetDir, '$vmName.qcow2');
    final op = ref
        .read(activityProvider.notifier)
        .start(OperationKind.convert, vmName);
    ProcResult conv;
    try {
      // QGUI-P1-065: conversions admit through the shared semaphore —
      // simultaneous qemu-img runs thrash the disk both compete for.
      await ref.read(uiPreferencesProvider.notifier).ensureLoaded();
      final cap = ref.read(uiPreferencesProvider).maxConcurrentConversions;
      conv = await ref.read(conversionSlotsProvider).run(cap, () {
        // Admitted — the operation leaves the queued state now.
        ref
            .read(activityProvider.notifier)
            .update(op, const OperationState.running());
        return ref.read(backendProvider).convertDiskImage(imagePath, output);
      });
    } catch (e) {
      conv = ProcResult(1, '', '$e');
    }
    if (!context.mounted) return;
    ref
        .read(activityProvider.notifier)
        .update(
          op,
          conv.exitCode == 0
              ? const OperationState.succeeded(null)
              : OperationState.failed(
                  code: 'convert.exit_${conv.exitCode}',
                  message: '${conv.stdout}${conv.stderr}'.trim(),
                ),
        );
    if (conv.exitCode != 0) {
      // qemu-img leaves its partial output behind on failure — a
      // corrupt qcow2 at the pool root that looks like a VM disk
      // outside any machine and only ever wastes space. Best-effort:
      // a deletion failure must not shadow the real error.
      try {
        final partial = File(output);
        if (partial.existsSync()) partial.deleteSync();
      } catch (_) {}
      if (!context.mounted) return;
      _showImportResult(context, conv.exitCode, conv.stdout, conv.stderr);
      return;
    }
    effectivePath = output;
  }

  final op = ref
      .read(activityProvider.notifier)
      .start(OperationKind.import, vmName);
  ProcResult proc;
  try {
    proc = await ref.read(backendProvider).runQuickget([
      '--create-config',
      vmName,
      effectivePath,
    ], workingDirectory: targetDir);
  } catch (e) {
    proc = ProcResult(1, '', '$e');
  }
  if (!context.mounted) return;
  // ONB-03: when the generated conf lacks guest_os, guess it from the
  // image filename so settings/hardware profiles apply on first boot.
  if (proc.exitCode == 0) {
    try {
      final confPath = p.join(targetDir, '$vmName.conf');
      final store = ref.read(vmConfigStoreProvider);
      final existing = store.read(confPath, 'guest_os');
      if (existing == null || existing.isEmpty) {
        final guess = guessGuestOs(p.basename(imagePath));
        if (guess != null) store.write(confPath, 'guest_os', guess);
      }
    } catch (_) {
      // A failed guest_os guess must not fail a completed import.
    }
  }
  ref
      .read(activityProvider.notifier)
      .update(
        op,
        proc.exitCode == 0
            ? const OperationState.succeeded(null)
            : OperationState.failed(
                code: 'import.exit_${proc.exitCode}',
                message: '${proc.stdout}${proc.stderr}'.trim(),
              ),
      );
  _showImportResult(context, proc.exitCode, proc.stdout, proc.stderr);
}

/// Pool chooser for imports — skipped entirely with a single pool so
/// the dialog chain stays as short as before STO-04.
Future<String?> _pickImportPool(
  BuildContext context,
  List<LibraryPool> pools,
  String fallback,
) {
  if (pools.isEmpty) return Future.value(fallback);
  if (pools.length == 1) return Future.value(pools.first.path);
  return showDialog<String>(
    context: context,
    builder: (context) => SimpleDialog(
      title: Text(context.t('Import into pool')),
      children: [
        for (final pool in pools)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, pool.path),
            child: Row(
              children: [
                Icon(
                  pool.primary ? Icons.star_outline : Icons.folder_outlined,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${pool.name} — ${pool.path}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

/// STO-12: `.ova` import — previews the OVF descriptor (name, cpu,
/// ram, network, unsupported elements), asks for confirmation and a
/// target pool, then runs `quickemu --ova-import <file> --into <pool>`.
/// The backend extracts the tar, verifies the manifest when present
/// and converts the packaged disk to qcow2.
Future<void> importOvaFile(
  BuildContext context,
  WidgetRef ref,
  String ovaPath,
) async {
  // Read just the .ovf member for the preview — streaming the first
  // tar member out avoids extracting the multi-GB disk up front.
  final ovf = await readOvaDescriptor(ovaPath);
  if (!context.mounted) return;
  if (ovf == null) {
    _showImportResult(context, 1, '', 'No OVF descriptor found in $ovaPath');
    return;
  }
  await confirmOvaImport(context, ref, ovaPath, ovf);
}

/// OVA import steps after the descriptor is known: preview dialog,
/// pool choice, backend call. Split from [importOvaFile] so tests can
/// drive the flow with a parsed descriptor (no real `tar` needed).
Future<void> confirmOvaImport(
  BuildContext context,
  WidgetRef ref,
  String ovaPath,
  OvfDescriptor ovf,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(context.t('Import appliance')),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            ovf.name.isNotEmpty
                ? ovf.name
                : p.basenameWithoutExtension(ovaPath),
            style: const TextStyle(fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 8),
          if (ovf.cpuCount != null)
            Text(context.t('CPUs: {0}', args: ['${ovf.cpuCount}'])),
          if (ovf.memoryMb != null)
            Text(context.t('Memory: {0} MiB', args: ['${ovf.memoryMb}'])),
          Text(
            ovf.networkMode == 'bridged'
                ? context.t('Network: bridged')
                : context.t('Network: NAT'),
          ),
          if (ovf.unsupported.isNotEmpty) ...[
            const SizedBox(height: 8),
            Text(
              context.t(
                'Unsupported elements will be skipped: {0}',
                args: [ovf.unsupported.join(', ')],
              ),
              style: TextStyle(
                color: Theme.of(context).colorScheme.error,
                fontSize: 12,
              ),
            ),
          ],
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.t('Cancel')),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: Text(context.t('Import')),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;

  List<LibraryPool> pools;
  try {
    pools = await ref.read(libraryPoolsProvider.future);
  } catch (_) {
    pools = const [];
  }
  if (!context.mounted) return;
  final targetDir = await _pickImportPool(
    context,
    pools,
    ref.read(workingDirectoryProvider),
  );
  if (targetDir == null || !context.mounted) return;

  final name = ovf.name.isNotEmpty
      ? ovf.name
      : p.basenameWithoutExtension(ovaPath);
  final op = ref
      .read(activityProvider.notifier)
      .start(OperationKind.import, name);
  // ova-import has no legacy fallback (LegacyPolicy) — runVmAction
  // keeps the same structured-only path while projecting the
  // envelope's output into stdout and converting typed failures into
  // a ProcResult instead of an uncaught AppFailure.
  ProcResult proc;
  try {
    proc = await runVmAction(ref.read(backendProvider), 'ova-import', [
      '--ova-import',
      ovaPath,
      '--into',
      targetDir,
    ]);
  } catch (e) {
    proc = ProcResult(1, '', '$e');
  }
  if (!context.mounted) return;
  ref
      .read(activityProvider.notifier)
      .update(
        op,
        proc.exitCode == 0
            ? const OperationState.succeeded(null)
            : OperationState.failed(
                code: 'ova-import.exit_${proc.exitCode}',
                message: '${proc.stdout}${proc.stderr}'.trim(),
              ),
      );
  _showImportResult(context, proc.exitCode, proc.stdout, proc.stderr);
}

/// Streams the OVF member out of the OVA tar without extracting the
/// disk — `tar -xOf` reads the first matching member to stdout.
Future<OvfDescriptor?> readOvaDescriptor(String ovaPath) async {
  try {
    final r = await runHost('tar', ['-xOf', ovaPath, '--wildcards', '*.ovf']);
    if (r.exitCode != 0 || (r.stdout as String).trim().isEmpty) return null;
    final d = OvfDescriptor.parse(r.stdout as String);
    return d.name.isEmpty && d.diskRefs.isEmpty ? null : d;
  } catch (_) {
    // Spawn failure or malformed OVF XML — "no descriptor" either way.
    return null;
  }
}

void _showImportResult(
  BuildContext context,
  int exitCode,
  dynamic stdout,
  dynamic stderr,
) {
  final output = '$stdout$stderr'.trim();
  showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        exitCode == 0
            ? context.t('Virtual machine imported')
            : context.t('Error'),
      ),
      content: SizedBox(
        width: double.maxFinite,
        child: SingleChildScrollView(
          child: SelectableText(
            output.isEmpty ? '$exitCode' : output,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 12),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(context.t('OK')),
        ),
      ],
    ),
  );
}
