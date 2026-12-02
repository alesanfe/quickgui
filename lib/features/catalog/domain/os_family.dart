/// Coarse OS family used for the catalogue row tag and search —
/// `linux` is the default (the catalogue is overwhelmingly
/// Linux-based); the tables below pull out the non-Linux families.
enum OsFamily {
  linux,
  windows,
  macos,
  bsd,
  freebsd,
  openbsd,
  netbsd,
  dragonflybsd,
  android,
  dos,
  illumos,
  solaris,
  unix,
  plan9,
  haiku,
  beos,
  reactos,
  minix,
  hurd,
  redox,
  freestanding,
  experimental,
  firmware,
  hypervisor,
  appliance,
  utility,
  chromiumos,
  other;

  String get tagId => switch (this) {
    experimental => 'research-os',
    hypervisor => 'hypervisor-os',
    appliance => 'appliance-os',
    hurd => 'gnu-hurd',
    freestanding => 'freestanding-os',
    _ => name,
  };
}

const _freebsdCodes = {
  'bsdrp',
  'pfsense',
  'opnsense',
  'm0n0wall',
  't1n1wall',
  'truenas-core',
  'freenas',
  'xigmanas',
  'hellosystem',
  'ghostbsd',
  'furybsd',
  'hardenedbsd',
  'nomadbsd',
  'midnightbsd',
  'bastillebsd',
  'chimeraos',
  'daphile',
};

const _chromiumosCodes = {'openfyde'};

const _androidCodes = {
  'android',
  'android-x86',
  'blissos',
  'galliumos',
  'lineageos',
  'phoenix-os',
  'primeos',
  'openthos',
  'remixos',
};

/// Bootable tools and rescue media — useful installs that are not
/// really "an OS to daily-drive".
const _utilityCodes = {
  'memtest86plus',
  'ipxe',
  'netboot',
  'ventoy',
  'supergrub2',
  'boot-repair',
  'clonezilla',
  'gparted-live',
  'dban',
  'rescatux',
  'rescuezilla',
  'systemrescue',
  'hirens',
  'shredos',
  'drweb',
  'kaspersky-rescue',
  'ploplinux',
};

/// Standalone non-Linux systems — Plan 9 descendants, hobby/research
/// kernels, Solaris/illumos and DOS-era platforms.
const _otherCodes = {
  '9front',
  '9legacy',
  'plan9',
  'harvey',
  'haiku',
  'beos',
  'reactos',
  'kolibrios',
  'templeos',
  'sortix',
  'toaruos',
  'redoxos',
  'sculpt-os',
  'helenos',
  'minix',
  'gnu-hurd',
  'syllable',
  'moros',
  'vinix',
  'jnode',
  'fiwix',
  'os2warp',
  'shrine',
  'rou2exos',
  'ponyos',
  'asterinas',
  'openindiana',
  'omnios',
  'smartos',
  'tribblix',
};

OsFamily osFamilyFor(String code) {
  final special = <OsFamily, Set<String>>{
    OsFamily.windows: {'hirens'},
    OsFamily.linux: {
      'boot-repair',
      'clonezilla',
      'gparted-live',
      'dban',
      'rescatux',
      'rescuezilla',
      'systemrescue',
      'shredos',
      'drweb',
      'kaspersky-rescue',
      'ploplinux',
    },
    OsFamily.illumos: {'openindiana', 'omnios', 'smartos', 'tribblix'},
    OsFamily.plan9: {'plan9', '9front', '9legacy', 'harvey'},
    OsFamily.haiku: {'haiku'},
    OsFamily.beos: {'beos'},
    OsFamily.reactos: {'reactos'},
    OsFamily.minix: {'minix'},
    OsFamily.hurd: {'gnu-hurd'},
    OsFamily.redox: {'redoxos'},
    OsFamily.freestanding: {
      'kolibrios',
      'toaruos',
      'ponyos',
      'templeos',
      'shrine',
    },
    OsFamily.experimental: {
      'asterinas',
      'sculpt-os',
      'helenos',
      'moros',
      'vinix',
      'jnode',
      'fiwix',
      'rou2exos',
    },
    OsFamily.other: {'os2warp', 'syllable'},
  };
  for (final entry in special.entries) {
    if (entry.value.contains(code)) return entry.key;
  }
  if (code == 'windows' || code.startsWith('windows-')) {
    return OsFamily.windows;
  }
  if (code == 'macos' || code.startsWith('macos-')) return OsFamily.macos;
  if (_chromiumosCodes.contains(code)) return OsFamily.chromiumos;
  if (code == 'openbsd') return OsFamily.openbsd;
  if (code == 'netbsd') return OsFamily.netbsd;
  if (code == 'dragonflybsd') return OsFamily.dragonflybsd;
  if (code == 'freebsd') return OsFamily.freebsd;
  if (_freebsdCodes.contains(code)) return OsFamily.freebsd;
  if (code.endsWith('bsd')) return OsFamily.bsd;
  if (_androidCodes.contains(code)) return OsFamily.android;
  if (code.endsWith('dos') || code == 'msdos') return OsFamily.dos;
  if (_utilityCodes.contains(code)) return OsFamily.utility;
  if (_otherCodes.contains(code)) return OsFamily.other;
  return _linuxCodes.contains(code) ? OsFamily.linux : OsFamily.other;
}

