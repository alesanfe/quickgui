import 'dart:convert';

/// One entry from the backend's per-VM event journal
/// (`<vm>.events.jsonl`, written by quickemu via `qeEvent`). Pure data
/// + parsing — lives in domain so consumers (notifications policy,
/// providers) don't reach into infrastructure for a model type.
class VmEvent {
  const VmEvent({
    required this.seq,
    required this.type,
    required this.vm,
    this.pid,
    this.ts,
    this.data = const {},
  });

  /// Monotonic sequence — used as the resume cursor (QG-023).
  final int seq;
  final String type;
  final String vm;
  final int? pid;
  final DateTime? ts;
  final Map<String, dynamic> data;

  /// Lifecycle events that change the library-visible VM state.
  static const stateChanging = {
    'vm.started',
    'vm.stopped',
    'vm.paused',
    'vm.resumed',
    'vm.crashed',
    'vm.deleted',
  };

  bool get changesState => stateChanging.contains(type);

  static VmEvent? tryParse(String line) {
    if (!line.contains('"seq"')) return null;
    try {
      final json = jsonDecode(line);
      if (json is! Map<String, dynamic>) return null;
      final seq = json['seq'];
      if (seq is! int) return null;
      final data = json['data'];
      return VmEvent(
        seq: seq,
        type: '${json['event'] ?? ''}',
        vm: '${json['vm'] ?? ''}',
        pid: json['pid'] is int ? json['pid'] as int : null,
        ts: DateTime.tryParse('${json['ts'] ?? ''}'),
        data: data is Map<String, dynamic> ? data : const {},
      );
    } catch (_) {
      return null;
    }
  }
}

/// Emitted when the journal was truncated or rotated under us and the
/// cursor can no longer prove continuity — consumers should do a full
/// state resync instead of trusting the cursor (QG-023).
class VmEventGap implements VmEvent {
  const VmEventGap(this.reason);
  final String reason;
  @override
  int get seq => -1;
  @override
  String get type => 'vm.log-gap';
  @override
  String get vm => '';
  @override
  int? get pid => null;
  @override
  DateTime? get ts => null;
  @override
  Map<String, dynamic> get data => const {};
  @override
  bool get changesState => true;
}
