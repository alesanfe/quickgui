part of 'quickemu_backend.dart';

/// Launch/side-tool ops: export & image verify, pid-aware kill, SPICE
/// viewer, SSH connection helpers, terminal-hosted tool launches and
/// disk-image conversion. Includes the untrusted-content validators
/// (.pid, .ports, user/host interpolation) these paths depend on.
mixin _BackendLaunchOps {
  StructuredQuickemu get _structured;
  QuickemuProcess get _process;
  ProcessRunner get _runner;
  String Function()? get _wd;

  /// Export via the v1 envelope (`vm.export`) — typed failures reach
  /// callers as stderr-shaped ProcessResult to keep the signature.
  Future<ProcResult> exportVm(String vmName) async {
    final args = ['--vm', '$vmName.conf', '--export', '$vmName.tar.gz'];
    try {
      final response = await _structured.run('export', args);
      return ProcResult(0, '${response.dataMap ?? ''}', '');
    } on AppFailure catch (e) {
      return ProcResult(1, '', e.userMessage);
    }
  }

  Future<ProcResult> verifyImage(String isoPath) =>
      _proc(_process.chunkcheck(isoPath));

  Future<ProcResult> killVmProcess(String vmName, {String? confPath}) {
    // Kill by pid from <vm>/<vm>.pid — `killall <name>` matches by process
    // name and can hit unrelated processes. The pidfile lives next to the
    // conf, which may sit in an extra library pool (STO-04).
    final wd = _wd?.call() ?? Directory.current.path;
    final confDir = confPath == null ? null : p.dirname(confPath);
    final vmDir = confDir == null || confDir == '.'
        ? p.join(wd, vmName)
        : p.isAbsolute(confDir)
        ? p.join(confDir, vmName)
        : p.join(wd, confDir, vmName);
    final pidFile = File(p.join(vmDir, '$vmName.pid'));
    if (pidFile.existsSync()) {
      // existsSync passes for an unreadable file (chmod 000) —
      // readAsStringSync throws PathAccessException. Same contract as
      // a malformed pidfile: no pid reaches kill argv, fall through
      // to the name-based recovery instead of propagating.
      int? pid;
      try {
        pid = _safePid(pidFile.readAsStringSync().trim());
      } on FileSystemException {
        pid = null;
      }
      if (pid != null) {
        if (!_pidLooksLikeVm(pid, vmName)) {
          return Future.value(
            const ProcResult(1, '', 'pid does not belong to this VM'),
          );
        }
        return _proc(_runner.run('kill', ['-9', '$pid']));
      }
      // Malformed pidfile (torn write or hostile content): the pid
      // never reaches kill argv — fall through to the name-based
      // recovery path instead.
    }
    // killall treats a leading-dash name as an option — spaces are
    // fine (single argv element), an option-looking name is not.
    if (vmName.isEmpty || vmName.startsWith('-')) {
      return Future.value(const ProcResult(1, '', 'invalid vm name'));
    }
    return _proc(_runner.run('killall', [vmName]));
  }

  Future<ProcResult> openVmFolder(String vmName) =>
      _proc(_runner.run(Platform.isMacOS ? 'open' : 'xdg-open', [vmName]));

  Future<ProcResult> launchSpiceViewer(
    String spicePort, {
    String viewer = 'spicy',
    bool fullscreen = false,
  }) {
    // .ports files are external content and may carry padding —
    // int.tryParse tolerates whitespace AND '+'/'-' signs, so a raw
    // parse would leak ' 5930 ' or '+5930' into the spice:// URI.
    final port = spicePort.trim();
    if (!{'spicy', 'remote-viewer'}.contains(viewer) ||
        !_validPort(port) ||
        int.parse(port) < 1) {
      return Future.value(
        const ProcResult(2, '', 'Invalid viewer or SPICE port'),
      );
    }
    return viewer == 'remote-viewer'
        ? _proc(
            _runner.run(viewer, [
              if (fullscreen) '--full-screen',
              'spice://127.0.0.1:$port',
            ]),
          )
        : _proc(
            _runner.run(viewer, [
              '-h',
              '127.0.0.1',
              '-p',
              port,
              if (fullscreen) '--full-screen',
            ]),
          );
  }

  Future<ProcResult> forgetSshHostKey(String sshPort) {
    if (!_validPort(sshPort)) {
      return Future.value(const ProcResult(1, '', 'invalid ssh port'));
    }
    return _proc(_runner.run('ssh-keygen', ['-R', '[localhost]:$sshPort']));
  }

  Future<ProcResult> connectSsh({
    required String terminalEmulator,
    required String user,
    required String sshPort,
    String? host,
    String? identityFile,
    String? askpassScript,
  }) {
    // The ssh user comes from the VM .conf and is interpolated into a
    // `sh -c` string — reject anything that is not a plain login name.
    // sshPort is likewise file content interpolated into that string.
    // host (a bridged guest address, QG-051) gets the same treatment:
    // IP literals and hostnames only, no shell metacharacters.
    // identityFile/askpassScript are filesystem paths — they are
    // single-quoted for the `sh -c` join below.
    // The emulator name lands raw in the `sh -c` string — confine it
    // to the charset the host probe can produce (names and plain
    // paths) so a caller can't smuggle shell syntax through it.
    if (!RegExp(r'^[a-zA-Z0-9_./-]+$').hasMatch(terminalEmulator)) {
      return Future.value(const ProcResult(1, '', 'invalid terminal emulator'));
    }
    // An empty user means "no explicit login" (valid); a non-empty
    // user that is not a plain login name must be rejected — silently
    // dropping it would connect as a different account than asked.
    if (user.isNotEmpty &&
        !RegExp(r'^[a-zA-Z_][a-zA-Z0-9_.-]*$').hasMatch(user)) {
      return Future.value(const ProcResult(1, '', 'invalid ssh user'));
    }
    if (!_validPort(sshPort)) {
      return Future.value(const ProcResult(1, '', 'invalid ssh port'));
    }
    if (host != null && !_validHost(host)) {
      return Future.value(const ProcResult(1, '', 'invalid ssh host'));
    }
    final target = host ?? 'localhost';
    var sshArgs = <String>[
      'ssh',
      '-p',
      sshPort,
      if (identityFile != null && identityFile.isNotEmpty)
        '-i ${_shQ(identityFile)}',
      if (user.isEmpty) target else '$user@$target',
    ];
    // Set the arguments to execute the ssh command in the default terminal.
    // Strip the extension as x-terminal-emulator may point to a .wrapper
    switch (p.basenameWithoutExtension(terminalEmulator)) {
      case 'osascript':
        sshArgs = _osascriptDoScript(sshArgs.join(' '));
      case 'gnome-terminal':
      case 'mate-terminal':
        sshArgs.insert(0, '--');
      case 'kitty':
      case 'foot':
        // Run the command directly: `kitty ssh ...`
        break;
      case 'wezterm':
        sshArgs.insert(0, 'start');
      case 'alacritty':
      case 'xterm':
      case 'lxterm':
      case 'uxterm':
      case 'konsole':
      case 'uxrvt':
      case 'xrvt':
      case 'sakura':
      case 'cool-retro-term':
      case 'pterm':
      case 'lxterminal':
      case 'tilix':
      case 'kgx':
        sshArgs.insert(0, '-e');
      case 'terminator':
      case 'xfce4-terminal':
        sshArgs.insert(0, '-x');
      case 'guake':
        final String command = sshArgs.join(' ');
        sshArgs = ['-e', command];
    }
    sshArgs.insert(0, terminalEmulator);
    // A stored-password profile exports its askpass helper ahead of
    // the terminal — the emulator's env propagates to the ssh child,
    // so the prompt answers itself from the keyring instead of
    // appearing on argv. `force` is required because the terminal
    // provides a TTY that would otherwise suppress SSH_ASKPASS.
    if (askpassScript != null && askpassScript.isNotEmpty) {
      sshArgs.insertAll(0, [
        'SSH_ASKPASS=${_shQ(askpassScript)}',
        'SSH_ASKPASS_REQUIRE=force',
      ]);
    }
    // The argument styles above embed shell quoting on purpose, so the
    // assembled command goes through `sh -c` exactly like before.
    return _proc(_runner.run('sh', ['-c', sshArgs.join(' ')]));
  }

  /// GUEST-06 "test credential": non-interactive `ssh … true` probe.
  /// With [askpassScript] the keyring feeds a single password prompt;
  /// without it BatchMode keeps the check silent — either way a 0
  /// exit means the endpoint accepted the offered credential.
  Future<ProcResult> probeSsh({
    required String user,
    required String sshPort,
    String? host,
    String? identityFile,
    String? askpassScript,
  }) {
    if (!_validPort(sshPort)) {
      return Future.value(const ProcResult(1, '', 'invalid ssh port'));
    }
    if (host != null && !_validHost(host)) {
      return Future.value(const ProcResult(1, '', 'invalid ssh host'));
    }
    // The probe is argv-based (no `sh -c`), so no quoting needed —
    // but guard anyway so a hostile path can't smuggle options in.
    if (identityFile != null && identityFile.startsWith('-')) {
      return Future.value(const ProcResult(1, '', 'invalid identity file'));
    }
    // Same policy as connectSsh: empty means "no explicit login",
    // a non-empty invalid login name is an error, not a silent drop.
    if (user.isNotEmpty &&
        !RegExp(r'^[a-zA-Z_][a-zA-Z0-9_.-]*$').hasMatch(user)) {
      return Future.value(const ProcResult(1, '', 'invalid ssh user'));
    }
    final target = host ?? 'localhost';
    final hasPass = askpassScript != null && askpassScript.isNotEmpty;
    final env = hasPass
        ? <String, String>{
            'SSH_ASKPASS': askpassScript,
            'SSH_ASKPASS_REQUIRE': 'force',
          }
        : null;
    return _proc(
      _runner.run('ssh', [
        '-o',
        'ConnectTimeout=5',
        '-o',
        'StrictHostKeyChecking=accept-new',
        '-o',
        'NumberOfPasswordPrompts=1',
        if (!hasPass) '-o',
        if (!hasPass) 'BatchMode=yes',
        if (identityFile != null && identityFile.isNotEmpty) ...[
          '-i',
          identityFile,
        ],
        '-p',
        sshPort,
        if (user.isEmpty) target else '$user@$target',
        'true',
      ], environment: env),
    );
  }

  Future<ProcResult> launchVmToolInTerminal(
    String terminalEmulator,
    String tool,
    String confPath,
  ) {
    if (!_terminalTools.contains(tool)) {
      return Future.value(ProcResult(1, '', 'unknown tool: $tool'));
    }
    // The conf path lands inside the `sh -c` string — confine it to
    // the same characters the VM name allows (paths, dots, dashes).
    if (!RegExp(r'^[a-zA-Z0-9_./\\: -]+\.conf$').hasMatch(confPath)) {
      return Future.value(const ProcResult(1, '', 'invalid conf path'));
    }
    final verb = tool == 'sftp' ? ['sftp'] : <String>['--$tool'];
    // Space and backslash are the only regex-admitted characters that
    // are not shell-safe unquoted — the rest of the pattern's charset
    // ([a-zA-Z0-9_./:-]) survives `sh -c` word-splitting untouched.
    final confArg = RegExp(r'[ \\]').hasMatch(confPath)
        ? _shQ(confPath)
        : confPath;
    var args = <String>['quickemu', ...verb, '--vm', confArg];
    switch (p.basenameWithoutExtension(terminalEmulator)) {
      case 'gnome-terminal':
      case 'mate-terminal':
        args.insert(0, '--');
      case 'kitty':
      case 'foot':
        break;
      case 'osascript':
        args = _osascriptDoScript(args.join(' '));
      case 'wezterm':
        args.insert(0, 'start');
      default:
        args.insert(0, '-e');
    }
    args.insert(0, terminalEmulator);
    return _proc(_runner.run('sh', ['-c', args.join(' ')]));
  }

  Future<ProcResult> sshConfig(String confPath) async {
    final args = ['ssh-config', '--vm', confPath];
    try {
      final r = await _structured.run('ssh-config', args);
      return ProcResult(0, '${r.dataMap ?? ''}', '');
    } on AppFailure catch (e) {
      return ProcResult(1, '', e.userMessage);
    }
  }

  Future<ProcResult> convertDiskImage(String inputPath, String outputPath) =>
      _proc(
        _runner.run('qemu-img', [
          'convert',
          '-O',
          'qcow2',
          inputPath,
          outputPath,
        ]),
      );
}

