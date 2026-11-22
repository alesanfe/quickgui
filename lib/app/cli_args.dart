import 'package:quickgui/app/build_info.dart';

/// Outcome of an early CLI path (`--help`, `--version`): the process
/// must print [stdout]/[stderr] and exit with [exitCode] WITHOUT
/// bootstrapping Flutter, providers, the backend or a window.
final class CliEarlyExit {
  const CliEarlyExit({
    required this.exitCode,
    this.stdout = '',
    this.stderr = '',
  });

  /// 0 = help/version answered; 2 = unknown argument or bad usage;
  /// 1 = unexpected internal error (reserved, currently unused).
  final int exitCode;
  final String stdout;
  final String stderr;
}

const String _usage =
    'Quickgui — Quickemu/Quickget desktop manager\n'
    '\n'
    'Usage: quickgui [options]\n'
    '\n'
    'Options:\n'
    '  -h, --help      Show this help and exit\n'
    '  -V, --version   Show version and exit\n'
    '\n'
    'With no options, launches the graphical application.\n';

/// Handles arguments that must be answered before the GUI boots.
/// Returns `null` when [args] carries no early-exit flag — the caller
/// then proceeds to `bootstrap()`. Pure Dart: no Flutter, no I/O
/// beyond the returned strings, so it is fully unit-testable and
/// guaranteed to stay under the REL-001 latency budget.
CliEarlyExit? handleCliArgs(List<String> args) {
  var sawHelp = false;
  var sawVersion = false;
  for (final arg in args) {
    switch (arg) {
      case '-h' || '--help':
        sawHelp = true;
      case '-V' || '--version':
        sawVersion = true;
      default:
        // Strict contract: anything else is a usage error — a typo'd
        // flag must not silently launch a window the caller didn't
        // ask for (and must never hang like the old build did).
        return CliEarlyExit(
          exitCode: 2,
          stderr: 'quickgui: unknown argument "$arg"\n\n$_usage',
        );
    }
  }
  if (sawHelp) {
    return const CliEarlyExit(exitCode: 0, stdout: _usage);
  }
  if (sawVersion) {
    const channel = BuildInfo.channel == 'dev' ? '' : ' (${BuildInfo.channel})';
    return const CliEarlyExit(
      exitCode: 0,
      stdout:
          'Quickgui ${BuildInfo.version} '
          '(build ${BuildInfo.buildNumber})$channel\n',
    );
  }
  return null;
}
