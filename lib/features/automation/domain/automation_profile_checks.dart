// Split out of automation_profile.dart — same domain, same API
// (re-exported by automation_profile.dart so importers don't change).

import 'guest_platforms.dart';

class AutomationCheck {
  const AutomationCheck({
    required this.name,
    this.run = '',
    this.expect = '',
    this.severity = 'required',
    this.timeoutSec = 0,
    this.retries = 0,
    this.needs = const [],
    this.type = 'command',
    this.service = '',
    this.state = '',
    this.path = '',
    this.contains = '',
    this.mode = '',
    this.host = '',
    this.port = 0,
    this.url = '',
    this.package = '',
    this.process = '',
    this.bin = '',
    this.derive = '',
    this.metric = '',
    this.op = '',
    this.metricValue = 0,
    this.platforms = const [],
    this.repair = '',
    this.repairAs = '',
    this.repairLevel = '',
    this.repairRisk = '',
  });

  final String name;
  final String run;
  final String expect;
  final String severity;
  final int timeoutSec;
  final int retries;
  final List<String> needs;

  /// Typed check kinds the engine compiles — "command" uses [run]
  /// verbatim; service/file/port/http carry structured params so the
  /// profile has no shell-escaping hazards.
  final String type;
  final String service;
  final String state;
  final String path;
  final String contains;
  final String mode;
  final String host;
  final int port;
  final String url;

  /// `package` probes cross-distro package presence (dpkg/rpm/apk/
  /// pacman — `expect` can pin a version substring); `process` matches
  /// `pgrep -f <process>`.
  final String package;
  final String process;

  /// `binary` is the presence atom — `command -v <bin>`; the engine
  /// repairs it by installing `bin` when repair_packages is empty.
  /// `derive` names an archetype (tool|service|daemon) the loader
  /// expands into its atomic stack — name is the target, and
  /// bin/package/service override the probed names when they differ.
  final String bin;
  final String derive;

  /// Metric checks — the engine reads a number from the guest and
  /// compares it: [metric] names the reading (cpu-count,
  /// mem-total-mb, mem-avail-mb, disk-free-pct, inode-free-pct,
  /// load1), [op] the comparison, [metricValue] the threshold.
  final String metric;
  final String op;
  final double metricValue;

  /// Guest-family restriction — linux|windows|macos plus the
  /// fine-grained families freebsd|openbsd|netbsd|dragonflybsd|
  /// routeros|illumos|haiku. A mismatch resolves to notApplicable
  /// instead of executing.
  final List<String> platforms;

  /// Repair action — a corrective guest command ([repair]) run after
  /// the check's final failure, re-checked once. [repairAs] `root`
  /// runs it privileged. [repairLevel] gates auto-execution
  /// (empty/`safe-auto` runs; `safe-confirm`/`privileged-confirm`
  /// need `automation.repair_approve`; `manual-only` is reported
  /// only) and [repairRisk] labels the blast radius for the UI.
  final String repair;
  final String repairAs;
  final String repairLevel;
  final String repairRisk;
}

/// Named check bundles for the form's preset selector — each maps to
/// the names the _checks set loads. "custom" is the sentinel for a
/// hand-picked set.
const checkPresets = <String, List<String>>{
  'basic': [
    'vm-running',
    'ssh-port-open',
    'ssh-alive',
    'hostname',
    'network-dns',
  ],
  'standard': [
    'vm-running',
    'ssh-port-open',
    'ssh-alive',
    'hostname',
    'network-dns',
    'root-filesystem-writable',
    'disk-space',
    'machine-id',
    'tools-present',
  ],
  'full': [
    'vm-running',
    'ssh-port-open',
    'ssh-alive',
    'hostname',
    'network-dns',
    'root-filesystem-writable',
    'disk-space',
    'machine-id',
    'tools-present',
    'clock-synchronized',
    'guest-agent-alive',
    'failed-services',
  ],
};

/// Atom names a `type="derive"` marker generates for [target] —
/// mirrors the engine's archetype expansion so the form can warn
/// about collisions before the profile reaches validation.

List<String> deriveCheckNames(String target, String archetype) =>
    switch (archetype) {
      'tool' => ['$target-installed', '$target-runnable'],
      'service' => [
        '$target-running',
        '$target-enabled',
        '$target-no-restart-loop',
      ],
      'daemon' => [
        '$target-installed',
        '$target-runnable',
        '$target-running',
        '$target-enabled',
        '$target-no-restart-loop',
      ],
      'web-service' => [
        '$target-running',
        '$target-enabled',
        '$target-no-restart-loop',
        '$target-listening',
        '$target-responds',
      ],
      'mount' => ['$target-mounted', '$target-writable'],
      _ => const [],
    };

