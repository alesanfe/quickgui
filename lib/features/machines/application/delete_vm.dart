import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/errors/failure.dart';
import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/result/result.dart';

import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/application/structured_action.dart';
import 'package:quickgui/features/machines/domain/vm_lock.dart';
import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';

/// Per-VM preference keys left behind when a VM is deleted — saved
/// SSH connect fields (ssh_connect_dialog) and the app-level lock
/// hash (VmLock). They key off the VM name, so a deleted VM would
/// orphan them in SharedPreferences forever.
Future<void> scrubVmPrefs(PreferencesRepository prefs, String vm) async {
  for (final key in [
    'sshUser_$vm',
    'sshTarget_$vm',
    'sshIdentity_$vm',
    VmLock.keyFor(vm),
  ]) {
    await prefs.remove(key);
  }
  // VM-keyed JSON maps — drop the entry so a deleted VM leaves no
  // tags/collections or guest schedules behind (a schedule would even
  // revive if a later VM reuses the name).
  for (final key in [prefVmTags, prefVmGuestSchedules]) {
    final raw = await prefs.getAs<String>(key);
    if (raw == null) continue;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map && decoded.containsKey(vm)) {
        decoded.remove(vm);
        await prefs.set(key, jsonEncode(decoded));
      }
    } catch (_) {
      // Corrupt pref JSON — leave it; the readers already guard it.
    }
  }
}

/// Rename counterpart of [scrubVmPrefs] — moves the per-VM state from
/// [oldVm] to [newVm] instead of dropping it, so a renamed VM keeps
/// its SSH fields, lock, tags/collections and guest schedules. An
/// existing entry under the new name wins (never overwritten).
Future<void> migrateVmPrefs(
  PreferencesRepository prefs,
  String oldVm,
  String newVm,
) async {
  for (final (oldKey, newKey) in [
    ('sshUser_$oldVm', 'sshUser_$newVm'),
    ('sshTarget_$oldVm', 'sshTarget_$newVm'),
    ('sshIdentity_$oldVm', 'sshIdentity_$newVm'),
    (VmLock.keyFor(oldVm), VmLock.keyFor(newVm)),
  ]) {
    final value = await prefs.get(newKey);
    if (value != null) {
      // Existing wins — but the source must still be consumed or the
      // old name keeps a stale value a future VM could inherit.
      await prefs.remove(oldKey);
      continue;
    }
    final old = await prefs.get(oldKey);
    if (old != null) {
      await prefs.set(newKey, old);
      await prefs.remove(oldKey);
    }
  }
  for (final key in [prefVmTags, prefVmGuestSchedules]) {
    final raw = await prefs.getAs<String>(key);
    if (raw == null) continue;
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map &&
          decoded.containsKey(oldVm) &&
          !decoded.containsKey(newVm)) {
        decoded[newVm] = decoded.remove(oldVm);
        await prefs.set(key, jsonEncode(decoded));
      } else if (decoded is Map && decoded.containsKey(oldVm)) {
        decoded.remove(oldVm);
        await prefs.set(key, jsonEncode(decoded));
      }
    } catch (_) {
      // Corrupt pref JSON — leave it; the readers already guard it.
    }
  }
}

/// Rename/move counterpart of [scrubVmSideFiles] — moves the side
/// files of [oldVm] from [oldConfPath]'s directory to the ones of
/// [newVm] under [newConfPath]'s directory (same dir for a pure
/// rename). Existing targets win; the source copy is left on a
/// failed rename rather than deleted.
void migrateVmSideFiles(
  String oldConfPath,
  String newConfPath,
  String oldVm,
  String newVm,
) {
  final oldDir = p.dirname(oldConfPath);
  final newDir = p.dirname(newConfPath);
  void tryMove(String src, String dst) {
    try {
      final s = File(src);
      if (s.existsSync() && !File(dst).existsSync()) s.renameSync(dst);
    } on FileSystemException {
      // Best-effort — a locked/foreign file stays where it was.
    }
  }

  tryMove(
    p.join(oldDir, '.ssh-askpass-$oldVm.sh'),
    p.join(newDir, '.ssh-askpass-$newVm.sh'),
  );
  final thumbs = Directory(p.join(oldDir, '.thumbnails'));
  if (thumbs.existsSync()) {
    final newThumbs = Directory(p.join(newDir, '.thumbnails'));
    try {
      newThumbs.createSync(recursive: true);
    } on FileSystemException {
      return; // target pool unreadable — leave the files in place.
    }
    for (final (oldBase, newBase) in [
      ('$oldVm.ppm', '$newVm.ppm'),
      ('$oldVm.metrics.jsonl', '$newVm.metrics.jsonl'),
      ('$oldVm.conf.metrics.jsonl', '$newVm.conf.metrics.jsonl'),
    ]) {
      tryMove(p.join(thumbs.path, oldBase), p.join(newThumbs.path, newBase));
    }
    for (final e in thumbs.listSync()) {
      if (e is! File) continue;
      final base = p.basename(e.path);
      if (base.startsWith('$oldVm.custom.')) {
        tryMove(
          e.path,
          p.join(newThumbs.path, '$newVm.custom.${base.split('.').last}'),
        );
      }
    }
  }
}

