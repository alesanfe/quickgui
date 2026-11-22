/// Actionable remediation catalog for backend preflight items.
///
/// Maps each prerequisite id to concrete, copyable fix steps per host
/// platform/package-manager. This is the "actionable error catalog" —
/// a missing dependency must never surface as a bare "not found"; it
/// carries the exact command or doc link that resolves it.
library;

import 'backend_preflight.dart';

/// Coarse host package-management family used to pick install commands.
enum PreflightPlatform { debian, fedora, arch, suse, nixos, macos, other }

/// Resolve the package-management family from a PATH probe. Order
/// matters: NixOS has no rpm/dpkg, macOS uses Homebrew, the rest map to
/// their native manager.
PreflightPlatform detectPreflightPlatform({
  required bool isLinux,
  required bool isMacOS,
  required bool hasApt,
  required bool hasDnf,
  required bool hasPacman,
  required bool hasZypper,
  required bool hasNix,
}) {
  if (isMacOS) return PreflightPlatform.macos;
  if (!isLinux) return PreflightPlatform.other;
  if (hasNix) return PreflightPlatform.nixos;
  if (hasDnf) return PreflightPlatform.fedora;
  if (hasPacman) return PreflightPlatform.arch;
  if (hasZypper) return PreflightPlatform.suse;
  if (hasApt) return PreflightPlatform.debian;
  return PreflightPlatform.other;
}

/// Per-tool install command templates keyed by platform. `{pkg}` is the
/// native package name; quickget ships inside the quickemu package.
const Map<String, Map<PreflightPlatform, String>> _toolInstall = {
  'quickemu': {
    PreflightPlatform.debian: 'sudo apt install quickemu',
    PreflightPlatform.fedora: 'sudo dnf install quickemu',
    PreflightPlatform.arch: 'sudo pacman -S quickemu',
    PreflightPlatform.suse: 'sudo zypper install quickemu',
    PreflightPlatform.nixos: 'nix profile install nixpkgs#quickemu',
    PreflightPlatform.macos: 'brew install quickemu',
    PreflightPlatform.other:
        'https://github.com/quickemu-project/quickemu/wiki/01-Installation',
  },
  'quickget': {
    // quickget is bundled with quickemu — installing quickemu covers it.
    PreflightPlatform.debian: 'sudo apt install quickemu',
    PreflightPlatform.fedora: 'sudo dnf install quickemu',
    PreflightPlatform.arch: 'sudo pacman -S quickemu',
    PreflightPlatform.suse: 'sudo zypper install quickemu',
    PreflightPlatform.nixos: 'nix profile install nixpkgs#quickemu',
    PreflightPlatform.macos: 'brew install quickemu',
    PreflightPlatform.other:
        'https://github.com/quickemu-project/quickemu/wiki/01-Installation',
  },
  'qemu-img': {
    PreflightPlatform.debian: 'sudo apt install qemu-utils',
    PreflightPlatform.fedora: 'sudo dnf install qemu-img',
    PreflightPlatform.arch: 'sudo pacman -S qemu-img',
    PreflightPlatform.suse: 'sudo zypper install qemu-img',
    PreflightPlatform.nixos: 'nix profile install nixpkgs#qemu-utils',
    PreflightPlatform.macos: 'brew install qemu',
    PreflightPlatform.other: 'https://www.qemu.org/download/',
  },
  'qemu-system-x86_64': {
    PreflightPlatform.debian: 'sudo apt install qemu-system-x86',
    PreflightPlatform.fedora: 'sudo dnf install qemu-system-x86',
    PreflightPlatform.arch: 'sudo pacman -S qemu-system-x86',
    PreflightPlatform.suse: 'sudo zypper install qemu-x86',
    PreflightPlatform.nixos: 'nix profile install nixpkgs#qemu_kvm',
    PreflightPlatform.macos: 'brew install qemu',
    PreflightPlatform.other: 'https://www.qemu.org/download/',
  },
  'swtpm': {
    PreflightPlatform.debian: 'sudo apt install swtpm',
    PreflightPlatform.fedora: 'sudo dnf install swtpm',
    PreflightPlatform.arch: 'sudo pacman -S swtpm',
    PreflightPlatform.suse: 'sudo zypper install swtpm',
    PreflightPlatform.nixos: 'nix profile install nixpkgs#swtpm',
    PreflightPlatform.macos: 'brew install swtpm',
    PreflightPlatform.other: 'https://github.com/stefanberger/swtpm',
  },
  'spicy': {
    PreflightPlatform.debian: 'sudo apt install spice-client-gtk3',
    PreflightPlatform.fedora: 'sudo dnf install spice-gtk',
    PreflightPlatform.arch: 'sudo pacman -S spice-gtk',
    PreflightPlatform.suse: 'sudo zypper install spice-gtk',
    PreflightPlatform.nixos: 'nix profile install nixpkgs#spice-gtk',
    PreflightPlatform.macos: 'brew install spicegtk',
    PreflightPlatform.other: 'https://www.spice-space.org/download.html',
  },
  'zsync': {
    PreflightPlatform.debian: 'sudo apt install zsync',
    PreflightPlatform.fedora: 'sudo dnf install zsync',
    PreflightPlatform.arch: 'sudo pacman -S zsync',
    PreflightPlatform.suse: 'sudo zypper install zsync',
    PreflightPlatform.nixos: 'nix profile install nixpkgs#zsync',
    PreflightPlatform.macos: 'brew install zsync',
    PreflightPlatform.other: 'https://zsync.moria.org.uk/',
  },
  'socat': {
    PreflightPlatform.debian: 'sudo apt install socat',
    PreflightPlatform.fedora: 'sudo dnf install socat',
    PreflightPlatform.arch: 'sudo pacman -S socat',
    PreflightPlatform.suse: 'sudo zypper install socat',
    PreflightPlatform.nixos: 'nix profile install nixpkgs#socat',
    PreflightPlatform.macos: 'brew install socat',
    PreflightPlatform.other: 'https://www.dest-unreach.org/socat/',
  },
};

