import 'package:quickgui/features/catalog/domain/catalog_metadata.dart';
import 'package:quickgui/features/catalog/domain/os_family.dart';

const catalogPopularCodes = ['ubuntu', 'debian', 'fedora', 'windows', 'macos'];

// ADR-0003: editorial claims expire on a 6-month cadence — observedAt is
// the last curation review, reviewAfter the re-curation horizon.
final _curation = CatalogEvidence(
  source: 'Quickgui curated catalogue; descriptive classification, not execution evidence',
  kind: CatalogEvidenceKind.editorial,
  observedAt: DateTime.utc(2026, 11, 21),
  reviewAfter: DateTime.utc(2027, 5, 21),
);

/// Curated multi-tag classification keyed by quickget catalogue codes.
///
/// Each key is a space-separated list of taxonomy tag ids; each value is
/// the space-separated list of system codes carrying them. Membership is
/// derived from upstream descriptions (info.json) and well-known distro
/// lineage — codes absent from every group keep `metadata-incomplete`.
///
/// `base` claims name the concrete upstream lineage (bare ids: `debian`,
/// `ubuntu`, `arch`, `freebsd`, …) and a system may carry several when
/// ancestry is direct — `ubuntu` implies `debian` transitively (see
/// [curatedCatalogMetadata]). `*-based` ids are gone: the lineage name
/// itself is the tag.
const _groups = <String, String>{
  // ── Base / lineage ────────────────────────────────────────────────
  // Debian lineage (direct derivatives; Ubuntu products get debian
  // transitively through the ubuntu → debian rule).
  'debian': 'debian debian-edu debian-cloud devuan knoppix kali tails parrotsec mxlinux antix lmde deepin peppermint peppermintos bunsenlabs crunchbang++ sparky-linux sparkylinux spirallinux refracta siduction grml freedombox proxmox-ve proxmox-backup-server proxmox-mail-gateway proxmox-datacenter-manager openmediavault turnkey turnkeylinux raspberrypios-desktop armbian dietpi canaima hamonikr gparted-live clonezilla whonix kicksecure cuerdos makulu nemesis neptune netrunner pureos q4os rebeccablackos robolinux septor solydxk subgraph syslinuxos xebian hannahmontana drbl dragonos pardus blankon freespire minino mobian esfera recreomatic lernstick biebian amogos eznixos endless truenas-scale umbrelos vyos steamos gnulinex primtux educaandos kurumin',
  // Ubuntu lineage: Ubuntu products and Ubuntu derivatives. Every member
  // also receives `debian` via the transitive rule.
  'ubuntu': 'ubuntu ubuntu-server ubuntu-cloud ubuntu-core ubuntu-budgie ubuntu-mate ubuntu-unity ubuntucinnamon ubuntudde ubuntukylin ubuntustudio ubuntusway ubuntuce kubuntu lubuntu xubuntu edubuntu popos linuxfx wubuntu zorin linuxmint linuxlite elementary bodhi kde-neon kdeneon tuxedo-os feren-os backbox trisquel wattos lxle pinguy voyager blackbuntu cyborghawk nodezero predator-os mangaka uwuntu rhino-linux vanillaos ultimate-edition nova openkylin mofolinux mythbuntu openartist zentyal galliumos guadalinex maxlinux molinux loc-os apodio extix caelinux biglinux matriux kaspersky-rescue rescatux redo-rescue boot-repair caine tsurugi emmabuntus tinkeros vicibox osgeolive linkat lliurex vitalinux guadalinexedu gecos linuxlite drauger-os life kdelinux clearndr',
  // Arch lineage.
  'arch': 'archlinux arch-linux-gui archbang archcraft archman archstrike arch-cloud manjaro garuda endeavouros cachyos blackarch parabola rebornos instantos ctlos crystal-linux athenaos omarchy antergos bbqlinux hefftorlinux kiro nyarch graphite ezarcher nwg-shell mabox maboxlinux systemrescue blendos',
  // Fedora lineage.
  'fedora': 'fedora fedora-cloud fedora-coreos fedoracore gnomeos vanillaos qubes nobara bazzite ultramarine risios bosslinux nst fuduntu',
  // RHEL-compatible lineage.
  'rhel': 'alma alma-cloud rockylinux rocky-cloud eurolinux springdale oraclelinux centos centos-stream centos-stream-cloud anolis opencloudos openeuler tencentos securityonion koozali openfiler',
  'suse': 'opensuse opensuse-cloud opensuse-microos opensuse-slowroll geckolinux kamarada grommunio regataos harvester',
  'gentoo': 'gentoo calculate-linux funtoo pentoo',
  'slackware': 'slackware salix slackel slint zenwalk porteus slax wifislack',
  'alpine': 'alpine alpine-cloud postmarketos',
  'void': 'void',
  'nixos': 'nixos abora',
  'mandriva': 'openmandriva mageia pclinuxos rosa rosalinux',
  // BSD lineages.
  'freebsd': 'freebsd ghostbsd pfsense truenas-core freenas xigmanas furybsd hardenedbsd opnsense nomadbsd midnightbsd hellosystem bsdrp dragonflybsd bastillebsd chimeraos daphile m0n0wall t1n1wall',
  'openbsd': 'openbsd',
  'netbsd': 'netbsd',
  'illumos': 'openindiana omnios smartos tribblix',
  'android-open-source-project': 'android',
  'android-x86': 'android-x86 openthos',
  'lineageos': 'blissos remixos galliumos',
  'chromiumos': 'openfyde',
  'buildroot': 'haos lakka libreelec batocera',
  'openwrt': 'openwrt',
  'xen': 'xcp-ng qubes',
  'proxmox': 'proxmox-ve proxmox-backup-server proxmox-mail-gateway proxmox-datacenter-manager',
  // Self-references: the product IS the lineage root.
  'debian-edu': 'debian-edu',
  'kubuntu': 'kubuntu',
  'xubuntu': 'xubuntu',
  'lubuntu': 'lubuntu',
  'ubuntu-mate': 'ubuntu-mate',
  'ubuntu-budgie': 'ubuntu-budgie',
  'ubuntu-studio': 'ubuntu-studio ubuntustudio',
  'ubuntu-unity': 'ubuntu-unity',
  'ubuntu-cinnamon': 'ubuntu-cinnamon ubuntuce ubuntucinnamon',
  'ubuntu-server': 'ubuntu-server',
  'ubuntu-core': 'ubuntu-core',
  'pop-os': 'popos',
  'elementary-os': 'elementary',
  'zorin-os': 'zorin',
  'linux-mint': 'linuxmint',
  'mx-linux': 'mxlinux',
  'antix': 'antix',
  'devuan': 'devuan',
  'knoppix': 'knoppix',
  'kali': 'kali',
  'postmarketos': 'postmarketos',
  'manjaro': 'manjaro mabox maboxlinux',
  'endeavour-os': 'endeavouros',
  'artix': 'artixlinux',
  'garuda': 'garuda',
  'cachyos': 'cachyos',
  'blackarch': 'blackarch',
  'parabola': 'parabola',
  'archlinux': 'archlinux',
  'alma-linux': 'alma alma-cloud',
  'rocky-linux': 'rockylinux rocky-cloud',
  'oracle-linux': 'oraclelinux',
  'centos': 'centos',
  'centos-stream': 'centos-stream centos-stream-cloud',
  'opensuse': 'opensuse opensuse-cloud',
  'opensuse-microos': 'opensuse-microos',
  'opensuse-slowroll': 'opensuse-slowroll',
  'fedora-coreos': 'fedora-coreos fedoracore',
  'calculate-linux': 'calculate-linux',
  'funtoo': 'funtoo',
  'pentoo': 'pentoo',
  'salix': 'salix',
  'slackel': 'slackel',
  'zenwalk': 'zenwalk',
  'porteus': 'porteus',
  'slax': 'slax',
  'puppy-linux': 'puppylinux',
  'fatdog64': 'fatdog64',
  'tiny-core': 'tinycore',
  'corepure64': 'corepure64',
  'solus': 'solus',
  'guix-system': 'guix',
  'openmandriva': 'openmandriva',
  'mageia': 'mageia',
  'rosa-linux': 'rosa rosalinux',
  'pclinuxos': 'pclinuxos',
  'hardenedbsd': 'hardenedbsd',
  'nomadbsd': 'nomadbsd',
  'ghostbsd': 'ghostbsd',
  'dragonflybsd': 'dragonflybsd',
  'omnios': 'omnios',
  'smartos': 'smartos',
  'openindiana': 'openindiana tribblix',
  '9front': '9front',
  '9legacy': '9legacy',
  'beos': 'beos',
  'haiku': 'haiku',
  'freedos': 'freedos',
  'windows-nt': 'windows',
  'windows-server': 'windows-server',
  'windows-pe': 'hirens',
  'macos': 'macos macos-golden',
  'blissos': 'blissos',
  'primeos': 'primeos',
  'remixos': 'remixos',
  // Originals: independent upstreams and from-scratch systems.
  'independent': 'kaos gobolinux crux aerynos altlinux aosc azurelinux chimeralinux dahliaos dragora mocaccinoos openmamba paldo pisilinux sortix t2sde amazonlinux coreos flatcar photonos rancheros kairos taloslinux k3os 4mlinux adelie cirros dban drweb dynebolic endian finnix flatcar justbrowsing memtest86plus metamorphose mikrotik-chr minikube minios netboot ploplinux redoxos smoothwall supergrub2 syllable ventoy zimaos opencloudos openeuler tencentos anolis easynas ipfire',
  'from-scratch': 'easyos cervus templeos kolibrios toaruos ponyos moros asterinas helenos jnode fiwix vinix rou2exos lateralus sculpt-os redoxos shrine sortix',
  'original': 'os2warp minix reactos gnu-hurd',

  // ── Purpose ───────────────────────────────────────────────────────
  'desktop general-purpose': 'ubuntu debian fedora archlinux opensuse linuxmint popos manjaro zorin elementary garuda endeavouros cachyos mxlinux deepin mageia solus freebsd ghostbsd haiku reactos windows macos plan9 9front 9legacy harvey beos openindiana tribblix syllable toaruos os2warp amogos kolibrios templeos shrine biglinux blankon bosslinux chimeralinux dahliaos dragora easyos gnomeos graphite hannahmontana hefftorlinux jatayuos kdelinux kiro makulu mangaka maxlinux metamorphose nemesis neptune netrunner nitrux nova nyarch openmamba paldo pardus pureos q4os rebeccablackos rhino-linux robolinux solydxk syslinuxos ultimate-edition uwuntu vanillaos xebian 4mlinux abora adelie aerynos antergos aosc azurelinux bbqlinux blendos cervus cuerdos ezarcher fatdog64 freespire life loc-os mabox maboxlinux minino minios mobian mocaccinoos mofolinux molinux osgeolive peropesis pisilinux postmarketos regataos septor slitaz t2sde tinkeros alpine altlinux anolis arch-linux-gui archbang archcraft archman armbian artixlinux biebian bunsenlabs calculate-linux canaima centos crunchbang++ crux crystal-linux ctlos devuan dietpi eurolinux extix eznixos fedoracore feren-os funtoo furybsd galliumos geckolinux gentoo gnulinex gobolinux guadalinex guix hamonikr hardenedbsd hellosystem instantos kamarada kaos kdeneon knoppix kubuntu kurumin lernstick linuxfx linuxlite lmde macos-golden midnightbsd nixos nobara nomadbsd nwg-shell omarchy opencloudos openeuler openfyde openkylin openmandriva opensuse-microos opensuse-slowroll parabola pclinuxos peppermint peppermintos pinguy porteus raspberrypios-desktop rebornos recreomatic refracta risios rosa rosalinux salix siduction slackel slackware slint sparkylinux spirallinux springdale tencentos trisquel turnkeylinux tuxedo-os ubuntu-budgie ubuntu-core ubuntu-mate ubuntu-unity ubuntuce ubuntucinnamon ubuntudde ubuntukylin ubuntusway ultramarine void voyager wattos wubuntu xubuntu zenwalk academix astralinux avlinux',
  'server': 'ubuntu-server debian alma rockylinux oraclelinux centos-stream freebsd openbsd netbsd nethserver yunohost koozali zentyal windows-server omnios anolis centos eurolinux springdale opencloudos openeuler tencentos amazonlinux easynas',
  'general-purpose': 'redoxos ponyos asterinas helenos moros vinix jnode rou2exos lateralus freedos gnu-hurd crux guix sortix cervus kaos gobolinux aerynos altlinux aosc azurelinux chimeralinux dahliaos dragora easyos gnomeos mocaccinoos openmamba paldo pisilinux t2sde amazonlinux fedoracore adelie alpine archlinux artixlinux void nixos slackware solus gentoo funtoo calculate-linux crux slitaz damn-small-linux peropesis minios tinycore corepure64 cirros finnix ploplinux macos-golden',
  'minimal': 'tinycore damn-small-linux peropesis minios slitaz kolibrios fiwix templeos alpine void',
  'lightweight': 'loc-os minino nemesis q4os fatdog64 slitaz emmabuntus peropesis drbl freedos fiwix os2warp syllable kolibrios ploplinux crunchbang++ antix salix zenwalk',
  'legacy-hardware': 'antix tinycore damn-small-linux puppylinux slax lubuntu lxle bodhi loc-os minino nemesis q4os fatdog64 slitaz emmabuntus peropesis drbl freedos fiwix os2warp syllable kolibrios',
  'education': 'debian-edu edubuntu primtux educaandos linkat lliurex vitalinux gecos guadalinexedu academix endless emmabuntus biglinux blankon maxlinux molinux metamorphose pardus grommunio minix fiwix gnulinex life',
  'children': 'primtux',
  'mobile': 'mobian postmarketos android android-x86 blissos primeos remixos openthos galliumos',
  'kiosk': 'justbrowsing',
  'scientific': 'caelinux dragonos osgeolive t2sde',
  'multimedia': 'beos avlinux ubuntustudio dynebolic apodio openartist',
  'creative': 'apodio openartist ubuntustudio dynebolic',
  'audio-production': 'apodio avlinux daphile ubuntustudio dynebolic',
  'video-production': 'apodio openartist avlinux ubuntustudio',
  'gaming': 'batocera lakka steamos chimeraos bazzite drauger-os regataos primeos remixos vicibox nobara',
  'media-center': 'libreelec daphile mythbuntu lakka',
  'cloud cloud-image': 'alma-cloud alpine-cloud arch-cloud centos-stream-cloud debian-cloud fedora-cloud opensuse-cloud rocky-cloud ubuntu-cloud cirros amazonlinux azurelinux',
  'security pentesting': 'kali parrotsec blackarch pentoo backbox archstrike athenaos backtrack wifislack matriux blackbuntu cyborghawk nodezero predator-os extix',
  'security hardened': 'kicksecure subgraph astralinux',
  'security digital-forensics': 'caine tsurugi',
  'security network-security monitoring incident-response':
      'securityonion clearndr nst',
  'security isolation compartmentalization': 'qubes',
  'privacy anonymity': 'tails whonix septor subgraph mofolinux',
  'rescue disk-cloning backup': 'clonezilla rescuezilla redo-rescue drbl',
  'rescue partitioning': 'gparted-live',
  'rescue boot-repair': 'boot-repair supergrub2',
  'rescue recovery': 'systemrescue rescatux grml finnix hirens ploplinux',
  'secure-erase': 'dban shredos',
  'memory-test diagnostics': 'memtest86plus',
  'antivirus rescue': 'kaspersky-rescue drweb',
  'boot-manager': 'ventoy supergrub2',
  'network-boot': 'ipxe netboot drbl',
  'installation-media': 'ipxe netboot ventoy',
  'nas storage': 'truenas-core truenas-scale openmediavault xigmanas freenas easynas openfiler zimaos',
  'san': 'openfiler',
  'firewall router network-appliance': 'pfsense opnsense openwrt smoothwall t1n1wall m0n0wall ipfire endian koozali clearndr vyos',
  'router network-appliance': 'mikrotik-chr vyos bsdrp openwrt',
  'virtualization hypervisor':
      'xcp-ng proxmox-ve ovirt-node bastillebsd easyos harvester vicibox',
  'virtualization monitoring': 'proxmox-datacenter-manager',
  'backup-server backup': 'proxmox-backup-server',
  'telephony': 'freepbx elastix issabel vicibox',
  'home-server iot': 'haos umbrelos cervus sortix zimaos',
  'self-hosting home-server':
      'yunohost freedombox zimaos grommunio cervus sortix umbrelos',
  'container-host': 'fedora-coreos flatcar endless vanillaos abora easyos sortix bastillebsd coreos photonos rancheros kairos taloslinux k3os',
  'kubernetes': 'taloslinux k3os harvester minikube',
  'embedded': 'armbian dietpi postmarketos raspberrypios-desktop openeuler tencentos haos',
  'iot': 'ubuntu-core haos',
  'enterprise':
      'zentyal grommunio pardus bosslinux astralinux koozali openfiler',
  'experimental': 'asterinas sculpt-os helenos moros vinix jnode fiwix rou2exos lateralus redoxos easyos dahliaos',
  'historical':
      'plan9 templeos beos os2warp fedoracore coreos athenaos antergos',
  'portable': 'porteus slax finnix ploplinux',
  'diagnostics': 'memtest86plus ipxe netboot ventoy supergrub2 dban shredos',
  'regional-use': 'cuerdos guadalinex gnulinex linkat lliurex vitalinux canaima hamonikr loc-os maxlinux molinux nova blankon pardus pisilinux jatayuos bosslinux astralinux altlinux openkylin biglinux kurumin',
  'multilingual': 'debian ubuntu fedora archlinux opensuse linuxmint popos',

  // ── Release / installation model ──────────────────────────────────
  'rolling-release': 'archlinux gentoo void manjaro garuda endeavouros cachyos blackarch opensuse-slowroll aosc rhino-linux vanillaos abora aerynos blendos antergos kiro graphite nixos guix artixlinux',
  'immutable image-based': 'fedora-coreos flatcar endless vanillaos abora bazzite blendos easyos aerynos',
  'immutable': 'fedora-coreos flatcar endless vanillaos abora easyos bazzite blendos aerynos',
  'atomic': 'fedora-coreos flatcar endless vanillaos abora easyos bazzite blendos aerynos opensuse-microos',
  'immutable transactional': 'opensuse-microos',
  'declarative': 'nixos guix abora',
  'source-based': 'gentoo funtoo calculate-linux pentoo t2sde crux',
  'ostree': 'endless vanillaos',
  'non-systemd': 'artixlinux void dragora alpine postmarketos devuan',

  // ── Language / regional ───────────────────────────────────────────
  'spanish regional-distribution': 'cuerdos guadalinex gnulinex linkat lliurex vitalinux canaima hamonikr loc-os maxlinux molinux nova',
  'russian regional-distribution': 'altlinux astralinux',
  'chinese regional-distribution': 'openkylin',
  'portuguese regional-distribution': 'biglinux kurumin',
  'regional-distribution': 'cuerdos guadalinex gnulinex linkat lliurex vitalinux canaima hamonikr loc-os maxlinux molinux nova blankon pardus pisilinux jatayuos bosslinux astralinux altlinux openkylin biglinux kurumin',

  // ── Desktop environment (system-level default/primary DE) ─────────
  'gnome': 'ubuntu edubuntu ubuntu-studio ubuntustudio zorin feren-os trisquel wattos blackbuntu cyborghawk nodezero predator-os mangaka uwuntu rhino-linux ultimate-edition nova mofolinux mythbuntu openartist guadalinex maxlinux molinux apodio extix nemesis netrunner pureos rebeccablackos robolinux syslinuxos xebian hannahmontana makulu gnomeos aerynos tails whonix kicksecure subgraph parrotsec debian-edu educaandos gnulinex linkat lliurex vitalinux guadalinexedu gecos caelinux biglinux matriux emmabuntus tinkeros vicibox life tuxedo-os',
  'kde-plasma': 'kubuntu kde-neon kdeneon tuxedo-os nitrux kaos aosc kiro neptune kdelinux life',
  'xfce':
      'xubuntu backbox voyager linuxlite peppermint peppermintos kali archman',
  'lxqt': 'lubuntu',
  'lxde': 'lxle pinguy raspberrypios-desktop',
  'mate': 'ubuntu-mate life',
  'budgie': 'ubuntu-budgie solus',
  'cinnamon': 'linuxmint ubuntu-cinnamon ubuntuce ubuntucinnamon lmde bbqlinux',
  'unity': 'ubuntu-unity',
  'deepin-desktop': 'deepin ubuntudde',
  'pantheon': 'elementary',
  'cosmic': 'popos',
  'moksha': 'bodhi',
  'sway': 'ubuntusway nwg-shell',
  'hyprland': 'omarchy',
  'openbox': 'bunsenlabs crunchbang++ mabox maboxlinux archbang',
  'phosh': 'mobian postmarketos',
  'android-interface':
      'android android-x86 blissos primeos remixos openthos galliumos',
  'chromeos-interface': 'openfyde',
  'macos-aqua': 'macos macos-golden',
  'windows-shell': 'windows windows-server reactos hirens',
  'haiku-desktop': 'haiku',
  'custom-desktop': 'beos plan9 9front 9legacy harvey os2warp kolibrios toaruos ponyos templeos shrine redoxos helenos dynebolic metamorphose',
  'gamescope': 'steamos chimeraos drauger-os',
  'web-interface': 'proxmox-ve proxmox-backup-server proxmox-mail-gateway proxmox-datacenter-manager xcp-ng openmediavault truenas-scale truenas-core freenas xigmanas easynas zimaos turnkey turnkeylinux yunohost nethserver elastix issabel freepbx koozali openfiler grommunio haos umbrelos mikrotik-chr openwrt ipfire pfsense opnsense m0n0wall t1n1wall smoothwall endian zentyal',
  'kiosk-interface': 'justbrowsing',
  'cli-only': 'alpine tinycore corepure64 fiwix jnode minix memtest86plus dban shredos drweb kaspersky-rescue clonezilla ipxe netboot ventoy supergrub2 daphile sortix cervus 4mlinux minios moros rou2exos lateralus vinix peropesis dietpi armbian vyos bsdrp smartos omnios freedos rescatux',
  'headless': 'ubuntu-core alpine-cloud arch-cloud alma-cloud rocky-cloud centos-stream-cloud debian-cloud fedora-cloud opensuse-cloud ubuntu-cloud fedora-coreos flatcar coreos photonos rancheros kairos taloslinux k3os minikube amazonlinux azurelinux opencloudos openeuler tencentos anolis springdale cirros easyos zentyal clearndr ovirt-node opensuse-microos',
  'desktop-agnostic': 'nixos guix archlinux gentoo funtoo calculate-linux pentoo crux void slackware salix slackel slint zenwalk porteus slax puppylinux fatdog64 damn-small-linux slitaz peropesis q4os antix mxlinux devuan deepin zorin fedora centos-stream centos oraclelinux alma rockylinux eurolinux scientific-linux opensuse opensuse-slowroll geckolinux kamarada regataos dragonflybsd freebsd netbsd openbsd ghostbsd nomadbsd midnightbsd hellosystem furybsd hardenedbsd openindiana tribblix systemrescue finnix ploplinux rescatux redo-rescue boot-repair rescuezilla gparted-live caine tsurugi qubes whonix kicksecure subgraph tails parrotsec debian-edu primtux osgeolive vicibox openmamba paldo pisilinux chimeralinux dahliaos dragora easyos aerynos astralinux avlinux adelie academix',
  'multiple-desktops': 'debian ubuntu-server fedora debian-edu primtux antix mxlinux devuan caine parrotsec securityonion clearndr nst debian-edu',

  // ── Audience ──────────────────────────────────────────────────────
  'beginner-friendly home-users no-technical-knowledge-required': 'linuxmint zorin elementary bodhi kde-neon kdeneon tuxedo-os feren-os lxle pinguy voyager linuxlite backbox trisquel wattos deepin peppermint peppermintos',
  'home-users personal-users': 'zimaos umbrelos easynas truenas-scale truenas-core freenas xigmanas openmediavault turnkey turnkeylinux yunohost freedombox grommunio nethserver haos cervus sortix',
  'power-users advanced linux-knowledge-required': 'archlinux gentoo void nixos guix artixlinux slackware alpine crux funtoo calculate-linux t2sde',
  'expert': 'archlinux gentoo void nixos guix artixlinux alpine',
  'developers programming-knowledge-required':
      'vinix lateralus jnode fiwix moros rou2exos asterinas ultramarine t2sde',
  'devops-engineers site-reliability-engineers cloud-administrators': 'fedora-coreos flatcar coreos rancheros photonos kairos easyos sortix bastillebsd opensuse-microos',
  'kubernetes-administrators': 'taloslinux k3os harvester minikube',
  'sysadmins': 'ubuntu-server debian alma rockylinux oraclelinux centos-stream freebsd openbsd netbsd nethserver yunohost koozali zentyal windows-server omnios proxmox-backup-server proxmox-datacenter-manager proxmox-mail-gateway nst securityonion clearndr',
  'network-administrators networking-knowledge-required': 'mikrotik-chr vyos openwrt smoothwall t1n1wall m0n0wall ipfire endian koozali clearndr pfsense opnsense bsdrp proxmox-mail-gateway',
  'storage-administrators': 'truenas-scale truenas-core freenas xigmanas openmediavault easynas zimaos openfiler',
  'virtualization-administrators virtualization-knowledge-required':
      'xcp-ng proxmox-ve ovirt-node bastillebsd easyos vicibox',
  'it-support help-desk partitioning-knowledge-required': 'clonezilla rescuezilla redo-rescue drbl gparted-live boot-repair supergrub2 ventoy systemrescue rescatux finnix ploplinux dban shredos memtest86plus ipxe netboot hirens',
  'penetration-testers red-teamers security-professionals security-knowledge-required': 'kali parrotsec blackarch pentoo backbox archstrike athenaos backtrack wifislack matriux blackbuntu cyborghawk nodezero predator-os securityonion clearndr nst extix astralinux',
  'forensic-analysts law-enforcement auditors': 'caine tsurugi',
  'incident-responders security-professionals': 'securityonion clearndr nst',
  'privacy-users': 'tails whonix septor subgraph mofolinux',
  'teachers university-students secondary-school-students vocational-students': 'debian-edu edubuntu primtux educaandos linkat lliurex vitalinux gecos guadalinexedu academix endless emmabuntus biglinux blankon maxlinux molinux gnulinex life',
  'children families primary-school-students': 'primtux',
  'gamers couch-gaming retro-gamers': 'batocera lakka steamos chimeraos drauger-os bazzite regataos vicibox primeos remixos',
  'content-creators': 'avlinux apodio openartist ubuntustudio dynebolic',
  'audio-engineers musicians':
      'avlinux apodio daphile ubuntustudio dynebolic openartist',
  'video-editors animators': 'avlinux apodio openartist ubuntustudio',
  'designers artists': 'apodio openartist',
  'scientists researchers engineers': 'caelinux dragonos osgeolive t2sde',
  'researchers research-grade':
      'asterinas sculpt-os helenos moros vinix jnode fiwix rou2exos lateralus',
  'hobbyists enthusiasts': 'kolibrios templeos toaruos ponyos sortix shrine redoxos moros helenos 4mlinux jnode fiwix vinix rou2exos lateralus sculpt-os asterinas',
  'legacy-hardware-users': 'antix tinycore damn-small-linux puppylinux slax lubuntu lxle bodhi loc-os minino nemesis q4os fatdog64 slitaz emmabuntus peropesis drbl freedos fiwix os2warp syllable kolibrios',
  'mobile-users': 'mobian postmarketos android android-x86 blissos primeos remixos openthos galliumos',
  'single-board-computers embedded-devices':
      'armbian dietpi postmarketos raspberrypios-desktop',
  'virtual-machines cloud-instances': 'alma-cloud alpine-cloud arch-cloud centos-stream-cloud debian-cloud fedora-cloud opensuse-cloud rocky-cloud ubuntu-cloud cirros',
  'large-enterprise': 'zentyal grommunio pardus bosslinux astralinux koozali openfiler tencentos openeuler opencloudos anolis',
  'security-beginners': 'kali parrotsec backbox matriux',
};

