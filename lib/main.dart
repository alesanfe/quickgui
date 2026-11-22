import 'dart:io';

import 'package:quickgui/app/bootstrap/app_bootstrap.dart';
import 'package:quickgui/app/cli_args.dart';

/// [args] is optional so test entry points (`app.main()`) keep working;
/// the Flutter engine passes process arguments when it invokes main.
Future<void> main([List<String> args = const []]) async {
  // REL-001: --help/--version/usage errors exit before Flutter,
  // providers, backend probing or any window exist. The handler is
  // pure Dart — sub-500ms by construction, no residual processes.
  final early = handleCliArgs(args);
  if (early != null) {
    if (early.stdout.isNotEmpty) {
      stdout.write(early.stdout);
      await stdout.flush();
    }
    if (early.stderr.isNotEmpty) {
      stderr.write(early.stderr);
      await stderr.flush();
    }
    exit(early.exitCode);
  }
  await bootstrap();
}
