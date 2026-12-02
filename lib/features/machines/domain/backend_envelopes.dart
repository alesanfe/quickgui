/// Typed views over the backend's v1 JSON envelopes.
///
/// The `quickemu`/`quickget` tools emit versioned JSON envelopes
/// (`schemas/v1/`); these `extension type`s give compile-time-checked
/// access to the keys the app consumes while the underlying map stays
/// available via each view's `raw` for forward-compatible extras (a newer backend
/// may add keys the app ignores). Zero runtime cost — the wrappers
/// compile away.
library;

/// Status of an operations-journal entry (poll of `ops status`).
extension type const BackendOpStatus(Map<String, dynamic> raw) {
  String? get state => _str(raw['state']);
  String? get operationId => _str(raw['operationId']);
  String? get message => _str(raw['message']);
  num? get progress => _num(raw['progress']);
  String? get error => _str(raw['error']);
  num? get seq => _num(raw['seq']);
  bool get retryable => raw['retryable'] == true;
}

/// One entry of `ops list` — a recorded backend operation.
/// Wrong-typed values in an envelope degrade to null/empty rather
/// than throwing TypeError at access time — a corrupt ops-journal
/// line or a half-written stats payload must not crash the view that
/// reads it (same contract as `VmSample.fromJson`).
String? _str(Object? v) => v is String ? v : null;
// A 1e400 JSON literal decodes to Infinity and num.toInt() throws
// on it — only finite numbers may reach the consumers' toInt().
num? _num(Object? v) => v is num && v.isFinite ? v : null;

/// `num` → `int` with the same contract as [_num]: JSON literals like
/// `1e400` decode to Infinity and `num.toInt()` throws on them.
int finiteJsonInt(Object? v, [int orElse = 0]) =>
    v is num && v.isFinite ? v.toInt() : orElse;
int? _int(Object? v) => v is int ? v : null;
bool? _bool(Object? v) => v is bool ? v : null;
Map<dynamic, dynamic>? _mapd(Object? v) => v is Map ? v : null;
List<dynamic>? _list(Object? v) => v is List ? v : null;
Map<String, dynamic>? _smap(Object? v) =>
    v is Map ? Map<String, dynamic>.from(v) : null;

extension type const OperationEntry(Map<String, dynamic> raw) {
  String? get id => _str(raw['operationId'] ?? raw['id']);
  String? get operationId => _str(raw['operationId'] ?? raw['id']);
  String? get type => _str(raw['type']);
  String? get state => _str(raw['state']);
  String? get vm => _str(raw['vm']);
  String? get profile => _str(raw['profile']);
  num? get seq => _num(raw['seq']);
  num? get progress => _num(raw['progress']);
  String? get error => _str(raw['error']);
  String? get message => _str(raw['message']);
  List<dynamic> get steps => _list(raw['steps']) ?? const [];
}

/// One journal event (`ops events`) — an ordered append to an
/// operation's log.
extension type const JournalEvent(Map<String, dynamic> raw) {
  num? get seq => _num(raw['seq']);
  String? get type => _str(raw['type']);
  String? get event => _str(raw['event']);
  Map<String, dynamic> get data => _smap(raw['data']) ?? const {};
}

/// Live VM statistics (`--stats`).
extension type const VmStats(Map<String, dynamic> raw) {
  num? get cpus => _num(raw['cpus']);
  num? get ramMb => _num(raw['ram']);
  Object? get memory => raw['memory'];
  num? get diskBytes => _num(raw['disk_bytes']);

  /// vCPU count from `query-cpus-fast` (`{return: [...]}`).
  int? get cpuCount {
    final r = _mapd(raw['cpus'])?['return'];
    return r is List ? r.length : null;
  }

  /// Balloon-reported guest memory in bytes (`{return: {actual: N}}`).
  num? get balloonBytes =>
      _num(_mapd(_mapd(raw['memory'])?['return'])?['actual']);

  /// Cumulative block I/O summed across devices
  /// (`query-blockstats` → `{return: [{stats: {rd_bytes, wr_bytes}}]}`).
  ({num rdBytes, num wrBytes}) get blockTotals {
    final list = _mapd(raw['block'])?['return'];
    var rd = 0;
    var wr = 0;
    if (list is List) {
      for (final d in list) {
        final s = _mapd(_mapd(d)?['stats']);
        rd += _num(s?['rd_bytes'])?.toInt() ?? 0;
        wr += _num(s?['wr_bytes'])?.toInt() ?? 0;
      }
    }
    return (rdBytes: rd, wrBytes: wr);
  }

