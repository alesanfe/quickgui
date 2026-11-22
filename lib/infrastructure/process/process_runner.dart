import 'dart:io';

/// Abstraction over external process execution so the backend can be
/// tested with fakes and so all quickemu invocations honour the Flatpak
/// sandbox escape.
abstract class ProcessRunner {
  /// [timeout] bounds the call: implementations that spawn real
  /// processes kill the child on expiry; fakes may ignore it.
  /// [environment] layers extra variables onto the child env —
  /// GUEST-06 passes secrets this way so they never land on argv
  /// (visible in `ps`) or on disk.
  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Duration? timeout,
    Map<String, String>? environment,
  });
  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  });
}

/// Decorates a [ProcessRunner] so every spawned process resolves
/// relative paths inside the working directory the app selected —
/// not the ambient process cwd, which is process-global and can be
/// deleted under us (QGUI-M-005). An explicit per-call
/// `workingDirectory` wins over the injected default.
class WorkingDirectoryRunner implements ProcessRunner {
  const WorkingDirectoryRunner(this._inner, this._workingDirectory);

  final ProcessRunner _inner;
  final String Function()? _workingDirectory;

  @override
  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Duration? timeout,
    Map<String, String>? environment,
  }) => _inner.run(
    executable,
    arguments,
    workingDirectory: workingDirectory ?? _workingDirectory?.call(),
    timeout: timeout,
    environment: environment,
  );

  @override
  Future<Process> start(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Map<String, String>? environment,
  }) => _inner.start(
    executable,
    arguments,
    workingDirectory: workingDirectory ?? _workingDirectory?.call(),
    environment: environment,
  );
}
