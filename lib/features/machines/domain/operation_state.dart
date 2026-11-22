import 'package:freezed_annotation/freezed_annotation.dart';

part 'operation_state.freezed.dart';

/// Explicit state machine for long-running VM operations (plan section 2.3).
/// Replaces ad-hoc boolean combinations (isRunning/isLoading/hasError...).
@freezed
sealed class OperationState<T> with _$OperationState<T> {
  const factory OperationState.idle() = OpIdle<T>;
  const factory OperationState.validating() = OpValidating<T>;
  const factory OperationState.waitingForConfirmation() = OpWaiting<T>;
  const factory OperationState.running({double? progress}) = OpRunning<T>;
  const factory OperationState.cancelling() = OpCancelling<T>;
  const factory OperationState.cancelled() = OpCancelled<T>;
  const factory OperationState.succeeded(T value) = OpSucceeded<T>;
  const factory OperationState.failed(String code, String message) =
      OpFailed<T>;
}
