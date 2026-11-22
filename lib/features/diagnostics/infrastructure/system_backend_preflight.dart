import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:quickgui/features/diagnostics/application/ports/backend_preflight.dart';
import 'package:quickgui/features/diagnostics/application/ports/host_probe.dart';
import 'package:quickgui/features/diagnostics/domain/backend_preflight.dart';
import 'package:quickgui/features/diagnostics/domain/preflight_catalog.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';

/// Signature of a host command runner (`exe`, `args`) -> result.
typedef PreflightRun = Future<ProcessResult> Function(
  String exe,
  List<String> args,
);

/// Real backend preflight. Resolves binaries through PATH **and** the
/// macOS Homebrew prefixes (`/opt/homebrew/bin` Apple Silicon,
/// `/usr/local/bin` Intel) because Finder-launched apps get a minimal
/// PATH — a tool installed via brew but not on PATH is reported as
/// "degraded / found at …", not "missing".
class SystemBackendPreflight implements BackendPreflightProbe {
  SystemBackendPreflight(
    this._host, {
    PreflightRun? run,
    bool? isLinux,
    bool? isMacOS,
    bool Function(String path)? pathExists,
  }) : _run = run ?? runHost,
       _isLinux = isLinux ?? Platform.isLinux,
       _isMacOS = isMacOS ?? Platform.isMacOS,
       _pathExists = pathExists ?? ((path) => File(path).existsSync());

  final HostProbe _host;
  final PreflightRun _run;
  final bool _isLinux;
  final bool _isMacOS;
  final bool Function(String path) _pathExists;

  /// Homebrew prefixes probed on macOS, in priority order.
  static const macosBrewPrefixes = ['/opt/homebrew/bin', '/usr/local/bin'];

  @override
  Future<BackendPreflight> run() async {
    final pm = await _detectPlatform();
    final items = <PreflightItem>[
      await _backendItem(pm),
      await _toolItem('quickget', pm, required: true),
      await _toolItem('qemu-img', pm, required: true),
      await _toolItem('qemu-system-x86_64', pm, required: false),
      await _toolItem('swtpm', pm, required: false),
      await _kvmItem(),
      if (_isLinux) await _gtkItem(pm),
    ];
    return BackendPreflight(items);
  }

  Future<PreflightPlatform> _detectPlatform() async {
    Future<bool> has(String tool) async =>
        (await _run('which', [tool])).exitCode == 0;
    return detectPreflightPlatform(
      isLinux: _isLinux,
      isMacOS: _isMacOS,
      hasApt: await has('apt-get'),
      hasDnf: await has('dnf'),
      hasPacman: await has('pacman'),
      hasZypper: await has('zypper'),
      hasNix: await has('nix'),
    );
  }

  /// Where [name] resolves: PATH first, then (macOS) the Homebrew
  /// prefixes. Returns the absolute path or null.
  Future<String?> _resolveBinary(String name) async {
    final which = await _run('which', [name]);
    if (which.exitCode == 0) {
      final out = '${which.stdout}'.trim();
      if (out.isNotEmpty) return out.split('\n').first;
    }
    if (_isMacOS) {
      for (final dir in macosBrewPrefixes) {
        final candidate = '$dir/$name';
        if (_pathExists(candidate)) return candidate;
      }
    }
    return null;
  }

  Future<PreflightItem> _backendItem(PreflightPlatform pm) async {
    final quickemu = await _resolveBinary('quickemu');
    final quickget = await _resolveBinary('quickget');
    final both = quickemu != null && quickget != null;
    // Found on disk but not on PATH → degraded (PATH problem, fixable).
    final onPath =
        (await _run('which', ['quickemu'])).exitCode == 0 &&
        (await _run('which', ['quickget'])).exitCode == 0;
    final status = both
        ? (onPath ? PreflightStatus.ok : PreflightStatus.degraded)
        : PreflightStatus.missing;
    final found = [?quickemu, ?quickget];
    return PreflightItem(
      id: 'backend',
      title: 'quickemu / quickget',
      status: status,
      severity: PreflightSeverity.required,
      detail: both
          ? (onPath ? null : 'found at ${found.join(', ')} — not on PATH')
          : null,
      foundAt: both && !onPath ? found.join(', ') : null,
      remediation: status == PreflightStatus.ok
          ? const []
          : backendRemediation(pm),
    );
  }

  Future<PreflightItem> _toolItem(
    String id,
    PreflightPlatform pm, {
    required bool required,
  }) async {
    final path = await _resolveBinary(id);
    final onPath = (await _run('which', [id])).exitCode == 0;
    final status = path == null
        ? PreflightStatus.missing
        : (onPath ? PreflightStatus.ok : PreflightStatus.degraded);
    final severity = required
        ? PreflightSeverity.required
        : PreflightSeverity.recommended;
    return PreflightItem(
      id: id,
      title: id,
      status: status,
      severity: severity,
      detail: path != null && !onPath ? 'found at $path — not on PATH' : null,
      foundAt: path != null && !onPath ? path : null,
      remediation: status == PreflightStatus.ok
          ? const []
          : remediationForTool(id, pm),
    );
  }

  Future<PreflightItem> _kvmItem() async {
    final ok = await _host.hasKvm();
    return PreflightItem(
      id: 'kvm',
      title: 'KVM',
      status: ok ? PreflightStatus.ok : PreflightStatus.missing,
      severity: PreflightSeverity.recommended,
      detail: ok ? null : 'no /dev/kvm — guests fall back to slow emulation',
      remediation: ok ? const [] : kvmRemediation(),
    );
  }

  Future<PreflightItem> _gtkItem(PreflightPlatform pm) async {
    // Probe a representative GTK3 runtime lib. Names differ per distro;
    // check the most common soname locations.
    const candidates = [
      '/usr/lib/x86_64-linux-gnu/libgtk-3.so.0',
      '/usr/lib64/libgtk-3.so.0',
      '/usr/lib/libgtk-3.so.0',
    ];
    final found = candidates.any(_pathExists);
    // Fall back to pkg-config when present.
    final viaPkg =
        !found &&
        (await _run('pkg-config', ['--exists', 'gtk+-3.0'])).exitCode == 0;
    final ok = found || viaPkg;
    return PreflightItem(
      id: 'gtk3',
      title: 'GTK 3 runtime',
      status: ok ? PreflightStatus.ok : PreflightStatus.missing,
      severity: PreflightSeverity.required,
      detail: ok
          ? null
          : 'Quickgui is a GTK3 app — the runtime must be present',
      remediation: ok ? const [] : gtkRemediation(pm),
    );
  }
}

/// Convenience: basename of a resolved path for display.
String preflightBinaryName(String? path) =>
    path == null ? '' : p.basename(path);