/// Quickgui-owned side files for [vm] that live in the pool dir,
/// outside the VM dir quickemu deletes — the `.ssh-askpass-<vm>.sh`
/// helper written per SSH connect plus everything under
/// `<confdir>/.thumbnails/` (`<vm>.ppm` frames, `<vm>.custom.<ext>`
/// user images, the `<vm>.metrics.jsonl` / `<vm>.conf.metrics.jsonl`
/// stat streams). They orphan on every delete unless scrubbed.
void scrubVmSideFiles(String confPath, String vm) {
  final confDir = p.dirname(confPath);
  final askpass = File(p.join(confDir, '.ssh-askpass-$vm.sh'));
  try {
    if (askpass.existsSync()) askpass.deleteSync();
  } on FileSystemException {
    // Best-effort — an already-gone or locked file must not fail the
    // delete that just succeeded.
  }
  final dir = Directory(p.join(confDir, '.thumbnails'));
  if (!dir.existsSync()) return;
  try {
    for (final e in dir.listSync()) {
      if (e is! File) continue;
      final base = p.basename(e.path);
      if (base == '$vm.ppm' ||
          base.startsWith('$vm.custom.') ||
          base == '$vm.metrics.jsonl' ||
          base == '$vm.conf.metrics.jsonl') {
        try {
          e.deleteSync();
        } on FileSystemException {
          // Best-effort — an already-gone or locked thumbnail must
          // not fail the delete that just succeeded.
        }
      }
    }
  } on FileSystemException {
    // .thumbnails vanished or unreadable — nothing to scrub.
  }
}

/// Result of `--delete-plan`: the files that would be removed plus the
/// `planId` the backend expects to verify the follow-up `--delete-vm`.
typedef DeletePlan = ({List<String> files, String? planId});

/// Use case: safe delete — the plan is shown BEFORE anything is removed.
class DeleteVm {
  DeleteVm(this._backend);
  final VirtualizationBackend _backend;

  Future<Result<DeletePlan>> plan(String vm) async {
    if (!await _backend.checkAvailability()) {
      return const Err(
        Failure('backend.unavailable', 'Virtualization backend not found'),
      );
    }
    try {
      final data = await _backend.runVmJson('delete-plan', [
        '--vm',
        '$vm.conf',
        '--delete-plan',
      ]);
      final files = data.raw['delete'] ?? data.raw['plan'] ?? data.raw['files'];
      if (files is List) {
        final planIdRaw = data.raw['planId'];
        return Ok((
          files: [for (final f in files) '$f'],
          planId: planIdRaw is String ? planIdRaw : null,
        ));
      }
      return const Err(
        Failure('vm.delete_plan_failed', 'Unexpected delete-plan payload'),
      );
    } on AppFailure catch (e) {
      return Err(Failure('vm.delete_plan_failed', e.userMessage));
    }
  }

  Future<Result<void>> call(
    String vm, {
    bool diskOnly = false,
    String? planId,
  }) async {
    if (!await _backend.checkAvailability()) {
      return const Err(
        Failure('backend.unavailable', 'Virtualization backend not found'),
      );
    }
    final args = [
      '--vm',
      '$vm.conf',
      if (diskOnly) '--delete-disk' else '--delete-vm',
      // A planId from --delete-plan makes the backend verify the file
      // set has not changed since the plan was shown to the user.
      if (planId != null && planId.isNotEmpty) ...['--plan-id', planId],
    ];
    try {
      final r = await runVmAction(
        _backend,
        diskOnly ? 'delete-disk' : 'delete-vm',
        args,
      );
      if (r.exitCode != 0) {
        return Err(
          Failure('vm.delete_failed', '${r.stderr}${r.stdout}'.trim()),
        );
      }
      return const Ok(null);
    } on AppFailure catch (e) {
      return Err(Failure('vm.delete_failed', e.userMessage));
    }
  }
}
