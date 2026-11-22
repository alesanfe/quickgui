/// Guest-family vocabulary shared with quickprovision's `platforms[]`
/// gate on `[[verify]]` checks and `[[provision.commands]]`. Values
/// are the exact strings the engine validates in profile.go — keep
/// in sync with tools/quickprovision.
const guestPlatformIds = <String>[
  'linux',
  'windows',
  'macos',
  'freebsd',
  'openbsd',
  'netbsd',
  'dragonflybsd',
  'routeros',
  'illumos',
  'haiku',
];

/// OS code → platforms[] value. Port of `guestPlatform()` in
/// quickemu/tools/quickprovision/runner_provision.go — the engine
/// decides applicability by code, so the GUI must predict the same
/// mapping or the compatibility badges would lie. Keep both in sync.
String guestPlatformFor(String osCode) {
  final low = osCode.toLowerCase();
  final mapped = osFamilyPlatforms[low];
  if (mapped != null) return mapped;
  if (low.contains('windows')) return 'windows';
  if (low.contains('macos')) return 'macos';
  if (low.contains('solaris') || low.contains('illumos')) {
    return 'illumos';
  }
  if (low.contains('routeros') || low.contains('mikrotik')) {
    return 'routeros';
  }
  // A BSD code not in the map — don't guess which family.
  if (low.contains('bsd')) return 'unknown';
  return 'linux';
}

/// True when [platforms] is empty (the gate is universal) or contains
/// the platform [guestPlatformFor] resolves for [osCode]. Mirrors the
/// engine's `slices.Contains(platforms, guestPlatform(os))` check —
/// "unknown" can never satisfy a declared gate.
bool platformsCompatible(String osCode, List<String> platforms) {
  if (platforms.isEmpty) return true;
  return platforms.contains(guestPlatformFor(osCode));
}

/// Non-Linux catalogue codes and their platform family — everything
/// unlisted falls through to "linux" exactly like the engine's
/// `osFamilies` table (every non-Linux code is enumerated there, so
/// that's a positive identification rather than a default).
const osFamilyPlatforms = <String, String>{
  'mikrotik-chr': 'routeros',
  // BSDs and BSD-derived appliances (pf/OPNsense, *nas, bsdrp are
  // all FreeBSD-based).
  'freebsd': 'freebsd',
  'ghostbsd': 'freebsd',
  'nomadbsd': 'freebsd',
  'furybsd': 'freebsd',
  'midnightbsd': 'freebsd',
  'hardenedbsd': 'freebsd',
  'bastillebsd': 'freebsd',
  'bsdrp': 'freebsd',
  'freenas': 'freebsd',
  'truenas-core': 'freebsd',
  'pfsense': 'freebsd',
  'opnsense': 'freebsd',
  'm0n0wall': 'freebsd',
  't1n1wall': 'freebsd',
  'openbsd': 'openbsd',
  'netbsd': 'netbsd',
  'dragonflybsd': 'dragonflybsd',
  // illumos + Solaris lineage.
  'omnios': 'illumos',
  'smartos': 'illumos',
  'openindiana': 'illumos',
  'tribblix': 'illumos',
  'solaris': 'illumos',
  'illumos': 'illumos',
  'haiku': 'haiku',
  // Exotic non-POSIX guests — no shell dialect the verify atoms can
  // speak. "unknown" matches no platforms[] value, so every gated
  // check resolves honestly to notApplicable.
  'reactos': 'unknown',
  'freedos': 'unknown',
  'plan9': 'unknown',
  '9front': 'unknown',
  '9legacy': 'unknown',
  'harvey': 'unknown',
  'kolibrios': 'unknown',
  'templeos': 'unknown',
  'shrine': 'unknown',
  'minix': 'unknown',
  'beos': 'unknown',
  'gnu-hurd': 'unknown',
  'redoxos': 'unknown',
  'helenos': 'unknown',
  'moros': 'unknown',
  'vinix': 'unknown',
  'jnode': 'unknown',
  'rou2exos': 'unknown',
  'lateralus': 'unknown',
  'asterinas': 'unknown',
  'ponyos': 'unknown',
  'os2warp': 'unknown',
  'syllable': 'unknown',
  'toaruos': 'unknown',
  'sortix': 'unknown',
  'memtest86plus': 'unknown',
  'ipxe': 'unknown',
  'netboot': 'unknown',
  'ventoy': 'unknown',
  'supergrub2': 'unknown',
  'hirens': 'windows', // WinPE — powershell dialect if SSH lands
};
