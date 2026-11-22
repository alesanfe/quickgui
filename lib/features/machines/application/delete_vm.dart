import 'package:quickgui/core/errors/app_failure.dart';
import 'package:quickgui/core/errors/failure.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/application/structured_action.dart';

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
        return Ok((
          files: [for (final f in files) '$f'],
          planId: data.raw['planId'] as String?,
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