/// Check names each engine `type="preset"` marker expands into —
/// the form uses this to reject a preset marker whose generated
/// names would collide with already-declared checks (the engine
/// treats the collision as a validation error).
const enginePresetChecks = <String, List<String>>{
  'basic': [
    'vm-running',
    'ssh-port-open',
    'ssh-alive',
    'hostname',
    'os-detected',
    'architecture',
    'network-interface-up',
    'default-route',
    'network-dns',
    'clock-synchronized',
    'disk-space',
    'root-filesystem-writable',
    'failed-services',
    'machine-id',
    'guest-agent-alive',
  ],
  'full': [
    'vm-running',
    'ssh-port-open',
    'ssh-alive',
    'hostname',
    'os-detected',
    'architecture',
    'network-interface-up',
    'default-route',
    'network-dns',
    'clock-synchronized',
    'disk-space',
    'root-filesystem-writable',
    'failed-services',
    'machine-id',
    'guest-agent-alive',
    'fqdn',
    'internet-reachable',
    'package-repository',
    'inode-space',
    'cpu-count',
    'memory-total',
    'virtio-drivers',
    'journal-errors',
    'kernel-errors',
    'updates-pending',
    'reboot-required',
    'unexpected-listening-ports',
    'firewall-enabled',
  ],
  // full + the transversal depth layer. Profile-derived names are
  // also listed — they only materialise when the profile declares
  // the value, but warning early beats an engine-side rejection.
  'production': [
    'vm-running',
    'ssh-port-open',
    'ssh-alive',
    'hostname',
    'os-detected',
    'architecture',
    'network-interface-up',
    'default-route',
    'network-dns',
    'clock-synchronized',
    'disk-space',
    'root-filesystem-writable',
    'failed-services',
    'machine-id',
    'guest-agent-alive',
    'fqdn',
    'internet-reachable',
    'package-repository',
    'inode-space',
    'cpu-count',
    'memory-total',
    'virtio-drivers',
    'journal-errors',
    'kernel-errors',
    'updates-pending',
    'reboot-required',
    'unexpected-listening-ports',
    'firewall-enabled',
    'qmp-responsive',
    'ssh-command',
    'sudo-access',
    'ssh-key-installed',
    'ssh-key-auth',
    'ssh-service-active',
    'ssh-host-keys-present',
    'kernel-version',
    'locale',
    'machine-id-unique',
    'ssh-host-keys-distinct',
    'cloud-init-finished',
    'network-ipv4',
    'network-ipv6',
    'gateway-reachable',
    'https-connectivity',
    'dns-reverse',
    'root-expanded',
    'memory-available',
    'swap-present',
    'no-oom-events',
    'boot-complete',
    'uptime-sane',
    'package-index-refresh',
    'security-updates-pending',
    'sudoers-valid',
    'root-ssh-locked',
    'installation-manifest-valid',
    'post-reboot-verify',
    'os-version',
    'timezone',
    'expected-disk-size',
    'requested-packages-installed',
    'snapshot-present',
  ],
};

/// Host-side probes — they run WITHOUT an SSH channel and measure the
/// layers SSH itself depends on, so the graph roots at them: a dead
/// QEMU blocks ssh-port-open instead of producing a second bogus
/// failure, and guest-agent-alive stays honest (warning) even when
/// SSH never came up. Work for every guest OS — the probes never
/// touch a guest shell.
List<AutomationCheck> get _hostChecks => const [
  AutomationCheck(name: 'vm-running', type: 'proc'),
  AutomationCheck(name: 'ssh-port-open', type: 'tcp', needs: ['vm-running']),
  AutomationCheck(
    name: 'guest-agent-alive',
    type: 'qmp',
    severity: 'warning',
    needs: ['vm-running'],
  ),
];

/// The stock verify menu — checks that hold on every unattended path
/// the engine supports. POSIX syntax for Linux guests; PowerShell for
/// Windows (the unattend path installs OpenSSH with PowerShell as the
/// default shell); the host-side probes apply to every OS — they
/// never touch a guest shell. None for visual runs, which end at
/// launch.
///
/// The guest-family branch keys off [guestPlatformFor] — the same
/// code→platform mapping the engine applies — so catalogue codes like
/// `windows-server` or `hirens` (WinPE) land on the right dialect
/// instead of falling through to Linux checks. POSIX-family guests
/// share the stock menu, but every guest-shell check carries the
/// engine's `platforms[]` gate (linuxOnly/posixish, mirroring
/// `verifyPreset` in quickprovision) so Linux-only commands degrade
/// to notApplicable on the BSDs/illumos rather than failing the run.