  /// Cumulative guest-visible NIC traffic summed across netdev
  /// providers (`query-stats` → `{return: [{provider, stats}]}`).
  /// Providers with no netdev stats report 0.
  ({num rxBytes, num txBytes}) get netdevTotals {
    final list = _mapd(raw['net'])?['return'];
    var rx = 0;
    var tx = 0;
    if (list is List) {
      for (final prov in list) {
        if (prov is! Map) continue;
        if (prov['provider'] != 'netdev') continue;
        final s = _mapd(prov['stats']);
        rx += _num(s?['rx-bytes'])?.toInt() ?? 0;
        tx += _num(s?['tx-bytes'])?.toInt() ?? 0;
      }
    }
    return (rxBytes: rx, txBytes: tx);
  }

  /// Block devices reporting an I/O error state (`query-block` →
  /// `{return: [{inserted: {io-status}}]}`) — non-empty means a disk
  /// backend failed, e.g. a remote iSCSI/NBD/RBD target going away.
  /// Each entry is `device:status` ("failed" or "nospace"); a device
  /// may be missing for removable drives — a generic name is used.
  List<String> get blockIoErrors {
    final list = _mapd(raw['blockio'])?['return'];
    if (list is! List) return const [];
    final bad = <String>[];
    for (final d in list) {
      if (d is! Map) continue;
      final st = _str(_mapd(d['inserted'])?['io-status']);
      if (st == null || st == 'ok') continue;
      final name = _str(d['device']) ?? _str(d['qdev']) ?? 'disk';
      bad.add('$name:$st');
    }
    return bad;
  }
}

/// Result of `inspect <vm>` — runtime identity and state of a machine.
extension type const VmInspection(Map<String, dynamic> raw) {
  String? get vm => _str(raw['vm']);
  String? get state => _str(raw['state']);
  int? get pid => _int(raw['pid']);
  num? get runtimeSecs => _num(raw['runtime']);
  num? get seq => _num(raw['seq']);
  String? get error => _str(raw['error']);
  List<dynamic> get allowedOps => _list(raw['allowedOps']) ?? const [];
}

/// One snapshot entry (`snapshot list` / `snapshot tree`).
extension type const SnapshotEntry(Map<String, dynamic> raw) {
  String? get name => _str(raw['name']);
  String? get tag => _str(raw['tag']);
  String? get id => _str(raw['id']);
  num? get date => _num(raw['date']);
  num? get size => _num(raw['size']);
  num? get vmStateSize => _num(raw['vm-state-size']);
  num? get depth => _num(raw['depth']);
  String? get file => _str(raw['file']);
  String? get desc => _str(raw['desc']);
}

/// A trashed VM directory (`trash list`).
extension type const TrashEntry(Map<String, dynamic> raw) {
  String? get vm => _str(raw['vm']);
  String? get name => _str(raw['name']);
  String? get deletedAt => _str(raw['deletedAt']);
  num? get size => _num(raw['size']);
}

/// One backup/archive entry (`backup list <vm>`).
extension type const BackupEntry(Map<String, dynamic> raw) {
  String? get name => _str(raw['name']);
  String? get file => _str(raw['file']);

  /// Backends report either a byte count or a display string ("1.2G").
  Object? get size => raw['size'];
  String? get date => _str(raw['date']);
}

/// Backend capability matrix (`capabilities` key of the v1 envelope).
extension type const BackendCapabilities(Map<String, dynamic> raw) {
  /// Feature → supported flag — kept as a map because diagnostics
  /// renders the whole matrix.
  Map<String, dynamic> get capabilities =>
      _smap(raw['capabilities']) ?? const {};

  num? get schemaVersion => _num(raw['schemaVersion']);
  String? get applicationVersion => _str(raw['applicationVersion']);

  bool supports(String feature) => capabilities[feature] == true;
}

/// `host-info` envelope — backend version + capability matrix.
extension type const HostInfo(Map<String, dynamic> raw) {
  num? get schemaVersion => _num(raw['schemaVersion']);
  String? get applicationVersion => _str(raw['applicationVersion']);
  Map<String, dynamic> get capabilities =>
      _smap(raw['capabilities']) ?? const {};
}

/// `guest info` — guest-agent reported OS/user/session facts. Keys vary
/// per guest, so consumers read [raw]; the common ones get accessors.
extension type const GuestInfo(Map<String, dynamic> raw) {
  String? get osName => _str(raw['os_name']);
  String? get userName => _str(raw['user_name']);
  String? get hostname => _str(raw['hostname']);
}