CatalogSystemMetadata curatedCatalogMetadata(String code) {
  final claims = <CatalogClaim>[
    CatalogClaim('unknown-status', _curation),
    CatalogClaim('download-untested', _curation),
    CatalogClaim('quickemu-untested', _curation),
    CatalogClaim('automation-untested', _curation),
    for (final entry in _groups.entries)
      if (entry.value.split(' ').contains(code))
        for (final tag in entry.key.split(' ')) CatalogClaim(tag, _curation),
    if (catalogPopularCodes.contains(code)) CatalogClaim('popular', _curation),
  ];
  final covered = _groups.values.any(
    (group) => group.split(' ').contains(code),
  );
  if (!covered) {
    claims.add(CatalogClaim('metadata-incomplete', _curation));
  }
  // Ubuntu derives from Debian: any system carrying the `ubuntu` lineage
  // claim also carries `debian` unless it already has it.
  if (claims.any((c) => c.tag == 'ubuntu') &&
      !claims.any((c) => c.tag == 'debian')) {
    claims.add(CatalogClaim('debian', _curation));
  }
  return CatalogSystemMetadata(
    family: osFamilyFor(code),
    claims: List.unmodifiable(claims),
    ranking: catalogPopularCodes.contains(code)
        ? CatalogRanking(
            reason: 'Editorial quick-start selection; not download telemetry',
            evidence: _curation,
          )
        : null,
  );
}
