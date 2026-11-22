import 'package:quickgui/core/errors/failure.dart';
import 'package:quickgui/core/result/result.dart';
import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';

/// Use case: structured state of a single VM.
class InspectVm {
  InspectVm(this._backend);
  final VirtualizationBackend _backend;

  Future<Result<VmInspection>> call(String vm) async {
    if (!await _backend.checkAvailability()) {
      return const Err(
        Failure('backend.unavailable', 'Virtualization backend not found'),
      );
    }
    return Ok(await _backend.inspectVirtualMachine(vm));
  }
}
