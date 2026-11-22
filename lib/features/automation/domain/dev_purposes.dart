/// dev_purposes.dart: the VM-purpose role catalogue mirrored from
/// tools/quickprovision/purposes.go — the GUI offers the picker, the
/// ENGINE expands each id into packages, install-if-absent toolchain
/// commands, resource floors, env-var declarations and smoke checks.
/// If the catalogue drifts, `quickprovision plan` rejects the TOML
/// with `unknown purpose "x" (catalogue: …)` — the drift test feeds
/// every id here through the real binary.
class DevPurpose {
  const DevPurpose({
    required this.id,
    required this.desc,
    required this.category,
    this.minCpus = 0,
    this.minGiB = 0,
    this.needsEnv = const [],
  });
  final String id;

  /// What the role provisions — shown as the chip tooltip.
  final String desc;

  /// UI grouping under the role-picker section.
  final PurposeCategory category;

  /// Resource floors the engine raises to when the declared machine
  /// is under them — the form mirrors them so the previewed TOML
  /// already shows the effective values.
  final int minCpus;
  final int minGiB;

  /// Env vars the role's provision commands consume — the engine
  /// splices them into `provision.env`; values resolve from the
  /// keyring at run time (Settings → API keys), never from TOML.
  final List<String> needsEnv;
}

enum PurposeCategory { development, desktop, servers, security, testing, ai }

/// Catalogue ids — the run model matches `verify` check prefixes
/// (`<purpose>-<check>`) against these to group readiness.
final Set<String> devPurposeIds = {for (final p in devPurposes) p.id};

/// Display order + labels for the grouped picker.
const purposeCategories = <PurposeCategory, String>{
  PurposeCategory.development: 'Development',
  PurposeCategory.desktop: 'Desktop & office',
  PurposeCategory.servers: 'Servers',
  PurposeCategory.security: 'Security & labs',
  PurposeCategory.testing: 'Testing & rescue',
  PurposeCategory.ai: 'AI & data',
};