/// A .pid file is untrusted content: "-1" turns `kill -9` into a
/// signal for every process of the user, and non-numeric values are
/// meaningless. Digits only, then a positive pid.
int? _safePid(String raw) {
  if (!RegExp(r'^\d+$').hasMatch(raw)) return null;
  final pid = int.tryParse(raw);
  return pid != null && pid > 0 ? pid : null;
}

/// On Linux the VM's qemu always carries its state dir in argv — a
/// recycled pid running something else must not be killed. When the
/// kernel hides cmdline (non-linux, permissions) the caller keeps
/// the previous liveness-only behavior.
bool _pidLooksLikeVm(int pid, String vmName) {
  try {
    final cl = File('/proc/$pid/cmdline')
        .readAsStringSync()
        .replaceAll('\x00', ' ');
    if (cl.isEmpty) return true;
    return cl.contains('/$vmName/') ||
        cl.contains('process=$vmName,') ||
        cl.endsWith('process=$vmName');
  } catch (_) {
    return true;
  }
}

/// sshPort comes from the VM's .ports file — untrusted content that
/// lands in a `sh -c` string (connectSsh) or an argv element
/// (forgetSshHostKey). Only a plain numeric port is ever valid.
bool _validPort(String port) =>
    RegExp(r'^\d{1,5}$').hasMatch(port) && (int.tryParse(port) ?? 0) <= 65535;