List<AutomationCheck> defaultChecks({
  required String hostname,
  required String os,
  List<String> packages = const [],
}) {
  const port = ['ssh-port-open'];
  const ssh = ['ssh-alive'];
  // Mirrors verifyPreset's linuxOnly/posixish split — keep in sync
  // with tools/quickprovision/profile_checks.go.
  const posixish = [
    'linux',
    'macos',
    'freebsd',
    'openbsd',
    'netbsd',
    'dragonflybsd',
    'illumos',
  ];
  const linuxOnly = ['linux'];
  final platform = guestPlatformFor(os);
  // macOS runs (recovery + golden) are fully unattended and end in an
  // SSH session like any other guest — they deserve real checks.
  // macOS-native commands only: no /etc/machine-id, getent, systemctl
  // or timedatectl exists there, so the Linux checks would be
  // guaranteed required failures.
  if (platform == 'macos') {
    return [
      ..._hostChecks,
      const AutomationCheck(name: 'ssh-alive', run: 'true', needs: port),
      AutomationCheck(
        name: 'hostname',
        run: 'hostname',
        expect: hostname,
        needs: ssh,
      ),
      const AutomationCheck(
        name: 'os-detected',
        run: 'sw_vers -productName',
        expect: 'macOS',
        needs: ssh,
      ),
      // dscacheutil is the macOS-native resolver — getent does not
      // exist there; a hit proves DNS works end to end.
      const AutomationCheck(
        name: 'network-dns',
        run: 'dscacheutil -q host -a name example.com | grep -q ip_address',
        needs: ssh,
      ),
      const AutomationCheck(
        name: 'root-filesystem-writable',
        run: 'touch /tmp/.qp-write && rm /tmp/.qp-write',
        needs: ssh,
      ),
      const AutomationCheck(
        name: 'disk-space',
        run: r"df -P / | awk 'NR==2 {exit ($5+0 > 90)}'",
        needs: ssh,
      ),
      if (packages.isNotEmpty)
        AutomationCheck(
          name: 'tools-present',
          run: 'command -v ${packages.join(' && command -v ')}',
          needs: ssh,
        ),
    ];
  }
  if (platform == 'windows') {
    return [
      ..._hostChecks,
      const AutomationCheck(name: 'ssh-alive', run: r'$true', needs: port),
      AutomationCheck(
        name: 'hostname',
        run: 'hostname',
        expect: hostname,
        needs: ssh,
      ),
      const AutomationCheck(
        name: 'network-dns',
        run: r'(Resolve-DnsName example.com -ErrorAction SilentlyContinue) -ne $null',
        needs: ssh,
      ),
      // tools-present skipped: winget IDs aren't executable names.
    ];
  }
  return [
    ..._hostChecks,
    const AutomationCheck(
      name: 'ssh-alive',
      run: 'true',
      needs: port,
      platforms: posixish,
    ),
    AutomationCheck(
      name: 'hostname',
      run: 'hostname',
      expect: hostname,
      needs: ssh,
      platforms: posixish,
    ),
    const AutomationCheck(
      name: 'network-dns',
      run: 'getent hosts example.com',
      needs: ssh,
      platforms: linuxOnly,
    ),
    // Root fs accepts a write — catches read-only mounts early.
    const AutomationCheck(
      name: 'root-filesystem-writable',
      run: 'touch /tmp/.qp-write && rm /tmp/.qp-write',
      needs: ssh,
      platforms: posixish,
    ),
    // Root fs above ~90% full breaks updates and provisioning alike.
    const AutomationCheck(
      name: 'disk-space',
      run: r"df -P / | awk 'NR==2 {exit ($5+0 > 90)}'",
      needs: ssh,
      platforms: posixish,
    ),
    // machine-id must exist — clones that share one break SSH host
    // keys and systemd journal identity.
    const AutomationCheck(
      name: 'machine-id',
      type: 'file',
      path: '/etc/machine-id',
      needs: ssh,
      platforms: linuxOnly,
    ),
    const AutomationCheck(
      name: 'clock-synchronized',
      run: 'timedatectl show -p NTPSynchronized --value | grep -q yes',
      severity: 'warning',
      needs: ssh,
      platforms: linuxOnly,
    ),
    const AutomationCheck(
      name: 'failed-services',
      run: r'test -z "$(systemctl --failed --no-legend)"',
      severity: 'warning',
      needs: ssh,
      platforms: linuxOnly,
    ),
    if (packages.isNotEmpty)
      AutomationCheck(
        name: 'tools-present',
        run: 'command -v ${packages.join(' && command -v ')}',
        needs: ssh,
        platforms: posixish,
      ),
  ];
}
