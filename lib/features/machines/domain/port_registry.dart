/// QGUI-P1-044: the backend's cross-instance port registry, surfaced.
/// quickemu-ports keeps reservations in a shared tmpdir keyed by uid —
/// every quickemu/quickgui instance on the host reads the same files,
/// which is what makes the registry global rather than per-process.
library;

/// One registry entry: a port and the owner record
/// `<pid> <timestamp> <instance>` as written by the backend.
class PortReservation {
  const PortReservation({required this.port, this.pid, this.instance = ''});

  final int port;

  /// Owning process id, when the record parses — dead pids are pruned
  /// by the backend itself before listing, so a reservation present
  /// here belongs to a live process.
  final int? pid;

  /// Instance label the reserver recorded (vm name or free form).
  final String instance;
}

/// A contiguous reserved range — the registry supports range
/// reservations for managed networks alongside single ports.
class PortRangeReservation {
  const PortRangeReservation({
    required this.lo,
    required this.hi,
    this.owner = '',
    this.note = '',
  });

  final int lo;
  final int hi;
  final String owner;
  final String note;
}

/// Snapshot of the registry. [supported] false means the backend has
/// no `quickemu-ports` tool (pre-v2 quickemu) — callers must render
/// that as absence of the feature, never as an empty registry.
class PortRegistryState {
  const PortRegistryState({
    required this.supported,
    this.reservations = const [],
    this.ranges = const [],
  });

  final bool supported;
  final List<PortReservation> reservations;
  final List<PortRangeReservation> ranges;
}
