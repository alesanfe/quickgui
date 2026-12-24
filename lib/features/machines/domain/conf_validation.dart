/// Semantic validation for quickemu conf key/value maps (QGUI-P0-027).
///
/// The line-format check (`key="value"`) already guards the editor's
/// save path; this layer validates what the values MEAN — the letter
/// of the backlog: CPU/RAM/disk-exists/firmware/arch/ports/MAC/paths/
/// boot-order/bootable-media/duplicate-devices/resource-limits/safe
/// quoting. The domain stays io-free: host facts and path existence
/// arrive injected in [ConfValidationFacts], assembled by the caller.
///
/// Every issue carries a machine-readable [ConfIssue.code] plus
/// interpolation params — presentation composes the translated string
/// (the application/domain layers cannot reach `context.t`). Severity
/// policy: **error** = the machine will not boot or the value is
/// malformed (save deserves blocking); **warning** = suspicious but
/// possibly intentional (save deserves a confirmation, not a veto).
library;

import 'vm_sorting.dart' show parseCpuCores, parseSizeMb;

enum ConfIssueSeverity { error, warning }

class ConfIssue {
  const ConfIssue(this.severity, this.code, {this.key, this.params = const []});

  final ConfIssueSeverity severity;

  /// Machine-readable identifier — presentation switches on it to
  /// compose the translated message.
  final String code;

  /// The conf key the issue concerns, when one exists.
  final String? key;

  /// Interpolation values for the message template.
  final List<String> params;

  @override
  String toString() => '$severity $code($key, $params)';
}

/// Host/VM facts the validator cannot know without leaving the domain.
/// Everything is nullable — absent facts skip their check rather than
/// failing closed.
class ConfValidationFacts {
  const ConfValidationFacts({
    this.hostCores,
    this.hostRamMb,
    this.pathExists,
    this.vmDir,
    this.homeDirectory,
    this.pathIsSymlink,
  });

  /// Logical host CPUs — for the "more cores than the host" warning.
  final int? hostCores;

  /// Host RAM in MiB — for the overcommit warning.
  final int? hostRamMb;

  /// Existence probe for guest-visible paths (disk/iso/img/…). Paths
  /// are passed exactly as written in the conf — the caller resolves
  /// relative ones against the VM directory first.
  final bool Function(String path)? pathExists;

  /// The VM directory — used to resolve relative paths before probing.
  final String? vmDir;

  /// The user's home directory — share-safety classification needs it
  /// to recognise the home root and the credential directories under
  /// it. Absent → home-based checks skip rather than fail closed.
  final String? homeDirectory;

  /// Symlink probe for share paths — a share that is a symlink may
  /// resolve somewhere the user did not mean to expose. Same
  /// resolution contract as [pathExists].
  final bool Function(String path)? pathIsSymlink;
}

/// Keys whose values are filesystem paths the guest cannot boot
/// without. `disk_size` is NOT one — it is a creation template size.
const _pathKeys = {
  'disk_img',
  'iso',
  'img',
  'floppy',
  'fixed_iso',
  'unattended_iso',
  'kernel',
  'initrd',
  'boot_esp',
  'resume_from',
};

/// Boolean-style keys — anything but the documented on/off spellings
/// is very likely a typo the backend silently treats as off.
const _boolKeys = {
  'efi',
  'secureboot',
  'tpm',
  'gl',
  'balloon',
  'iothreads',
  'preallocation',
  'disk_compress',
  'disk_encrypt',
  'gpu_passthrough',
  'ignore_tsc_warning',
  'qga',
  'sandbox',
  'sound_duplex',
  'ssh_access',
  'vsock',
  'mq',
};

/// `display` values the backend switch recognises — anything else is
/// almost certainly a typo, but only a warning: backend versions add
/// values faster than this list should chase them.
const _displayValues = {'spice', 'sdl', 'gtk', 'vnc', 'none', 'cocoa'};

/// `boot`/`boot_order` values — the boot-order letter of the backlog.
const _bootValues = {
  'efi',
  'legacy',
  'c',
  'd',
  'n',
  'cdrom',
  'disk',
  'network',
  'menu',
};

/// Architectures the backend can launch.
const _archValues = {'x86_64', 'aarch64'};

