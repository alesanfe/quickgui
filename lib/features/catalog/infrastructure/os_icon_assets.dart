import 'package:flutter/services.dart';

/// Variant/spelling aliases for the bundled icon set — only entries
/// that genuinely share the family icon (respins, flavours, firmware
/// running the base OS). Branded products (Proxmox, Tails, Qubes…)
/// deliberately get no alias: a wrong logo reads worse than the
/// letter-avatar fallback.
const _osIconAliases = <String, String>{
  'endeavouros': 'endeavoros', // bundled asset spelling
  'arch': 'archlinux',
  'centos': 'centos-stream',
  'rocky': 'rockylinux',
  'fedoracore': 'fedora',
  'lmde': 'linuxmint',
  'mabox': 'manjaro',
  'maboxlinux': 'manjaro',
  'geckolinux': 'opensuse',
  'funtoo': 'gentoo',
  'armbian': 'debian',
  'mobian': 'debian',
  'xebian': 'debian',
  'biebian': 'debian',
  'linuxlite': 'ubuntu',
  'bodhi': 'ubuntu',
  'feren-os': 'ubuntu',
  'rhino-linux': 'ubuntu',
  'linuxfx': 'ubuntu',
  'blissos': 'android',
  'primeos': 'android',
  'openthos': 'android',
  'remixos': 'android',
  'freenas': 'freebsd',
  'xigmanas': 'freebsd',
  'truenas-core': 'freebsd',
  'truenas-scale': 'debian', // SCALE is Debian-based
  'hellosystem': 'freebsd',
  'bsdrp': 'freebsd',
};

/// Resolves the bundled icon asset for an OS or VM-name code:
/// exact match → alias → iterative `-segment` stripping (variant
/// codes like `alma-cloud` or `debian-12` inherit the family icon)
/// → `*buntu*` flavours → `*bsd` systems on FreeBSD.
String? resolveOsIconAsset(Map<String, String> icons, String code) {
  if (icons.containsKey(code)) return icons[code];
  var stem = code;
  while (stem.isNotEmpty) {
    final alias = _osIconAliases[stem];
    if (alias != null && icons.containsKey(alias)) return icons[alias];
    if (icons.containsKey(stem)) return icons[stem];
    final dash = stem.lastIndexOf('-');
    if (dash == -1) break;
    stem = stem.substring(0, dash);
  }
  if (code.contains('buntu') && icons.containsKey('ubuntu')) {
    return icons['ubuntu'];
  }
  if (code.endsWith('bsd') &&
      code != 'netbsd' &&
      icons.containsKey('freebsd')) {
    return icons['freebsd'];
  }
  return null;
}

/// Loads the bundled `assets/icons/quickemu/*.svg` paths keyed by the OS
/// code derived from the filename.
Future<Map<String, String>> loadOsIcons() async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final imagePaths = manifest
      .listAssets()
      .where((String key) => key.contains('icons/quickemu/'))
      .where((String key) => key.contains('.svg'));
  final icons = <String, String>{};
  for (final imagePath in imagePaths) {
    final String filename = imagePath.split('/').last;
    final int dot = filename.lastIndexOf('.');
    final String id = dot == -1 ? filename : filename.substring(0, dot);
    icons[id] = imagePath;
  }
  return icons;
}
