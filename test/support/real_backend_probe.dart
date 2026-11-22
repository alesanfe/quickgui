import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:quickgui/infrastructure/process/process_runner.dart';
import 'package:quickgui/infrastructure/process/system_process_runner.dart';

import 'skip_reasons.dart';

/// Dev-tree bin dir relative to the package root — the sibling
/// quickemu checkout's built tools (`go run ./tools/dev build` there).
/// When present it is the newest backend code and the preferred
/// target for the real-backend suites.
const _devBin = '../quickemu/bin';

/// Absolute form of [_devBin] — `Process.run` resolves a relative
/// executable against `workingDirectory` when one is passed, so the
/// tests (which chdir into tmp fixtures) must hand out absolute paths.
final String _devBinAbs = p.normalize(p.join(Directory.current.path, _devBin));

String? _cachedExe;
String? _cachedVersion;
List<String> _cachedRejections = const [];
bool _probed = false;

/// Outcome of probing one candidate executable — distinguishes the
/// failure classes QGU-031 requires the skip reason to explain:
/// the binary could not run at all (discovery/exec failure), it ran
/// but does not speak the v1 contract (version failure), or it is a
/// usable backend.
class BackendProbeResult {
  const BackendProbeResult._(this.ok, this.version, this.detail);

  /// A v1 backend answered `--capabilities`.
  const BackendProbeResult.ok(String? version) : this._(true, version, '');

  /// The binary ran but is not a usable v1 backend.
  const BackendProbeResult.incompatible(String detail)
    : this._(false, null, detail);

  final bool ok;

  /// Backend version (`meta.quickemuVersion` / `data.applicationVersion`)
  /// when [ok]; `null` otherwise.
  final String? version;

  /// Why the probe failed — empty when [ok].
  final String detail;
}

/// Probe [exe] with `--capabilities --format json`.
///
/// A candidate is usable only when it exits cleanly, emits a parseable
/// v1 envelope with `success: true`, a `capabilities` payload and the
/// expected command — anything else is classified with a reason.
BackendProbeResult probeBackendExe(String exe) {
  final ProcessResult r;
  try {
    r = Process.runSync(
      exe,
      ['--capabilities', '--format', 'json'],
      stdoutEncoding: utf8,
      stderrEncoding: utf8,
    );
  } on ProcessException catch (e) {
    return BackendProbeResult.incompatible('cannot execute: ${e.message}');
  }
  if (r.exitCode != 0) {
    final err = (r.stderr as String? ?? '').trim();
    return BackendProbeResult.incompatible(
      'exit ${r.exitCode}${err.isEmpty ? '' : ': $err'}',
    );
  }
  final Object? env;
  try {
    env = jsonDecode(r.stdout as String);
  } catch (_) {
    return const BackendProbeResult.incompatible('no v1 envelope');
  }
  if (env is! Map || env['schemaVersion'] != 1) {
    return const BackendProbeResult.incompatible('not a v1 envelope');
  }
  if (env['success'] != true || env['command'] != 'capabilities') {
    return const BackendProbeResult.incompatible('envelope rejected');
  }
  final data = env['data'];
  if (data is! Map || data['capabilities'] is! Map) {
    return const BackendProbeResult.incompatible('no capabilities payload');
  }
  final meta = env['meta'];
  final version = meta is Map
      ? meta['quickemuVersion'] as String?
      : data['applicationVersion'] as String?;
  return BackendProbeResult.ok(version);
}

/// One backend candidate with the label used in diagnostics.
typedef BackendCandidate = ({String source, String exe});

/// A backend that passed the probe.
class ResolvedBackend {
  const ResolvedBackend(this.exe, this.source, this.version);

  final String exe;
  final String source;
  final String? version;

  @override
  String toString() =>
      '$source:$exe'
      '${version == null ? '' : ' ($version)'}';
}

/// Walk [candidates] in order and return the first that probes `ok`,
/// plus the rejection reasons of every candidate that failed — so the
/// caller can explain exactly why no backend was usable.
({ResolvedBackend? backend, List<String> rejections}) resolveBackend(
  List<BackendCandidate> candidates,
  BackendProbeResult Function(String exe) probe,
) {
  final rejections = <String>[];
  for (final c in candidates) {
    final r = probe(c.exe);
    if (r.ok) {
      return (
        backend: ResolvedBackend(c.exe, c.source, r.version),
        rejections: rejections,
      );
    }
    rejections.add('${c.source} (${c.exe}): ${r.detail}');
  }
  return (backend: null, rejections: rejections);
}