/// Install hint used when a URL template (not a shell command) is the
/// right remediation — kept distinct so the UI can render a link.
const String _docsBase =
    'https://github.com/quickemu-project/quickemu/wiki/01-Installation';

/// Build the remediation steps for a missing tool on [p].
/// Returns install command steps plus a fallback docs link for `other`.
List<RemediationStep> remediationForTool(String toolId, PreflightPlatform p) {
  final table = _toolInstall[toolId];
  if (table == null) return const [];
  final target = table[p] ?? table[PreflightPlatform.other]!;
  // URL-looking entries render as links; everything else is a command.
  if (target.startsWith('http')) {
    return [RemediationStep.url('Install guide', target)];
  }
  return [RemediationStep.command('Install $toolId', target)];
}

/// Remediation for the quickemu/quickget backend pair when absent —
/// points at the project install docs and the detected package manager.
List<RemediationStep> backendRemediation(PreflightPlatform p) {
  final steps = <RemediationStep>[
    ...remediationForTool('quickemu', p),
    const RemediationStep.url('Quickemu install guide', _docsBase),
  ];
  // On macOS also cover the "installed via brew but not on PATH" case.
  if (p == PreflightPlatform.macos) {
    steps.add(
      const RemediationStep.note(
        'Add Homebrew to PATH',
        'If installed with Homebrew, ensure /opt/homebrew/bin '
            '(Apple Silicon) or /usr/local/bin (Intel) is on your PATH.',
      ),
    );
  }
  return steps;
}

/// Remediation for KVM / hardware-virtualisation absence.
List<RemediationStep> kvmRemediation() => const [
  RemediationStep.note(
    'Enable hardware virtualization',
    'Enable VT-x/AMD-V (SVM) in firmware/BIOS, then ensure your user '
        'can access /dev/kvm (group kvm or udev rule).',
  ),
];

/// Remediation for the GTK3 runtime the Flutter Linux bundle needs.
List<RemediationStep> gtkRemediation(PreflightPlatform p) {
  final cmd = switch (p) {
    PreflightPlatform.debian =>
      'sudo apt install libgtk-3-0 libblkid1 liblzma5',
    PreflightPlatform.fedora => 'sudo dnf install gtk3 libblkid liblzma',
    PreflightPlatform.arch => 'sudo pacman -S gtk3',
    PreflightPlatform.suse => 'sudo zypper install gtk3',
    PreflightPlatform.nixos =>
      'nix profile install nixpkgs#gtk3 nixpkgs#pkg-config',
    _ => null,
  };
  return [
    if (cmd != null) RemediationStep.command('Install GTK3 runtime', cmd),
    const RemediationStep.url(
      'Flutter Linux desktop requirements',
      'https://docs.flutter.dev/platform-integration/linux/desktop',
    ),
  ];
}