/// IPv4/IPv6 literals (incl. zone ids) and plain hostnames — every
/// character that could break the terminal `sh -c` string (spaces,
/// quotes, `;`, `$`, backticks, `|`, `&`, `<`, `>`, parens) is
/// excluded by construction (QG-051).
bool _validHost(String host) =>
    host.isNotEmpty &&
    host.length <= 253 &&
    RegExp(r'^[a-zA-Z0-9][a-zA-Z0-9.:%_-]*$').hasMatch(host);

/// Single-quote a value for the `sh -c` string in connectSsh — the
/// only escape needed is `'` itself (`'\''` close-quote/escape/reopen).
String _shQ(String v) => "'${v.replaceAll("'", r"'\''")}'";

/// argv that opens [command] inside a new Terminal window via
/// `osascript -e`. The payload is escaped twice — once for the
/// AppleScript string literal, once for the surrounding
/// double-quoted `sh -c` argument — so quoted paths with spaces or
/// `"` survive both layers. (Single quotes inside the payload are
/// literal in a double-quoted sh word, which is exactly why the
/// arg uses `"` and not `'`.)
List<String> _osascriptDoScript(String command) {
  final script =
      'tell app "Terminal" to do script '
      '"${command.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
  final arg = script
      .replaceAll(r'\', r'\\')
      .replaceAll('"', r'\"')
      .replaceAll(r'$', r'\$')
      .replaceAll('`', r'\`');
  return ['-e "$arg"'];
}

/// Interactive verbs a spawned terminal can host — interactive
/// tools exit with inherited stdio, so non-terminal invocation
/// (runAction) would hang on a captive pipe.
const _terminalTools = {'sftp', 'serial-console', 'monitor-console'};
