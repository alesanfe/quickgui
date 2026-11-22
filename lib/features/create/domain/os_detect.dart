/// ONB-03: best-effort guest_os guess from an imported image/ISO
/// filename ("ubuntu-24.04-desktop.iso" → "ubuntu"). Covers the common
/// quickget family names; unknown names return null so the caller can
/// leave the conf key unset rather than write a wrong guess.
library;

const _osHints = <String, String>{
  'ubuntu': 'ubuntu',
  'xubuntu': 'ubuntu',
  'kubuntu': 'ubuntu',
  'lubuntu': 'ubuntu',
  'ubuntumate': 'ubuntu',
  'ubuntu-mate': 'ubuntu',
  'fedora': 'fedora',
  'debian': 'debian',
  'arch': 'archlinux',
  'archlinux': 'archlinux',
  'manjaro': 'manjaro',
  'opensuse': 'opensuse',
  'opensuse-tumbleweed': 'opensuse',
  'opensuse-leap': 'opensuse',
  'centos': 'centos-stream',
  'rocky': 'rockylinux',
  'alma': 'almalinux',
  'alpine': 'alpine',
  'mint': 'linuxmint',
  'linuxmint': 'linuxmint',
  'pop': 'popos',
  'popos': 'popos',
  'elementary': 'elementary',
  'zorin': 'zorin',
  'kali': 'kali',
  'windows': 'windows',
  'win10': 'windows',
  'win11': 'windows',
  'freebsd': 'freebsd',
  'openbsd': 'openbsd',
  'netbsd': 'netbsd',
  'nixos': 'nixos',
  'void': 'void',
  'gentoo': 'gentoo',
  'slackware': 'slackware',
  'solus': 'solus',
  'endeavouros': 'endeavouros',
  'garuda': 'garuda',
  'cachyos': 'cachyos',
  'macos': 'macos',
  'ventura': 'macos',
  'sonoma': 'macos',
  'sequoia': 'macos',
  'reactos': 'reactos',
  'haiku': 'haiku',
  'kolibri': 'kolibrios',
  'batocera': 'batocera',
  'truenas': 'truenas-core',
  'proxmox': 'proxmox-ve',
  'tails': 'tails',
  'qubes': 'qubes-os',
};

/// Ordered longer-first so "linuxmint" beats "mint" style prefixes.
String? guessGuestOs(String filename) {
  final base = filename
      .split('/')
      .last
      .toLowerCase()
      .replaceAll(RegExp(r'\.(iso|img|qcow2|vdi|vmdk|vhdx|raw)$'), '')
      .replaceAll(RegExp(r'[_.\s]+'), '-');
  if (base.isEmpty) return null;
  final tokens = base.split('-');
  final keys = _osHints.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final k in keys) {
    if (tokens.contains(k) || base.startsWith(k)) {
      return _osHints[k];
    }
  }
  return null;
}