/// Engine catalogue (purposes.go) — keep ids in sync.
const devPurposes = <DevPurpose>[
  // ── Development ──
  DevPurpose(
    id: 'general',
    desc: 'git, fetchers, archive tools, make',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'python',
    desc: 'python3 + pip + venv smoke',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'node',
    desc: 'nodejs + npm + install smoke',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'go',
    desc: 'go toolchain + build smoke',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'rust',
    desc: 'rustup/cargo — installs when absent',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'cpp',
    desc: 'gcc/g++/gdb + cmake + ninja compile smoke',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'flutter',
    desc: 'Flutter stable clone + linux desktop toolchain (4CPU/8G min)',
    category: PurposeCategory.development,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'dotnet',
    desc: '.NET SDK via dotnet-install script',
    category: PurposeCategory.development,
    minCpus: 2,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'java',
    desc: 'JDK + maven + javac smoke',
    category: PurposeCategory.development,
    minCpus: 2,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'android',
    desc: 'Android SDK cmdline-tools + platform-tools + adb',
    category: PurposeCategory.development,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'docker',
    desc: 'docker engine + compose + run smoke',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'podman',
    desc: 'podman rootless containers',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'frontend',
    desc: 'node + TypeScript compile + headless browser',
    category: PurposeCategory.development,
    minCpus: 2,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'backend',
    desc: 'API host — port bind + outbound https',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'ci-runner',
    desc: 'CI runner — git, docker, workspace (4CPU/8G)',
    category: PurposeCategory.development,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'kubernetes',
    desc: 'kubectl + helm install-if-absent',
    category: PurposeCategory.development,
  ),
  DevPurpose(
    id: 'quickgui',
    desc: 'quickgui/Quickemu dev — flutter + qemu + /dev/kvm (8CPU/16G)',
    category: PurposeCategory.development,
    minCpus: 8,
    minGiB: 16,
  ),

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

  // ── Servers ──
  DevPurpose(
    id: 'web-server',
    desc: 'nginx + certbot + config/http checks',
    category: PurposeCategory.servers,
  ),
  DevPurpose(
    id: 'db-server',
    desc: 'postgresql — service, port, admin probe (DB_ADMIN_PASSWORD)',
    category: PurposeCategory.servers,
    minCpus: 2,
    minGiB: 4,
    needsEnv: ['DB_ADMIN_PASSWORD'],
  ),
  DevPurpose(
    id: 'db-mysql',
    desc: 'mariadb/mysql — service + CRUD smoke (DB_ADMIN_PASSWORD)',
    category: PurposeCategory.servers,
    minCpus: 2,
    minGiB: 4,
    needsEnv: ['DB_ADMIN_PASSWORD'],
  ),
  DevPurpose(
    id: 'db-nosql',
    desc: 'mongodb — service + insert/find smoke (4G)',
    category: PurposeCategory.servers,
    minCpus: 2,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'cache-redis',
    desc: 'redis/valkey — ping + SET/GET/DEL round-trip',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'storage-server',
    desc: 'zfs/btrfs/lvm — pool, filesystem and SMART probes (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'observability',
    desc: 'node_exporter metrics + journald probes (2G)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'file-server',
    desc: 'samba/nfs sharing — config validation + probes',
    category: PurposeCategory.servers,
  ),
  DevPurpose(
    id: 'backup-server',
    desc: 'restic/borg/rclone — restore-tested (RESTIC_PASSWORD)',
    category: PurposeCategory.servers,
    needsEnv: ['RESTIC_PASSWORD', 'BORG_PASSPHRASE'],
  ),
  DevPurpose(
    id: 'game-server',
    desc: 'steamcmd dedicated host — ports + save dir (4CPU/8G)',
    category: PurposeCategory.servers,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'home-server',
    desc: 'self-hosting base — docker compose + volumes (8G)',
    category: PurposeCategory.servers,
    minCpus: 2,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'vpn-network',
    desc: 'wireguard/openvpn appliance — forwarding checks',
    category: PurposeCategory.servers,
  ),
  DevPurpose(
    id: 'iot-home',
    desc: 'home automation — mosquitto mqtt + docker',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'print-server',
    desc: 'cups + sane print/scan host',
    category: PurposeCategory.servers,
  ),
  DevPurpose(
    id: 'cloud-ops',
    desc: 'aws cli + ansible — read-only identity probes (AWS_*)',
    category: PurposeCategory.servers,
    needsEnv: [
      'AWS_ACCESS_KEY_ID',
      'AWS_SECRET_ACCESS_KEY',
      'AWS_DEFAULT_REGION',
    ],
  ),
  DevPurpose(
    id: 'corporate',
    desc: 'kerberos, vpn, smb mounts, proxy env (CORP_PROXY_URL)',
    category: PurposeCategory.servers,
    needsEnv: ['CORP_PROXY_URL'],
  ),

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

  // ── Security & labs ──
  DevPurpose(
    id: 'security',
    desc: 'nmap, tshark, tcpdump analysis tooling',
    category: PurposeCategory.security,
  ),
  DevPurpose(
    id: 'network-lab',
    desc: 'capture, scan, throughput tooling + pcap checks',
    category: PurposeCategory.security,
  ),
  DevPurpose(
    id: 'security-monitoring',
    desc: 'defensive — auditd, fail2ban, clamav, lynis',
    category: PurposeCategory.security,
  ),
  DevPurpose(
    id: 'forensics',
    desc: 'sleuthkit, volatility, exiftool, yara + cases dir',
    category: PurposeCategory.security,
  ),
  DevPurpose(
    id: 'malware-lab',
    desc: 'isolated analysis — tools + proven-isolation checks',
    category: PurposeCategory.security,
    minCpus: 2,
    minGiB: 4,
  ),

  // ── Testing & rescue ──
  DevPurpose(
    id: 'classroom',
    desc: 'student lab — python, jupyter install-if-absent',
    category: PurposeCategory.testing,
  ),
  DevPurpose(
    id: 'package-testing',
    desc: 'installer QA — native PM smoke + clean workspace',
    category: PurposeCategory.testing,
  ),
  DevPurpose(
    id: 'browser-test',
    desc: 'firefox + chromium + headless screenshot smoke',
    category: PurposeCategory.testing,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'rescue',
    desc: 'testdisk, smartctl, ddrescue — recovery toolkit',
    category: PurposeCategory.testing,
  ),

  // ── AI & data ──
  DevPurpose(
    id: 'local-ai',
    desc: 'ollama install-if-absent + model cache (4CPU/16G)',
    category: PurposeCategory.ai,
    minCpus: 4,
    minGiB: 16,
  ),
  DevPurpose(
    id: 'ai-cli',
    desc: 'gemini/claude CLIs — keys via provision.env (API keys)',
    category: PurposeCategory.ai,
    needsEnv: ['GEMINI_API_KEY', 'ANTHROPIC_API_KEY', 'DEVIN_API_KEY'],
  ),
];
