part of 'dev_purposes.dart';

/// Desktop & office roles — slice of the engine catalogue; order mirrors
/// purposes.go and the picker layout.
const _devPurposesDesktop = <DevPurpose>[
  // ── Desktop & office ──
  DevPurpose(
    id: 'office',
    desc: 'libreoffice, mail, browser, pdf export smoke',
    category: PurposeCategory.desktop,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'isolated-browser',
    desc: 'disposable browsing + isolation policy checks',
    category: PurposeCategory.desktop,
  ),
  DevPurpose(
    id: 'creative',
    desc: 'gimp, inkscape, blender, ffmpeg render smokes (4CPU/8G)',
    category: PurposeCategory.desktop,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'audio-production',
    desc: 'ardour, pipewire/jack, audio device checks',
    category: PurposeCategory.desktop,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'gaming',
    desc: 'steam, wine, lutris, vulkan — refuses ready on software GL',
    category: PurposeCategory.desktop,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'game-modding',
    desc: 'lua/luarocks, python, wine, archives, jdk',
    category: PurposeCategory.desktop,
  ),
  DevPurpose(
    id: 'legacy-app',
    desc: 'wine, dosbox, mono — contained legacy runtimes',
    category: PurposeCategory.desktop,
  ),
  DevPurpose(
    id: 'private-comms',
    desc: 'keepassxc, mail, onionshare + isolation checks',
    category: PurposeCategory.desktop,
  ),
  DevPurpose(
    id: 'desktop',
    desc:
        'graphical session — DE + DM + spice agent checks; pair '
        '"Log straight into the desktop" for passwordless entry (4G)',
    category: PurposeCategory.desktop,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'retroarch',
    desc: 'libretro frontend — cores, shaders, saves layout (2G)',
    category: PurposeCategory.desktop,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'game-streaming',
    desc:
        'sunshine gamestream host — AppImage; needs a desktop '
        'session + GPU for real streaming (2G)',
    category: PurposeCategory.desktop,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'kiosk',
    desc: 'locked-down fullscreen browser kiosk/signage (KIOSK_URL, 2G)',
    category: PurposeCategory.desktop,
    minGiB: 2,
    needsEnv: ['KIOSK_URL'],
  ),
  DevPurpose(
    id: 'thin-client',
    desc: 'remmina/freerdp jump-box for rdp/spice/vnc (2G)',
    category: PurposeCategory.desktop,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'broadcast',
    desc: 'obs-studio + ffmpeg streaming/recording host (4CPU/4G)',
    category: PurposeCategory.desktop,
    minCpus: 4,
    minGiB: 4,
  ),

  DevPurpose(
    id: 'cad',
    desc: 'cad design — freecad/openscad/kicad + render probe',
    category: PurposeCategory.desktop,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'photo-edit',
    desc: 'raw photo editing — darktable/rawtherapee/digikam',
    category: PurposeCategory.desktop,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'video-edit',
    desc: 'video editing — kdenlive/shotcut + ffmpeg codecs',
    category: PurposeCategory.desktop,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'macos-apps',
    desc: 'essential macos apps — brew casks firefox/libreoffice/gimp/vlc',
    category: PurposeCategory.desktop,
  ),
];