/// Validates [entries] (conf key → raw unquoted value) and returns
/// every issue found, ordered errors-first then by key for a stable
/// presentation. Empty/absent keys are mostly fine — quickemu has
/// defaults for everything; validation targets *wrong* values, not
/// missing ones — except bootable media, whose absence makes the
/// machine unstartable by construction.
List<ConfIssue> validateConfEntries(
  Map<String, String> entries, {
  ConfValidationFacts facts = const ConfValidationFacts(),
}) {
  final issues = <ConfIssue>[];

  String? stripQuotes(String? raw) {
    if (raw == null) return null;
    final t = raw.trim();
    if (t.length >= 2 && t.startsWith('"') && t.endsWith('"')) {
      return t.substring(1, t.length - 1);
    }
    return t;
  }

  String? val(String key) => stripQuotes(entries[key]);

  // --- cpu_cores: positive integer; warning past the host count. ---
  final coresRaw = val('cpu_cores');
  if (coresRaw != null) {
    final cores = parseCpuCores(coresRaw);
    if (cores == null) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.error,
          'cpu_cores.invalid',
          key: 'cpu_cores',
          params: [coresRaw],
        ),
      );
    } else {
      final host = facts.hostCores;
      if (host != null && cores > host) {
        issues.add(
          ConfIssue(
            ConfIssueSeverity.warning,
            'cpu_cores.overcommit',
            key: 'cpu_cores',
            params: ['$cores', '$host'],
          ),
        );
      }
    }
  }

  // --- ram: parseable size; overcommit + floor warnings. ---
  final ramRaw = val('ram');
  if (ramRaw != null) {
    final mb = parseSizeMb(ramRaw);
    if (mb == null || mb <= 0) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.error,
          'ram.invalid',
          key: 'ram',
          params: [ramRaw],
        ),
      );
    } else {
      final host = facts.hostRamMb;
      if (host != null && mb > host) {
        issues.add(
          ConfIssue(
            ConfIssueSeverity.warning,
            'ram.overcommit',
            key: 'ram',
            params: ['$mb', '$host'],
          ),
        );
      }
      if (mb < 128) {
        // Nothing boots usefully in under 128M — even tiny iso
        // installers want more. Warning: embedded guests exist.
        issues.add(
          ConfIssue(
            ConfIssueSeverity.warning,
            'ram.too_low',
            key: 'ram',
            params: ['$mb'],
          ),
        );
      }
    }
  }

  // --- disk_size: parseable size when present (creation template). ---
  final diskSizeRaw = val('disk_size');
  if (diskSizeRaw != null && parseSizeMb(diskSizeRaw) == null) {
    issues.add(
      ConfIssue(
        ConfIssueSeverity.error,
        'disk_size.invalid',
        key: 'disk_size',
        params: [diskSizeRaw],
      ),
    );
  }

  // --- path keys: the file must exist when referenced. Relative paths
  // resolve against the VM directory (quickemu's own convention). ---
  final probe = facts.pathExists;
  if (probe != null) {
    for (final key in _pathKeys) {
      final raw = val(key);
      if (raw == null || raw.isEmpty) continue;
      if (!probe(raw)) {
        // Warning, not error: the probe sees the host as it is NOW —
        // a disk on an unmounted external drive is a correct config
        // the check cannot see, and the user editing an unrelated key
        // must not be held hostage by it.
        issues.add(
          ConfIssue(
            ConfIssueSeverity.warning,
            'path.missing',
            key: key,
            params: [raw],
          ),
        );
      }
    }
  }

  // --- bootable media: without disk_img, iso or img there is nothing
  // to boot — the launcher demands one of them. `disk_size` alone is
  // a template, not media. ---
  final hasDisk = (val('disk_img') ?? '').isNotEmpty;
  final hasIso = (val('iso') ?? '').isNotEmpty;
  final hasImg = (val('img') ?? '').isNotEmpty;
  // kernel+initrd direct boot is a legitimate media-less path, and a
  // template conf mid-creation is a valid transient state — warning.
  final hasKernel = (val('kernel') ?? '').isNotEmpty;
  if (!hasDisk && !hasIso && !hasImg && !hasKernel) {
    issues.add(const ConfIssue(ConfIssueSeverity.warning, 'boot.no_media'));
  }

  // --- arch: closed vocabulary. ---
  final arch = val('arch');
  if (arch != null && arch.isNotEmpty && !_archValues.contains(arch)) {
    issues.add(
      ConfIssue(
        ConfIssueSeverity.warning,
        'arch.unknown',
        key: 'arch',
        params: [arch],
      ),
    );
  }

  // --- display: known values, warning-only. ---
  final display = val('display');
  if (display != null &&
      display.isNotEmpty &&
      !_displayValues.contains(display)) {
    issues.add(
      ConfIssue(
        ConfIssueSeverity.warning,
        'display.unknown',
        key: 'display',
        params: [display],
      ),
    );
  }

  // --- boot / boot_order: known ordering vocabulary, warning-only. ---
  for (final key in ['boot', 'boot_order']) {
    final v = val(key);
    if (v == null || v.isEmpty) continue;
    final parts = v.split(RegExp(r'[,\s]+')).where((x) => x.isNotEmpty);
    final unknown = parts.where((x) => !_bootValues.contains(x)).toList();
    if (unknown.isNotEmpty) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.warning,
          'boot_order.unknown',
          key: key,
          params: [unknown.join(', ')],
        ),
      );
    }
  }

  // --- ports: integer in the unprivileged range; cross-key duplicates
  // are the duplicate-devices letter (two devices cannot share a host
  // port). ---
  final portOwners = <int, String>{};
  for (final key in ['spice_port', 'ssh_port']) {
    final raw = val(key);
    if (raw == null || raw.isEmpty) continue;
    final port = int.tryParse(raw);
    if (port == null || port < 1024 || port > 65535) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.error,
          'port.invalid',
          key: key,
          params: [raw],
        ),
      );
      continue;
    }
    final owner = portOwners[port];
    if (owner != null) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.error,
          'port.duplicate',
          key: key,
          params: [raw, owner],
        ),
      );
    } else {
      portOwners[port] = key;
    }
  }

  // --- monitor/serial share the unix socket path pattern; identical
  // socket types are fine, the port rule above covers the numeric
  // collision class. ---

  // --- MAC address: both spellings exist in the wild (`macaddr` is
  // the canonical key; `mac_addr` is read by some backend versions). ---
  final macRe = RegExp(r'^[0-9a-fA-F]{2}(:[0-9a-fA-F]{2}){5}$');
  for (final key in ['macaddr', 'mac_addr']) {
    final v = val(key);
    if (v != null && v.isNotEmpty && !macRe.hasMatch(v)) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.error,
          'mac.invalid',
          key: key,
          params: [v],
        ),
      );
    }
  }

  // --- width/height: positive integers when present. ---
  for (final key in ['width', 'height']) {
    final raw = val(key);
    if (raw == null || raw.isEmpty) continue;
    final n = int.tryParse(raw);
    if (n == null || n <= 0) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.error,
          'dimension.invalid',
          key: key,
          params: [raw],
        ),
      );
    }
  }

  // --- boolean keys: warn on spellings the backend treats as "off"
  // without a word — the classic silent-misconfiguration trap. ---
  const boolSpellings = {'on', 'off', 'true', 'false', 'yes', 'no', '1', '0'};
  for (final key in _boolKeys) {
    final v = val(key);
    if (v != null && v.isNotEmpty && !boolSpellings.contains(v.toLowerCase())) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.warning,
          'bool.spelling',
          key: key,
          params: [v],
        ),
      );
    }
  }

  // --- firmware coherence: secureboot without efi is a no-op the
  // backend cannot honour — the firmware letter of the backlog. ---
  final efi = (val('efi') ?? '').toLowerCase();
  final secureboot = (val('secureboot') ?? '').toLowerCase();
  const truthy = {'on', 'true', 'yes', '1'};
  if (truthy.contains(secureboot) && !truthy.contains(efi)) {
    issues.add(
      const ConfIssue(
        ConfIssueSeverity.error,
        'firmware.secureboot_needs_efi',
        key: 'secureboot',
      ),
    );
  }

  // --- safe quoting: the editor parses raw text where quotes matter,
  // but entries arrive already decomposed — the check applies to the
  // raw line form. Values with unquoted whitespace would make bash
  // `source` split them: detect values that LOOK like they needed
  // quotes but did not have them (impossible here — the parser strips
  // them), so instead flag values with embedded double quotes, which
  // break the key="value" round-trip when re-serialised. ---
  for (final e in entries.entries) {
    final raw = e.value;
    if (raw.contains('"') &&
        !(raw.trim().startsWith('"') && raw.trim().endsWith('"'))) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.warning,
          'quoting.embedded_quote',
          key: e.key,
        ),
      );
    }
  }

  // --- extra_args is untrusted input appended verbatim to the QEMU
  // command line (QGUI-P0-039): most flags are tuning, but a handful
  // reach OUT of the guest — host filesystem mounts, device
  // passthrough, host file writes, raw host disk access. Warning
  // severity, not error: they can be intentional — that is what the
  // field exists for — but the user confirms them with open eyes
  // instead of discovering them from a cryptic QEMU failure or, worse,
  // never noticing at all. ---
  final extraArgs = val('extra_args');
  if (extraArgs != null && extraArgs.isNotEmpty) {
    // (code, patterns) — first match wins per hazard class so one
    // class produces one issue no matter how often it recurs.
    const hazards = <String, List<String>>{
      'extra_args.host_mount': ['-virtfs', '-fsdev', 'virtio-9p', '-virtfsd'],
      'extra_args.host_device': [
        'usb-host',
        '-usbdevice',
        'vfio',
        'pci-assign',
        'pci-passthrough',
      ],
      'extra_args.host_write': [
        '-chardev file',
        '-serial file:',
        '-parallel file:',
      ],
      'extra_args.host_disk': [
        '-drive',
        '-hda',
        '-hdb',
        '-hdc',
        '-hdd',
        '/dev/',
      ],
      'extra_args.host_net': ['-netdev tap', '-net tap'],
    };
    hazards.forEach((code, patterns) {
      final hit = patterns.firstWhere(extraArgs.contains, orElse: () => '');
      if (hit.isNotEmpty) {
        issues.add(
          ConfIssue(
            ConfIssueSeverity.warning,
            code,
            key: 'extra_args',
            params: [hit],
          ),
        );
      }
    });
  }

  // --- share paths (QGUI-P1-046): public_dir plus every entry of the
  // share_dirs / share_in_dirs lists. A share exposes host files to
  // the guest with the VM's read-write access, so the path deserves
  // scrutiny the boot-path keys do not: existence, symlinks that may
  // resolve somewhere unintended, and sensitive locations — the home
  // root, system roots and credential directories. Everything here is
  // warning-tier by the severity policy: the machine boots fine, and
  // a deliberate power-user share stays possible behind the
  // confirmation. ---
  final sharePaths = <(String, String)>[]; // (key, path)
  final publicDir = val('public_dir');
  if (publicDir != null && publicDir.isNotEmpty) {
    sharePaths.add(('public_dir', publicDir));
  }
  for (final key in const ['share_dirs', 'share_in_dirs']) {
    final raw = val(key);
    if (raw == null) continue;
    for (final entry in raw.split(RegExp(r'\s+'))) {
      if (entry.isNotEmpty) sharePaths.add((key, entry));
    }
  }
  String normShare(String raw) {
    var s = raw.trim().replaceAll(r'\', '/');
    while (s.length > 1 && s.endsWith('/')) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  const systemRoots = {
    '/',
    '/etc',
    '/usr',
    '/bin',
    '/sbin',
    '/var',
    '/boot',
    '/lib',
    '/lib64',
    '/root',
    '/proc',
    '/sys',
    '/dev',
    '/home',
    '/System',
    '/private',
  };
  const credentialDirs = {'.ssh', '.gnupg', '.aws', '.azure', '.kube'};
  final home = facts.homeDirectory;
  final homeNorm = home == null || home.isEmpty ? null : normShare(home);
  for (final (key, rawPath) in sharePaths) {
    final path = normShare(rawPath);
    if (path.isEmpty) continue;
    // Sensitive-location classification is pure string logic — it
    // runs whether or not the path currently exists.
    if (systemRoots.contains(path) ||
        RegExp(r'^[A-Za-z]:$').hasMatch(path) ||
        RegExp(r'^[A-Za-z]:/(Windows|Program Files( \(x86\))?|Users)$')
            .hasMatch(path)) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.warning,
          'share.system_root',
          key: key,
          params: [rawPath],
        ),
      );
    } else if (homeNorm != null && path == homeNorm) {
      issues.add(
        ConfIssue(
          ConfIssueSeverity.warning,
          'share.home_root',
          key: key,
          params: [rawPath],
        ),
      );
    } else if (homeNorm != null) {
      final rel = path.startsWith('$homeNorm/')
          ? path.substring(homeNorm.length + 1)
          : null;
      if (rel != null && credentialDirs.contains(rel)) {
        issues.add(
          ConfIssue(
            ConfIssueSeverity.warning,
            'share.credentials',
            key: key,
            params: [rawPath],
          ),
        );
      }
    }
    final exists = facts.pathExists;
    if (exists != null && !exists(rawPath)) {
      // Same reasoning as the boot-path keys — an unmounted drive is
      // a correct config the probe cannot see.
      issues.add(
        ConfIssue(
          ConfIssueSeverity.warning,
          'share.missing',
          key: key,
          params: [rawPath],
        ),
      );
    } else {
      final symlink = facts.pathIsSymlink;
      if (symlink != null && symlink(rawPath)) {
        issues.add(
          ConfIssue(
            ConfIssueSeverity.warning,
            'share.symlink',
            key: key,
            params: [rawPath],
          ),
        );
      }
    }
  }

  // Stable presentation: errors first, then by key/code.
  int rank(ConfIssue i) => i.severity == ConfIssueSeverity.error ? 0 : 1;
  issues.sort((a, b) {
    final r = rank(a) - rank(b);
    if (r != 0) return r;
    final k = (a.key ?? '').compareTo(b.key ?? '');
    return k != 0 ? k : a.code.compareTo(b.code);
  });
  return issues;
}
