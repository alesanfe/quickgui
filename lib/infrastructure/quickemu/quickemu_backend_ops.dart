part of 'quickemu_backend.dart';

/// Operation registry + live stats: the op journal surfaced to the
/// UI (list/cancel/watch), HMP monitor pass-through, per-VM metrics,
/// inventory, clone and profile launch.
mixin _BackendOps {
  StructuredQuickemu get _structured;
  QuickemuProcess get _process;

  Future<List<OperationEntry>> listOperations(String target) async {
    final response = await _structured.run('op-list', [
      '--vm',
      '$target.conf',
      '--op-list',
    ]);
    final ops = response.dataMap?['operations'];
    return ops is List
        ? [
            for (final o in ops)
              if (o is Map) OperationEntry(Map<String, dynamic>.from(o)),
          ]
        : const [];
  }

  Future<void> cancelOperation(String target, String operationId) async {
    await _structured.run('op-cancel', [
      '--vm',
      '$target.conf',
      '--op-cancel',
      operationId,
    ]);
  }

  /// Streams op-state changes as JSONL (`--op-watch`). Push replaces
  /// the --op-list polling loop for long-running ops (clone/export).
  /// The structured runner is a bounded call — a watch needs a live
  /// process, so we spawn quickemu directly on the same contract.
  Stream<OperationEntry> watchOperations(String target) async* {
    // A missing/unspawnable backend makes the watch a no-op rather than a
    // stream error — callers fall back to --op-list polling as designed.
    final Process proc;
    try {
      proc = await _process.startQuickemu([
        '--vm',
        '$target.conf',
        '--op-watch',
        '--format',
        'json',
      ]);
    } on ProcessException {
      return;
    }
    // stderr is not part of the op stream — drain it so a warning
    // storm cannot fill the pipe and stall the watch.
    proc.stderr.listen((_) {}, onError: (_) {});
    try {
      yield* proc.stdout
          .transform(const Utf8Decoder())
          .transform(const LineSplitter())
          .where((l) => l.trim().isNotEmpty)
          .where((l) => l.trimLeft().startsWith('{'))
          .map((l) {
            try {
              return Map<String, dynamic>.from(
                jsonDecode(l) as Map<dynamic, dynamic>,
              );
            } on FormatException {
              return <String, dynamic>{};
            }
          })
          .where((m) => m.isNotEmpty)
          .map(OperationEntry.new);
    } finally {
      // --op-watch is long-running: a cancelled subscription must not
      // leave the quickemu process orphaned on the host.
      proc.kill();
    }
  }

  /// Sends an HMP command to the VM monitor socket (`--monitor-cmd`)
  /// — text path, there is no structured envelope for it.
  Future<ProcResult> monitorCommand(String target, String command) => _proc(
    _process.quickemu(['--vm', '$target.conf', '--monitor-cmd', command]),
  );

  /// STO-10: `--reconnect-disks` — blockdev-reopen on every block
  /// device whose io-status is failed/nospace (dead remote-disk
  /// transport). Text path like monitorCommand.
  Future<ProcResult> reconnectDisks(String target) =>
      _proc(_process.quickemu(['--vm', '$target.conf', '--reconnect-disks']));

  /// NET-06 hot port-forwarding: reconciles the conf's `port_forwards`
  /// rules (`hostPort:guestPort`, tcp+udp pairs like the launcher
  /// emits) with the live user netdev — `info usernet` tells what is
  /// actually forwarded, missing rules get `hostfwd_add`, and stale
  /// tcp+udp *pairs* get `hostfwd_remove`. Pairs-only removal protects
  /// the launcher's tcp-only SSH forward, which is never part of
  /// `port_forwards`. The report names every action; a failed rule is
  /// reported, never presented as applied.
  Future<ProcResult> reconcilePortForwards(
    String target,
    List<String> rules,
  ) async {
    final info = await monitorCommand(target, 'info usernet');
    if (info.exitCode != 0) return info;
    final active = _parseHostForwards('${info.stdout}${info.stderr}');
    final wanted = <(String, String)>[
      for (final r in rules)
        if (RegExp(r'^\d+:\d+$').hasMatch(r.trim()))
          (r.trim().split(':')[0], r.trim().split(':')[1]),
    ];
    final wantedSet = {for (final (h, g) in wanted) '$h:$g'};
    final report = <String>[];
    for (final (h, g) in wanted) {
      for (final proto in const ['tcp', 'udp']) {
        if (active.contains('$proto:$h:$g')) {
          report.add('already active $proto $h→$g');
          continue;
        }
        final r = await monitorCommand(
          target,
          'hostfwd_add nic $proto::$h-:$g',
        );
        report.add(
          r.exitCode == 0
              ? 'applied $proto $h→$g'
              : 'FAILED $proto $h→$g — ${'${r.stderr}${r.stdout}'.trim()}',
        );
      }
    }
    // Stale pairs: an active tcp+udp pair whose rule is gone from the
    // conf was a user forward — remove both legs. Tcp-only entries
    // (the SSH forward) are left alone.
    for (final hg in _pairedForwards(active)) {
      if (wantedSet.contains(hg)) continue;
      final parts = hg.split(':');
      for (final proto in const ['tcp', 'udp']) {
        final r = await monitorCommand(
          target,
          'hostfwd_remove nic $proto::${parts[0]}-:${parts[1]}',
        );
        report.add(
          r.exitCode == 0
              ? 'removed $proto ${parts[0]}→${parts[1]}'
              : 'FAILED remove $proto ${parts[0]}→${parts[1]} — '
                    '${'${r.stderr}${r.stdout}'.trim()}',
        );
      }
    }
    if (report.isEmpty) report.add('no port_forward rules configured');
    return ProcResult(0, report.join('\n'), '');
  }

  /// Per-VM runtime metrics via `--stats` (QMP cpus/block/balloon).
  /// A stopped VM reports VM_MUST_BE_RUNNING — metrics are simply
  /// absent, not an error.
  Future<VmStats?> vmStats(String target) async {
    try {
      final response = await _structured.run('stats', [
        '--vm',
        '$target.conf',
        '--stats',
      ]);
      final map = response.dataMap;
      return map == null ? null : VmStats(map);
    } on AppFailure catch (e) {
      if (e.code == 'VM_MUST_BE_RUNNING') return null;
      rethrow;
    }
  }

  /// Global VM inventory (`--inventory` -> vms.json shaped map).
  Future<VmInventory> listInventory() async {
    final response = await _structured.run('inventory', ['--inventory']);
    return VmInventory(response.dataMap ?? <String, dynamic>{});
  }

  /// COW clone via `--linked-clone` (qcow2 backing-file).
  Future<void> linkedClone(String target, String destination) async {
    await _structured.run('linked-clone', [
      '--vm',
      '$target.conf',
      '--linked-clone',
      destination,
    ]);
  }

  /// Boot with a reusable profile preset (`--profile`).
  Future<void> startWithProfile(String target, String profile) => _structured
      .run('profile', ['--vm', '$target.conf', '--profile', profile])
      .then((_) {});
}

/// Parses `info usernet` HMP output into `proto:hostPort:guestPort`
/// strings. Slirp prints one line per forward:
/// `    TCP[HOST_FORWARD]  *   0.0.0.0         8080   10.0.2.15       80 …`
Set<String> _parseHostForwards(String usernetOutput) {
  final re = RegExp(
    r'(TCP|UDP)\[HOST_FORWARD\]\s+\S+\s+\S+\s+(\d+)\s+\S+\s+(\d+)',
    caseSensitive: false,
  );
  return {
    for (final m in re.allMatches(usernetOutput))
      '${m.group(1)!.toLowerCase()}:${m.group(2)}:${m.group(3)}',
  };
}

/// `host:guest` rules present as BOTH tcp and udp — the pair is the
/// signature of a `port_forwards` user rule (the SSH forward is
/// tcp-only), and is what makes removal safe to scope.
Set<String> _pairedForwards(Set<String> active) {
  final pairs = <String>{};
  for (final e in active) {
    final i = e.indexOf(':');
    if (e.startsWith('tcp:') && active.contains('udp:${e.substring(i + 1)}')) {
      pairs.add(e.substring(i + 1));
    }
  }
  return pairs;
}
