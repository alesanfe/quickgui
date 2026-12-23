/// QGUI-P0-020: pure milestone detection for verification boots.
///
/// A verification boot watches the guest's serial output (plus host-side
/// signals the orchestrator feeds in) and advances through the ordered
/// milestone chain firmware → bootloader → kernel → installer/login →
/// desktop. Detection is honest about being best-effort: serial patterns
/// only fire when the guest actually logs to the serial console, so the
/// tracker also accepts out-of-band evidence (QMP runstate, guest-agent
/// responsiveness) the orchestrator observes — each milestone records
/// which source proved it.
///
/// No flutter/dart:io so the whole state machine is unit-testable.
library;

/// Ordered boot milestones. `installer` sits between kernel and login
/// because first-boot media install instead of reaching a login prompt;
/// either one satisfies the "userspace reached" intuition, and the
/// furthest-milestone ordering treats them as alternative rungs.
enum BootMilestone {
  firmware,
  bootloader,
  kernel,
  installer,
  login,
  desktop;

  BootMilestone? get next {
    final i = index + 1;
    return i < BootMilestone.values.length ? BootMilestone.values[i] : null;
  }
}

/// What proved a milestone — serial pattern, QMP runstate transition or
/// guest-agent responsiveness.
enum MilestoneSource { serial, qmp, guestAgent }

/// One detected milestone: when (milliseconds since boot start, supplied
/// by the caller so the tracker stays clock-free), the evidence line or
/// signal, and its source.
class MilestoneHit {
  const MilestoneHit({
    required this.milestone,
    required this.atMs,
    required this.evidence,
    required this.source,
  });

  final BootMilestone milestone;
  final int atMs;
  final String evidence;
  final MilestoneSource source;

  Map<String, dynamic> toJson() => {
    'milestone': milestone.name,
    'atMs': atMs,
    'evidence': evidence,
    'source': source.name,
  };

  factory MilestoneHit.fromJson(Map<String, dynamic> map) => MilestoneHit(
    milestone: BootMilestone.values.byName(map['milestone'] as String),
    atMs: (map['atMs'] as num).toInt(),
    evidence: map['evidence'] as String,
    source: MilestoneSource.values.byName(map['source'] as String),
  );
}

/// Serial-line pattern for one milestone: the first match wins, so the
/// patterns are ordered most-specific first. Matching is
/// case-insensitive substring — serial output varies across distros and
/// a regex-per-distro matrix would rot.
class _Pattern {
  const _Pattern(this.milestone, this.needle);
  final BootMilestone milestone;
  final String needle;
}

const _serialPatterns = <_Pattern>[
  // Bootloader hand-off evidence.
  _Pattern(BootMilestone.bootloader, 'gnu grub'),
  _Pattern(BootMilestone.bootloader, 'grub2'),
  _Pattern(BootMilestone.bootloader, 'systemd-boot'),
  _Pattern(BootMilestone.bootloader, 'isolinux'),
  _Pattern(BootMilestone.bootloader, 'syslinux'),
  _Pattern(BootMilestone.bootloader, 'bootmgfw'),
  _Pattern(BootMilestone.bootloader, 'boot loader'),
  _Pattern(BootMilestone.bootloader, 'loader.conf'),
  // Kernel boot banners — Linux first, then the BSDs.
  _Pattern(BootMilestone.kernel, 'linux version'),
  _Pattern(BootMilestone.kernel, 'kernel command line'),
  _Pattern(BootMilestone.kernel, 'booting the kernel'),
  _Pattern(BootMilestone.kernel, 'freebsd is a registered trademark'),
  _Pattern(BootMilestone.kernel, 'openbsd'),
  _Pattern(BootMilestone.kernel, 'netbsd'),
  // Installer userspace — first-boot media instead of a login path.
  _Pattern(BootMilestone.installer, 'debian-installer'),
  _Pattern(BootMilestone.installer, 'subiquity'),
  _Pattern(BootMilestone.installer, 'anaconda'),
  _Pattern(BootMilestone.installer, 'installer started'),
  _Pattern(BootMilestone.installer, 'installation program'),
  // Login/userspace reached.
  _Pattern(BootMilestone.login, ' login:'),
  _Pattern(BootMilestone.login, 'reached target multi-user'),
  _Pattern(BootMilestone.login, 'cloud-init final'),
  _Pattern(BootMilestone.login, 'welcome to'),
  // Desktop session evidence.
  _Pattern(BootMilestone.desktop, 'reached target graphical'),
  _Pattern(BootMilestone.desktop, 'gnome display manager'),
  _Pattern(BootMilestone.desktop, 'started sddm'),
  _Pattern(BootMilestone.desktop, 'started lightdm'),
  _Pattern(BootMilestone.desktop, 'started gdm'),
];

/// Stateful tracker: feed serial chunks and out-of-band signals, query
/// the furthest milestone reached. Advances monotonically — evidence
/// for an earlier rung arriving late still records (the hit list is
/// the evidence trail) but never regresses the verdict.
class BootMilestoneTracker {
  final _hits = <MilestoneHit>[];
  String _carry = '';