/// The ordered backend candidates for this host: the sibling dev-tree
/// build first (newest code), then `quickemu` on PATH.
List<BackendCandidate> backendCandidates() {
  final candidates = <BackendCandidate>[];
  final devExe = p.join(_devBinAbs, 'quickemu');
  if (File(devExe).existsSync()) {
    candidates.add((source: 'dev-tree', exe: devExe));
  }
  candidates.add((source: 'PATH', exe: 'quickemu'));
  return candidates;
}

/// The quickemu executable the integration tests should drive — see
/// [backendCandidates] for precedence. Probing the contract (not just
/// presence) keeps a pre-Go bash install from running every envelope
/// assertion and failing.
String? quickemuExeForTests() {
  if (!_probed) {
    _probed = true;
    final resolved = resolveBackend(backendCandidates(), probeBackendExe);
    _cachedRejections = resolved.rejections;
    if (resolved.backend != null) {
      _cachedExe = resolved.backend!.exe;
      _cachedVersion = resolved.backend!.version;
    }
  }
  return _cachedExe;
}

/// Version of the resolved backend, when known.
String? quickemuBackendVersion() => _cachedVersion;

/// Skip reason for real-backend tests — `null` when
/// [quickemuExeForTests] resolves a v1 backend.
///
/// The reason carries the canonical `[backend]` tag (QGU-043) and the
/// per-candidate rejection detail, so a runner that lost its quickemu
/// install explains whether the problem was discovery (nothing
/// found/runnable), version (an old or foreign binary answered) or
/// execution (probe crashed). Under `QUICKGUI_STRICT_SKIPS=1` this
/// returns `null` even with no backend: the tests then run and fail,
/// so the suite goes red instead of silently skipping.
String? quickemuIntegrationSkip() {
  if (strictSkips) return null;
  if (quickemuExeForTests() != null) return null;
  final why = _cachedRejections.isEmpty
      ? 'no quickemu candidate found'
      : _cachedRejections.join('; ');
  return skipReason(
    SkipKind.backend,
    'no v1-contract quickemu found ($why) — build the sibling '
    'checkout (cd ../quickemu && go run ./tools/dev build) or '
    'install the Go release',
  );
}

/// Clears the probe cache — test-only hook so suites can simulate a
/// different backend environment between cases.
void resetQuickemuProbeCache() {
  _cachedExe = null;
  _cachedVersion = null;
  _cachedRejections = const [];
  _probed = false;
}

/// [ProcessRunner] that resolves bare tool names (`quickemu`,
/// `quickget`, `quickreport`…) inside the dev-tree bin dir when the
/// file exists there, so `QuickemuBackend`'s internal calls hit the
/// same build the tests drive directly. Anything else delegates
/// unchanged.
class DevTreeProcessRunner implements ProcessRunner {
  const DevTreeProcessRunner(this._inner, this._binDir);

  final ProcessRunner _inner;
  final String _binDir;

  String _map(String exe) {
    if (exe.contains('/')) return exe;
    final candidate = p.join(_binDir, exe);
    return File(candidate).existsSync() ? candidate : exe;
  }

  @override
  Future<ProcessResult> run(
    String executable,
    List<String> arguments, {
    String? workingDirectory,
    Duration? timeout,
    Map<String, String>? environment,
  }) => _inner.run(
    _map(executable),
    arguments,
    workingDirectory: workingDirectory,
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
    _map(executable),
    arguments,
    workingDirectory: workingDirectory,
    environment: environment,
  );
}

/// The [ProcessRunner] backend instances should use in integration
/// tests: dev-tree mapping when the resolved exe lives in
/// `../quickemu/bin`, plain [SystemProcessRunner] when the PATH
/// binary is the target.
ProcessRunner quickemuTestRunner() {
  final exe = quickemuExeForTests();
  if (exe != null && exe.startsWith('$_devBinAbs/')) {
    return DevTreeProcessRunner(SystemProcessRunner(), _devBinAbs);
  }
  return SystemProcessRunner();
}
