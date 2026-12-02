/// ONB-03: best-effort guest_os guess from an imported image/ISO
/// filename ("ubuntu-24.04-desktop.iso" → "linux"). Covers the common
/// quickget family names; unknown names return null so the caller can
/// leave the conf key unset rather than write a wrong guess.
library;

/// guest_os is a COARSE category, not the catalog OS name — the
/// launcher only recognises linux/linux_old, windows(-server), macos,
/// the BSDs and a handful of specials; quickget's guestFor maps every
/// Linux distro to 'linux'. Values below mirror that vocabulary —
/// catalog names like 'ubuntu' or 'qubes-os' are NOT valid guest_os
/// values and would trigger the "not a recognised guest_os" warning.
const _osHints = <String, String>{
  // Linux families — every distro collapses to 'linux' (guestFor's
  // default for anything outside its special table).
  'ubuntu': 'linux',
  'xubuntu': 'linux',
  'kubuntu': 'linux',
  'lubuntu': 'linux',
  'ubuntumate': 'linux',
  'ubuntu-mate': 'linux',
  'ubuntu-budgie': 'linux',
  'ubuntu-core': 'linux',
  'ubuntu-server': 'linux',
  'ubuntu-touch': 'linux',
  'ubuntu-unity': 'linux',
  'ubuntuce': 'linux',
  'ubuntucinnamon': 'linux',
  'ubuntudde': 'linux',
  'ubuntukylin': 'linux',
  'ubuntustudio': 'linux',
  'ubuntusway': 'linux',
  'edubuntu': 'linux',
  'wubuntu': 'linux',
  'fedora': 'linux',
  'debian': 'linux',
  'arch': 'linux',
  'archlinux': 'linux',
  'archbang': 'linux',
  'archcraft': 'linux',
  'archman': 'linux',
  'archstrike': 'linux',
  'blackarch': 'linux',
  'manjaro': 'linux',
  'opensuse': 'linux',
  'opensuse-tumbleweed': 'linux',
  'opensuse-leap': 'linux',
  'opensuse-aeon': 'linux',
  'opensuse-microos': 'linux',
  'opensuse-slowroll': 'linux',
  'centos': 'linux',
  'centos-stream': 'linux',
  'rocky': 'linux',
  'alma': 'linux',
  'alpine': 'linux',
  'mint': 'linux',
  'linuxmint': 'linux',
  'pop': 'linux',
  'popos': 'linux',
  'elementary': 'linux',
  'zorin': 'linux',
  'kali': 'linux',
  'nixos': 'linux',
  'void': 'linux',
  'gentoo': 'linux',
  'slackware': 'linux',
  'slackel': 'linux',
  'solus': 'linux',
  'endeavouros': 'linux',
  'garuda': 'linux',
  'cachyos': 'linux',
  'deepin': 'linux',
  'oraclelinux': 'linux',
  'omarchy': 'linux',
  'truenas': 'linux',
  'proxmox': 'linux',
  'tails': 'linux',
  'qubes': 'linux',
  'slax': 'linux',
  'tinycore': 'linux',
  'cirros': 'linux',
  'mikrotik': 'linux',
  'ezarcher': 'linux',
  'eznixos': 'linux',
  'finnix': 'linux',
  'mobian': 'linux',
  'nyarch': 'linux',
  'peppermint': 'linux',
  'peppermintos': 'linux',
  'phoenix-os': 'linux',
  'tencentos': 'linux',
  'whonix': 'linux',
  'minix': 'linux',
  // Windows family — the launcher distinguishes windows-server
  // (eval/Server SKUs) from plain windows.
  'windows-server': 'windows-server',
  'windows': 'windows',
  'win10': 'windows',
  'win11': 'windows',
  'windows10': 'windows',
  'windows11': 'windows',
  'windowsserver': 'windows',
  // macOS family.
  'macos': 'macos',
  'ventura': 'macos',
  'sonoma': 'macos',
  'sequoia': 'macos',
  // BSDs — guestFor keeps the BSD name as guest_os (ghostbsd maps to
  // freebsd, openindiana to solaris).
  'freebsd': 'freebsd',
  'ghostbsd': 'freebsd',
  'openbsd': 'openbsd',
  'netbsd': 'netbsd',
  'dragonflybsd': 'dragonflybsd',
  // Specials the launcher recognises by name.
  'reactos': 'reactos',
  'haiku': 'haiku',
  'kolibri': 'kolibrios',
  'kolibrios': 'kolibrios',
  'batocera': 'batocera',
  'templeos': 'templeos',
  'solaris': 'solaris',
  'openindiana': 'solaris',
  'freedos': 'freedos',
  // Compound names that appear as a single filename token — listed as
  // keys so matching stays token-exact instead of prefix-based.
  'rockylinux': 'linux',
  'almalinux': 'linux',
  'kalilinux': 'linux',
  'elementaryos': 'linux',
  'zorinos': 'linux',
  'slackware64': 'linux',
  'macosx': 'macos',
  'macosserver': 'macos',
};

/// Ordered longer-first so "linuxmint" beats "mint" style prefixes.
String? guessGuestOs(String filename) {
  final base = filename
      .split('/')
      .last
      .toLowerCase()
      .replaceAll(RegExp(r'\.(iso|img|qcow2|vdi|vmdk|vhdx|raw)$'), '')
      .replaceAll(RegExp(r'[_.\s!]+'), '-');
  if (base.isEmpty) return null;
  final tokens = base.split('-');
  final keys = _osHints.keys.toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  // Token-exact or dash-boundary prefix only — a bare startsWith would
  // guess 'tails' for tailscale, 'popos' for popcorn, 'archlinux' for
  // archer. Compound names (rockylinux, slackware64, pop!-os,
  // windows-server) are covered by dedicated keys and the separators
  // normalised above.
  for (final k in keys) {
    if (tokens.contains(k) || base == k || base.startsWith('$k-')) {
      return _osHints[k];
    }
  }
  return null;
}