  List<MilestoneHit> get hits => List.unmodifiable(_hits);

  /// Furthest milestone detected so far, null before any evidence.
  BootMilestone? get furthest => _hits.isEmpty ? null : _hits.last.milestone;

  bool _already(BootMilestone m) => _hits.any((h) => h.milestone == m);

  void _record(
    BootMilestone milestone,
    int atMs,
    String evidence,
    MilestoneSource source,
  ) {
    if (_already(milestone)) return;
    _hits.add(
      MilestoneHit(
        milestone: milestone,
        atMs: atMs,
        evidence: evidence.trim(),
        source: source,
      ),
    );
    // Keep the hit list ordered by milestone rank, not detection order —
    // serial lines can arrive after the QMP transition they follow.
    _hits.sort((a, b) => a.milestone.index.compareTo(b.milestone.index));
  }

  /// Ingest a chunk of serial output. Chunks split lines arbitrarily,
  /// so a partial trailing line carries into the next chunk.
  void ingestSerial(String chunk, int atMs) {
    final text = _carry + chunk;
    final lines = text.split('\n');
    _carry = lines.removeLast();
    // Serial output mixes \r\n and bare \r progress rewrites — treat
    // carriage returns as line boundaries too so a prompt rewritten in
    // place still parses.
    for (final raw in lines.expand((l) => l.split('\r'))) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      final lower = line.toLowerCase();
      for (final pat in _serialPatterns) {
        if (lower.contains(pat.needle)) {
          _record(pat.milestone, atMs, line, MilestoneSource.serial);
          break;
        }
      }
    }
  }

  /// The QEMU runstate left prelaunch: firmware code is executing.
  /// This is the only firmware evidence available — neither SeaBIOS
  /// nor OVMF log to the serial line by default.
  void qmpRunning(int atMs) {
    _record(
      BootMilestone.firmware,
      atMs,
      'QMP runstate: running',
      MilestoneSource.qmp,
    );
  }

  /// Guest agent answered a ping: the guest reached userspace with the
  /// agent running — treated as login-level evidence, since the agent
  /// starts late in boot.
  void guestAgentResponsive(int atMs) {
    if (furthest == null || furthest!.index < BootMilestone.login.index) {
      _record(
        BootMilestone.login,
        atMs,
        'guest agent responsive',
        MilestoneSource.guestAgent,
      );
    }
  }

  /// Flush a trailing partial line at end-of-capture so a final prompt
  /// without newline still parses.
  void endOfCapture(int atMs) {
    if (_carry.isNotEmpty) {
      ingestSerial('\n', atMs);
      _carry = '';
    }
  }
}

/// Terminal classification distinguishing host failures from guest
/// failures — the backlog requirement that a verification boot never
/// blames the guest for a QEMU/host problem.
enum BootFailureKind {
  /// The launch itself failed, QEMU died early or never left prelaunch.
  host,

  /// QEMU stayed alive but the guest stalled before the target rung.
  guest,
}

/// The verdict of one verification boot.
class BootVerdict {
  const BootVerdict({
    required this.furthest,
    required this.hits,
    required this.completed,
    required this.cancelled,
    required this.timedOut,
    required this.firmwareRequested,
    this.failureKind,
    this.failureDetail,
  });

  /// Furthest milestone observed — null when nothing was detected.
  final BootMilestone? furthest;
  final List<MilestoneHit> hits;

  /// True when the observation window ran its course (the boot was
  /// given the full duration) — as opposed to cancelled or errored.
  /// The backlog's "does not overwrite the stable verdict until
  /// complete" keys off this flag.
  final bool completed;
  final bool cancelled;
  final bool timedOut;

  /// The firmware the boot was launched with ('bios'/'efi'), recorded
  /// so a later verdict under the other firmware never confuses them.
  final String firmwareRequested;
  final BootFailureKind? failureKind;
  final String? failureDetail;

  /// Milliseconds of the furthest hit, null when nothing was detected.
  int? get furthestAtMs => hits.isEmpty ? null : hits.last.atMs;

  Map<String, dynamic> toJson() => {
    'furthest': furthest?.name,
    'hits': [for (final h in hits) h.toJson()],
    'completed': completed,
    'cancelled': cancelled,
    'timedOut': timedOut,
    'firmware': firmwareRequested,
    if (failureKind != null) 'failureKind': failureKind!.name,
    if (failureDetail != null) 'failureDetail': failureDetail,
  };

  factory BootVerdict.fromJson(Map<String, dynamic> map) => BootVerdict(
    furthest: map['furthest'] == null
        ? null
        : BootMilestone.values.byName(map['furthest'] as String),
    hits: [
      for (final h in (map['hits'] as List).cast<Map<String, dynamic>>())
        MilestoneHit.fromJson(h),
    ],
    completed: map['completed'] as bool,
    cancelled: map['cancelled'] as bool,
    timedOut: map['timedOut'] as bool,
    firmwareRequested: map['firmware'] as String,
    failureKind: map['failureKind'] == null
        ? null
        : BootFailureKind.values.byName(map['failureKind'] as String),
    failureDetail: map['failureDetail'] as String?,
  );
}