/// `guest ping` — liveness probe of the guest agent.
extension type const GuestPing(Map<String, dynamic> raw) {
  bool get alive => raw['alive'] == true || raw['ok'] == true;
  String? get message => _str(raw['message']);
}

/// `guest exec` result — a completed command inside the guest.
extension type const GuestExecResult(Map<String, dynamic> raw) {
  int? get exitCode => _int(raw['exitCode'] ?? raw['rc']);
  String get stdout => _str(raw['stdout']) ?? '';
  String get stderr => _str(raw['stderr']) ?? '';
}

/// `guest transfer` result — push/pull between host and guest.
extension type const GuestTransferResult(Map<String, dynamic> raw) {
  bool get ok => raw['ok'] == true;
  String? get message => _str(raw['message']);
}

/// `guest fs-freeze` result — filesystem freeze/thaw acknowledgement.
extension type const GuestFsFreezeResult(Map<String, dynamic> raw) {
  bool get ok => raw['ok'] == true;
  num? get frozenCount => _num(raw['frozen']);
  String? get message => _str(raw['message']);
}

/// One IOMMU passthrough candidate from `vfio-scan`.
extension type const VfioDevice(Map<String, dynamic> raw) {
  String? get id => _str(raw['id']);
  String? get bdf => _str(raw['bdf']);
  String? get pci => _str(raw['pci']);
  String? get name => _str(raw['name']);
  String? get driver => _str(raw['driver']);
  num? get iommuGroup => _num(raw['iommuGroup']);
  // PCI class base — '0x03' display, '0x02' network (NET-11: NICs are
  // passable through the same vfio-pci path as GPUs).
  String? get klass => _str(raw['class']);
  bool get isNetwork => klass == '0x02';
  // NET-11: SR-IOV topology + host-usage flags from the backend scan.
  String? get physfn => _str(raw['physfn']);
  num? get sriovTotalvfs => _num(raw['sriovTotalvfs']);
  num? get sriovNumvfs => _num(raw['sriovNumvfs']);
  bool get inUseByHost => raw['inUseByHost'] == true;
  bool get groupNonVfioPeer => raw['groupNonVfioPeer'] == true;
  List<String> get groupPeers => [
    for (final p in _list(raw['groupPeers']) ?? const []) '$p',
  ];
}

/// One row of `inventory` — a discovered machine with config summary.
extension type const InventoryEntry(Map<String, dynamic> raw) {
  String? get vm => _str(raw['vm']);
  String? get state => _str(raw['state']);
  String? get guestOs => _str(raw['guest_os']);
  String? get ram => _str(raw['ram']);
}

/// `conf-to-toml` migration report.
extension type const TomlMigration(Map<String, dynamic> raw) {
  bool get ok => raw['ok'] == true;
  String? get output => _str(raw['output']);
  String? get message => _str(raw['message']);
}

/// Generic v1 reply — for `runVmJson` and `automation plan`, where the
/// payload shape is genuinely command-dependent.
extension type const VmJsonReply(Map<String, dynamic> raw) {
  bool get ok => raw['ok'] == true;
  String? get error => _str(raw['error']);
  String? get code => _str(raw['code']);
  String? get message => _str(raw['message']);
  Map<String, dynamic> get data => _smap(raw['data']) ?? raw;
}

/// The `inventory` envelope — `{<vm-name>: {<vm fields>}}`.
extension type const VmInventory(Map<String, dynamic> raw) {
  /// Per-VM entries in insertion order.
  Iterable<InventoryEntry> get values => raw.values
      .whereType<Map<dynamic, dynamic>>()
      .map((m) => InventoryEntry(Map<String, dynamic>.from(m)));

  bool get isEmpty => raw.isEmpty;

  /// Name → entry pairs for UI that also needs the registry key.
  Iterable<MapEntry<String, InventoryEntry>> get entries => raw.entries
      .where((e) => e.value is Map)
      .map(
        (e) => MapEntry(
          e.key,
          InventoryEntry(Map<String, dynamic>.from(e.value as Map)),
        ),
      );
}

/// `quickprovision plan` — the resolved install plan: provider, the
/// steps the engine will run, and any warnings.
extension type const ProvisionPlan(Map<String, dynamic> raw) {
  String? get provider => _str(raw['provider']);
  List<dynamic> get steps => _list(raw['steps']) ?? const [];
  List<dynamic> get warnings => _list(raw['warnings']) ?? const [];

  /// ONB-02: whether the resolved provider ends at launch and hands a
  /// graphical installer to the user (macOS-style visual installs).
  bool get interactive => _bool(raw['interactive']) ?? false;
}
