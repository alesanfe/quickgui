part of 'quickemu_backend.dart';

/// Guest-agent (QGA) verbs: `quickemu guest <verb>` through the
/// structured contract. Typed QGA failures (agent missing, timeout)
/// propagate to the caller.
mixin _BackendGuestOps {
  StructuredQuickemu get _structured;
  QuickemuProcess get _process;
  ProcessRunner get _runner;

  Future<GuestIpInfo?> guestIpInfo(String confPath) async {
    final response = await _structured.run('vm.ip', [
      'guest',
      'ip',
      '--vm',
      confPath,
    ]);
    final map = response.dataMap;
    return map == null ? null : GuestIpInfo.parse(map);
  }

  /// Shared guest-verb runner: `quickemu guest <verb> <args>` through
  /// the structured contract.
  Future<Map<String, dynamic>?> _guestEnvelope(
    String command,
    String verb,
    List<String> args,
  ) async {
    final response = await _structured.run(command, ['guest', verb, ...args]);
    return response.dataMap ?? const {};
  }

  /// Wraps a guest envelope in its domain view — keeps [_guestEnvelope]
  /// returning the raw map for [guestIpInfo], which parses richer.
  Future<T?> _guestResult<T>(
    String command,
    String verb,
    List<String> args,
    T Function(Map<String, dynamic>) wrap,
  ) async {
    final map = await _guestEnvelope(command, verb, args);
    return map == null ? null : wrap(map);
  }

  Future<GuestPing?> guestPing(String confPath) =>
      _guestResult('guest.ping', 'ping', ['--vm', confPath], GuestPing.new);

  Future<GuestInfo?> guestInfo(String confPath) =>
      _guestResult('guest.info', 'info', ['--vm', confPath], GuestInfo.new);

  Future<GuestExecResult?> guestExec(
    String confPath,
    List<String> argv, {
    bool shell = false,
  }) async {
    final args = [
      'guest',
      'exec',
      '--vm',
      confPath,
      if (shell) '--shell',
      // --format must precede the `--` separator: everything after it
      // is guest argv verbatim, so a trailing --format json would run
      // inside the guest and leave outFmt=text — the backend would
      // answer raw guest output instead of the JSON envelope.
      ...formatJsonArgs,
      '--',
      ...argv,
    ];
    // Parse the envelope directly rather than run(): a guest command
    // that exits non-zero arrives as success:false with the captured
    // output still in data — that is a result to display, not a
    // transport failure to throw.
    final r = await _process.quickemu(args);
    final response = QuickemuResponse.parse(
      '${r.stdout}',
      command: 'guest.exec',
      exitCode: r.exitCode,
      stderr: '${r.stderr}',
    );
    if (!response.success &&
        (response.errors.isEmpty ||
            response.errors.first.code != 'exec_failed')) {
      throw response.toFailure();
    }
    return GuestExecResult(response.dataMap ?? const {});
  }

  Future<GuestTransferResult?> guestTransfer(
    String confPath, {
    required bool push,
    required String localPath,
    required String guestPath,
    bool force = false,
  }) {
    final verb = push ? 'push' : 'pull';
    return _guestResult('guest.$verb', verb, [
      '--vm',
      confPath,
      if (force) '--force',
      localPath,
      guestPath,
    ], GuestTransferResult.new);
  }

  Future<ProcResult> guestPower(String confPath, String action) async {
    final args = ['guest', action, '--vm', confPath];
    try {
      final r = await _structured.run('guest.$action', args);
      return ProcResult(0, '${r.dataMap ?? ''}', '');
    } on AppFailure catch (e) {
      return ProcResult(1, '', e.userMessage);
    }
  }

  Future<GuestFsFreezeResult?> guestFsFreeze(String confPath, String sub) =>
      _guestResult('guest.fsfreeze', 'fsfreeze', [
        '--vm',
        confPath,
        sub,
      ], GuestFsFreezeResult.new);

  // GUEST-03: offline access runs the host libguestfs tools directly
  // (they are not quickemu verbs) — argv only, the disk path is
  // resolved by the caller from the VM's conf.
  Future<bool> offlineDiskToolsAvailable() async {
    for (final tool in ['virt-ls', 'virt-copy-out']) {
      try {
        if ((await _runner.run('which', [tool])).exitCode != 0) {
          return false;
        }
      } on ProcessException {
        return false;
      }
    }
    return true;
  }

  Future<ProcResult> offlineDiskPartitions(String diskPath) =>
      _proc(_runner.run('virt-filesystems', ['-a', diskPath, '--filesystems']));

  // `-m dev=<device>` pins a filesystem on multi-partition/LVM disks.
  // The device comes from our own virt-filesystems probe — still
  // validated to a device path so a crafted conf can't smuggle flags.
  List<String> _mountArgs(String? device) =>
      device == null ? const [] : ['-m', 'dev=${_safeDevice(device)}'];

  String _safeDevice(String device) {
    if (!RegExp(r'^/dev/[A-Za-z0-9/_.:-]+$').hasMatch(device)) {
      throw ArgumentError.value(device, 'device', 'invalid device path');
    }
    return device;
  }

  Future<ProcResult> offlineDiskList(
    String diskPath,
    String dir, {
    String? device,
  }) => _proc(
    _runner.run('virt-ls', [
      '-l',
      '-a',
      diskPath,
      ..._mountArgs(device),
      '--',
      dir,
    ]),
  );

  Future<ProcResult> offlineDiskPull(
    String diskPath,
    String guestPath,
    String destDir, {
    String? device,
  }) => _proc(
    _runner.run('virt-copy-out', [
      '-a',
      diskPath,
      ..._mountArgs(device),
      // '--' keeps dash-leading guest/dest paths (e.g. a file named
      // '-rf' or a '-x' output dir) from being parsed as options —
      // same convention as offlineDiskList's virt-ls call.
      '--',
      guestPath,
      destDir,
    ]),
  );
}