final Set<String> _linuxCodes =
    '''
4mlinux abora academix adelie aerynos alma alma-cloud alpine alpine-cloud altlinux amazonlinux amogos anolis antergos antix aosc apodio arch-cloud arch-linux-gui archbang archcraft archlinux archman archstrike armbian artixlinux astralinux athenaos avlinux azurelinux backbox backtrack batocera bazzite bbqlinux biebian biglinux blackarch blackbuntu blankon blendos bodhi bosslinux bunsenlabs cachyos caelinux caine calculate-linux canaima centos centos-stream centos-stream-cloud cervus chimeralinux chimeraos cirros clearndr clonezilla coreos crunchbang++ crux crystal-linux ctlos cuerdos cyborghawk dahliaos damn-small-linux daphile debian debian-cloud debian-edu deepin devuan dietpi dragonos dragora drauger-os drbl drweb dynebolic easynas easyos edubuntu educaandos elastix elementary emmabuntus endeavouros endian endless esfera eurolinux extix ezarcher eznixos fatdog64 fedora fedora-cloud fedora-coreos fedoracore feren-os finnix flatcar freedombox freepbx fuduntu funtoo garuda geckolinux gecos gentoo gnomeos gnulinex gobolinux gparted-live graphite grml grommunio guadalinex guadalinexedu guix hamonikr hannahmontana haos harvester hefftorlinux instantos ipfire issabel jatayuos justbrowsing k3os kairos kali kamarada kaos kaspersky-rescue kdelinux kdeneon kicksecure kiro knoppix koozali kubuntu kurumin lakka lateralus lernstick libreelec life linkat linuxfx linuxlite linuxmint lliurex lmde loc-os lubuntu lxle mabox maboxlinux mageia makulu mangaka manjaro matriux maxlinux metamorphose mikrotik-chr minikube minino minios mobian mocaccinoos mofolinux molinux mxlinux mythbuntu nemesis neptune nethserver netrunner nitrux nixos nobara nodezero nova nst nwg-shell nyarch omarchy openartist opencloudos openeuler openfiler openfyde openkylin openmamba openmandriva openmediavault opensuse opensuse-aeon opensuse-cloud opensuse-microos opensuse-slowroll openwrt oraclelinux osgeolive ovirt-node paldo parabola pardus parrotsec pclinuxos pentoo peppermint peppermintos peropesis photonos pinguy pisilinux ploplinux popos porteus postmarketos predator-os primtux proxmox-backup-server proxmox-datacenter-manager proxmox-mail-gateway proxmox-ve puppylinux pureos q4os qubes rancheros raspberrypios-desktop rebeccablackos rebornos recreomatic redo-rescue refracta regataos rescuezilla rhino-linux risios robolinux rocky-cloud rockylinux rosa rosalinux sailfish-x86 salix securityonion septor shredos siduction slackel slackware slax slint slitaz smoothwall solus solydxk sparkylinux spirallinux springdale steamos subgraph syslinuxos systemrescue t2sde tails taloslinux tencentos tinkeros tinycore trisquel truenas-scale tsurugi turnkey turnkeylinux tuxedo-os ubuntu ubuntu-budgie ubuntu-cloud ubuntu-core ubuntu-mate ubuntu-server ubuntu-touch ubuntu-unity ubuntuce ubuntucinnamon ubuntudde ubuntukylin ubuntustudio ubuntusway ultimate-edition ultramarine umbrelos uwuntu vanillaos vicibox vitalinux void voyager vyos wattos whonix webos-ose wifislax wubuntu xcp-ng xebian xubuntu yunohost zentyal zenwalk zimaos zorin
'''
        .split(RegExp(r'\s+'))
        .where((id) => id.isNotEmpty)
        .toSet();
