part of 'dev_purposes.dart';

/// Game-server roles — slice of the engine catalogue; order mirrors
/// purposes.go and the picker layout.
const _devPurposesGameServers = <DevPurpose>[
  // ── Game servers ──
  // SteamCMD depots land under $HOME; each role drops a start.sh the
  // operator launches — provisioning verifies install/config, the
  // port checks stay warnings until the server actually runs.
  DevPurpose(
    id: 'steamcmd',
    desc: 'steamcmd client — anonymous-login provider for game servers',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'minecraft-server',
    desc:
        'minecraft java dedicated — vanilla jar; EULA needs '
        'MINECRAFT_EULA_ACCEPTED=true (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
    needsEnv: ['MINECRAFT_EULA_ACCEPTED', 'QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'factorio-server',
    desc: 'factorio headless dedicated — stable tarball + RCON layout (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'valheim-server',
    desc: 'valheim dedicated — steamcmd app 896660, UDP ports (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'rust-server',
    desc: 'rust dedicated — steamcmd app 258550, identity+cfg (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'terraria-server',
    desc: 'terraria dedicated — steamcmd app 105600 (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'project-zomboid-server',
    desc: 'project zomboid dedicated — steamcmd app 108600 (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'seven-days-server',
    desc: '7 days to die dedicated — steamcmd app 251570 (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'palworld-server',
    desc: 'palworld dedicated — steamcmd app 2394010, INI config (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'ark-server',
    desc:
        'ark survival evolved dedicated — steamcmd ASE app 376030 '
        '(ARK_* env for session/passwords, 8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: [
      'ARK_SESSION_NAME',
      'ARK_SERVER_PASSWORD',
      'ARK_ADMIN_PASSWORD',
      'QP_GAME_BOOT',
    ],
  ),
  DevPurpose(
    id: 'satisfactory-server',
    desc: 'satisfactory dedicated — steamcmd app 1690800 (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'unturned-server',
    desc: 'unturned dedicated — steamcmd app 304930, UDP 27015 (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'mumble-server',
    desc: 'mumble/murmur voice server — TLS + voice ports',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'linuxgsm',
    desc: 'linuxgsm game-server manager — lgsm CLI per game (2G)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'openttd',
    desc: 'openttd dedicated — built-in -D mode, port 3979',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'teeworlds-server',
    desc: 'teeworlds dedicated — sv_port 8303',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'minecraft-bedrock-server',
    desc:
        'minecraft bedrock dedicated — Mojang download API, '
        'serverBedrockLinux channel (2G)',
    category: PurposeCategory.servers,
    minGiB: 2,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'teamspeak-server',
    desc:
        'teamspeak3 voice server — pinned tarball; licence needs '
        'TEAMSPEAK_LICENSE_ACCEPTED=true, UDP 9987',
    category: PurposeCategory.servers,
    minGiB: 1,
    needsEnv: ['QP_GAME_BOOT', 'TEAMSPEAK_LICENSE_ACCEPTED'],
  ),
  DevPurpose(
    id: 'crafty-controller',
    desc:
        'crafty game panel — official installer, systemd service, '
        'HTTPS panel :8443 (2G)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'core-keeper-server',
    desc: 'core keeper dedicated — steamcmd app 1963700, native linux (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'enshrouded-server',
    desc:
        'enshrouded dedicated — steamcmd app 2278520, windows '
        'binary via wine (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'v-rising-server',
    desc:
        'v rising dedicated — steamcmd app 1829350, windows '
        'binary via wine (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'sons-of-the-forest-server',
    desc:
        'sons of the forest dedicated — steamcmd app 2466470, '
        'windows binary via wine (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'tf2-server',
    desc: 'team fortress 2 srcds — steamcmd app 232250, anonymous (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'dayz-server',
    desc:
        'dayz dedicated — steamcmd app 223350, needs licensed '
        'STEAM_USER/STEAM_PASS (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['STEAM_USER', 'STEAM_PASS', 'QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'arma3-server',
    desc:
        'arma 3 dedicated — steamcmd app 233780, needs licensed '
        'STEAM_USER/STEAM_PASS (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['STEAM_USER', 'STEAM_PASS', 'QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'cs2-server',
    desc:
        'counter-strike 2 dedicated — app 730 depot, needs '
        'STEAM_USER/STEAM_PASS (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['STEAM_USER', 'STEAM_PASS', 'QP_GAME_BOOT'],
  ),

  DevPurpose(
    id: 'abiotic-factor-server',
    desc: 'abiotic factor dedicated — app 2857200, windows via wine',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'conan-exiles-server',
    desc: 'conan exiles dedicated — app 443030, windows via wine',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'css-server',
    desc: 'counter-strike source srcds — app 232330, anonymous',
    category: PurposeCategory.servers,
    minGiB: 4,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'gmod-server',
    desc: "garry's mod dedicated — app 4020, anonymous",
    category: PurposeCategory.servers,
    minGiB: 4,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'insurgency-ss-server',
    desc: 'insurgency sandstorm dedicated — app 581330, anonymous',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'kf2-server',
    desc: 'killing floor 2 dedicated — app 232130, anonymous',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'l4d2-server',
    desc: 'left 4 dead 2 srcds — app 222860, anonymous',
    category: PurposeCategory.servers,
    minGiB: 4,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'minetest-server',
    desc: 'luanti/minetest foss engine — distro package, super light',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'mordhau-server',
    desc: 'mordhau dedicated — app 629800, anonymous',
    category: PurposeCategory.servers,
    minGiB: 4,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'squad-server',
    desc: 'squad dedicated — app 403240, anonymous',
    category: PurposeCategory.servers,
    minGiB: 8,
    needsEnv: ['QP_GAME_BOOT'],
  ),
  DevPurpose(
    id: 'stationeers-server',
    desc: 'stationeers dedicated — app 600760, anonymous',
    category: PurposeCategory.servers,
    minGiB: 4,
    needsEnv: ['QP_GAME_BOOT'],
  ),
];
