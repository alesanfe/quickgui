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
  DevPurpose(
    id: 'php',
    desc: 'php-cli + php-fpm + composer + common extensions (2G)',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'ruby',
    desc: 'ruby + bundler + native build deps (2G)',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'data-science',
    desc: 'jupyterlab + pandas + scikit-learn + polars (2CPU/8G)',
    category: PurposeCategory.development,
    minCpus: 2,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'embedded-dev',
    desc: 'arm-none-eabi-gcc + openocd + esptool + platformio (4G)',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'gamedev',
    desc: 'godot editor + headless export templates (4G)',
    category: PurposeCategory.development,
    minGiB: 4,
  ),

  DevPurpose(
    id: 'ci-controller',
    desc: 'ci controller — jenkins pkg or woodpecker compose',
    category: PurposeCategory.development,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'code-server',
    desc: 'vscode in the browser — coder code-server',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'elixir',
    desc: 'elixir/erlang dev — otp + elixir + mix smoke',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'fpga-dev',
    desc: 'foss fpga toolchain — yosys/nextpnr/icestorm/verilator',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'kernel-dev',
    desc: 'linux kernel hacking — build deps + virtme/qemu test loop',
    category: PurposeCategory.development,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'latex',
    desc: 'document authoring — texlive + pandoc + build smoke',
    category: PurposeCategory.development,
    minGiB: 4,
  ),

  DevPurpose(
    id: 'iac',
    desc: 'infrastructure-as-code — terraform/opentofu/terragrunt/pulumi/crossplane CLIs',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'ansible',
    desc: 'config management — ansible-core + ansible-lint + adhoc ping smoke',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'bun-deno',
    desc: 'modern js runtimes — bun + deno install-if-absent',
    category: PurposeCategory.development,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'kotlin',
    desc: 'kotlin dev — sdkman + kotlin compiler + kotlinc smoke',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'scala',
    desc: 'scala dev — scala-cli + coursier install-if-absent',
    category: PurposeCategory.development,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'r-lang',
    desc: 'r stats — r-base + curated cran debs + renv smoke',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'julia',
    desc: 'julia scientific computing — juliaup + release channel',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'lua',
    desc: 'lua scripting — interpreter + luarocks + busted',
    category: PurposeCategory.development,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'perl',
    desc: 'perl scripting — core + cpanminus + common libs',
    category: PurposeCategory.development,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'gitops',
    desc: 'gitops — flux + argocd + kustomize CLIs for k8s GitOps',
    category: PurposeCategory.development,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'data-eng',
    desc: 'data engineering — dbt-core + duckdb + sqlfluff in a venv',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'static-site',
    desc: 'static site gen — hugo + mkdocs-material',
    category: PurposeCategory.development,
    minGiB: 1,
  ),

  DevPurpose(
    id: 'coder',
    desc: 'dev environments — coder remote dev workspace server',
    category: PurposeCategory.development,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'windows-toolkit',
    desc: 'windows dev workstation — winget git/vscode/ffmpeg/python/node',
    category: PurposeCategory.development,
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

  DevPurpose(
    id: 'dashboard',
    desc: 'homelab startpage — homarr dashboard compose',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'dhcp',
    desc: 'dhcp server — isc-dhcp-server/kea + lease probes',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'dns-auth',
    desc: 'authoritative dns — nsd + zone tooling (vs dns-filter)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'docker-ui',
    desc: 'container management — portainer-ce compose',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'ipam',
    desc: 'ip address management — phpipam/netbox compose',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'loadbalancer',
    desc: 'tcp/http load balancer — haproxy + stats probe',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'log-server',
    desc: 'centralized logs — loki + promtail compose (elk-lite)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'mesh-vpn',
    desc: 'mesh vpn control — netbird/netmaker compose',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'pki',
    desc: 'internal pki — step-ca binary + acme provisioner',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'proxy-cache',
    desc: 'forward web proxy/cache — squid + acl config',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'pxe',
    desc: 'pxe/tftp boot server — dnsmasq + syslinux + tftp tree',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'radius',
    desc: 'radius auth — freeradius + radtest smoke',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'registry',
    desc: 'container registry — distribution registry + v2 api probe',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'secrets',
    desc: 'secrets manager — openbao binary + dev-server probe',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'syncthing',
    desc: 'p2p file sync — syncthing package + web ui probe',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'time-server',
    desc: 'ntp server — chrony + local-serve config',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'webmail',
    desc: 'webmail client — snappymail/roundcube (pairs mail-server)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'windows-server',
    desc: 'windows server roles — iis + hyper-v via dism, admin center',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'windows-rdp',
    desc: 'enable remote desktop — rdp + nla + firewall for vm access',
    category: PurposeCategory.servers,
  ),

  // ── Self-hosted apps (survey-2025 + TurnKey validated) ──
  DevPurpose(
    id: 'media-server',
    desc: 'jellyfin media server — repo package or compose (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'dns-filter',
    desc: 'pi-hole/adguardhome network DNS filtering (1G)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'forge',
    desc: 'gitea code forge — single binary + git service (2G)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'cloud-files',
    desc: 'nextcloud file cloud — compose stack (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'photos',
    desc: 'immich photo library — official compose + api (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'home-automation',
    desc: 'home assistant container + mosquitto mqtt (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'passwords',
    desc: 'vaultwarden password manager — single container (1G)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'docs',
    desc: 'paperless-ngx document management — compose (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'wiki',
    desc: 'bookstack documentation wiki — compose (2G)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'reverse-proxy',
    desc: 'caddy/nginx edge proxy — auto-TLS (1G)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'k3s-node',
    desc: 'k3s kubernetes node — server or agent (K3S_URL/TOKEN, 2CPU/4G)',
    category: PurposeCategory.servers,
    minCpus: 2,
    minGiB: 4,
    needsEnv: ['K3S_URL', 'K3S_TOKEN'],
  ),
  DevPurpose(
    id: 'directory',
    desc: 'openldap + samba-ad-capable directory services (2G)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'mail-server',
    desc: 'postfix + dovecot smtp/imap (1G)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'nvr',
    desc: 'frigate/zoneminder network video recorder (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'identity',
    desc: 'authentik iam — official compose (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'object-storage',
    desc: 'minio S3-compatible object store — single binary (2G)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'search',
    desc: 'meilisearch/opensearch search engine (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'mq',
    desc: 'rabbitmq/nats message broker (2G)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'paas',
    desc: 'coolify/dokploy self-hosted app platform (8G)',
    category: PurposeCategory.servers,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'cms',
    desc: 'wordpress — php + web-server + wp-cli (2G)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'monitoring-lite',
    desc: 'uptime-kuma/beszel lightweight monitoring (1G)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'remote-desktop',
    desc: 'rustdesk relay/id server — ports 21115-21119 (1G)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'team-chat',
    desc: 'mattermost/matrix team chat (4G)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'torrent-box',
    desc: 'transmission/qbittorrent daemon + rpc (1G)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),

  DevPurpose(
    id: 'analytics',
    desc: 'privacy web analytics — umami compose (ga alternative)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'audiobooks',
    desc: 'audiobook/podcast server — audiobookshelf compose',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'automation',
    desc: 'workflow automation — n8n compose',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'bookmarks',
    desc: 'bookmark manager — karakeep compose',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'crm',
    desc: 'customer relationship — twenty crm compose',
    category: PurposeCategory.servers,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'ebooks',
    desc: 'e-book/comic server — kavita compose',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'finance',
    desc: 'personal finance — firefly-iii compose',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'forum',
    desc: 'community forum — phpbb/flarum on php stack',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'helpdesk',
    desc: 'support tickets — osticket compose',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'lms',
    desc: 'learning management — moodle compose',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'music',
    desc: 'music streaming — navidrome compose',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'project',
    desc: 'project management — kanboard compose',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'rss',
    desc: 'rss reader — freshrss compose',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),

  DevPurpose(
    id: 'jitsi',
    desc: 'video conferencing — jitsi meet in docker (ports 8000/8443)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'stirling-pdf',
    desc: 'pdf toolkit — stirling-pdf self-hosted',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'arr-stack',
    desc: 'arr suite — prowlarr + sonarr + radarr + qbittorrent',
    category: PurposeCategory.servers,
    minGiB: 1,
    needsEnv: ['ARR_QBIT_PASS'],
  ),
  DevPurpose(
    id: 'headscale',
    desc: 'wireguard mesh — headscale coordination server',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'authelia',
    desc: 'sso/2fa portal — authelia forward auth identity provider',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'pocketbase',
    desc: 'backend-as-a-service — pocketbase (auth+db+realtime+files)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'supabase',
    desc: 'supabase stack — postgres+auth+rest+studio (heavy)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'nocodb',
    desc: 'spreadsheet-database — nocodb airtable alternative',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'homebox',
    desc: 'home inventory — homebox asset manager',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'mealie',
    desc: 'recipe manager — mealie self-hosted',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'inventree',
    desc: 'inventory/parts — inventree manufacturing DB',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'ntfy',
    desc: 'push notifications — ntfy self-hosted pub/sub',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'changedetection',
    desc: 'change detection — changedetection.io monitor',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'filebrowser',
    desc: 'web file manager — filebrowser over a shared dir',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'netdata',
    desc: 'real-time monitoring — netdata agent+dashboard',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'usenet',
    desc: 'usenet downloader — sabnzbd client',
    category: PurposeCategory.servers,
    minGiB: 1,
    needsEnv: ['USENET_SERVER', 'USENET_KEY'],
  ),
  DevPurpose(
    id: 'romm',
    desc: 'retro gaming — romm rom manager',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'hedgedoc',
    desc: 'collaborative markdown — hedgedoc CodiMD',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'listmonk',
    desc: 'newsletter — listmonk mailing list manager',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'ecommerce',
    desc: 'ecommerce — wordpress + woocommerce + mariadb shop',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'graylog',
    desc: 'log management — graylog + mongodb + opensearch',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'ntopng',
    desc: 'network analytics — ntopng traffic monitor',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'peertube',
    desc: 'video platform — peertube self-hosted (heavy)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'lemmy',
    desc: 'federated link aggregator — lemmy (heavy)',
    category: PurposeCategory.servers,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'wallos',
    desc: 'subscription tracker — wallos recurring payments',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'kimai',
    desc: 'time tracking — kimai2 self-hosted',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'invoice-ninja',
    desc: 'invoicing — invoice ninja self-hosted',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'snipe-it',
    desc: 'asset management — snipe-it IT asset tracker',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'read-later',
    desc: 'read-later — wallabag article archiver',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'affine',
    desc: 'all-in-one workspace — affine docs+whiteboard+db',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),

  DevPurpose(
    id: 'ci',
    desc: 'ci server — woodpecker pipelines (forge runner is separate)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'url-shortener',
    desc: 'url shortener — shlink link shortener + mariadb',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'status-page',
    desc: 'public status page — statping-ng uptime dashboard',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'irc',
    desc: 'irc server — ergo (modern ircd, single binary)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'xmpp',
    desc: 'xmpp server — prosody lightweight jabber daemon',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'kafka',
    desc: 'kafka-API streaming — redpanda single-node (kafka compatible)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'influxdb',
    desc: 'time-series db — influxdb 2.x (flux + UI)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'timescaledb',
    desc: 'time-series postgres — timescaledb hypertables',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'neo4j',
    desc: 'graph database — neo4j cypher + browser',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'clickhouse',
    desc: 'columnar analytics — clickhouse OLAP',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'qdrant',
    desc: 'vector database — qdrant embeddings store (weaviate/milvus alt)',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'surrealdb',
    desc: 'multi-model db — surrealdb (document+graph+relational)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'mastodon',
    desc: 'fediverse — mastodon official docker compose (heavy)',
    category: PurposeCategory.servers,
    minGiB: 6,
  ),
  DevPurpose(
    id: 'pbx',
    desc: 'pbx/voip — vitalpbx all-in-one appliance (asterisk+freeswitch)',
    category: PurposeCategory.servers,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'directus',
    desc: 'headless cms — directus api+studio on sqlite',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'overseerr',
    desc: 'media requests — overseerr *arr request frontend',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'memos',
    desc: 'quick notes — memos self-hosted memo app',
    category: PurposeCategory.servers,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'vikunja',
    desc: 'tasks — vikunja todo/kanban self-hosted',
    category: PurposeCategory.servers,
    minGiB: 1,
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
  DevPurpose(
    id: 'honeypot',
    desc: 'cowrie ssh/telnet honeypot — pip venv install (2G)',
    category: PurposeCategory.security,
    minGiB: 2,
  ),

  DevPurpose(
    id: 'crowdsec',
    desc: 'collaborative ips — crowdsec engine + cscli',
    category: PurposeCategory.security,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'ids',
    desc: 'network ids — suricata + zeek tooling',
    category: PurposeCategory.security,
    minGiB: 4,
  ),
  DevPurpose(
    id: 're-lab',
    desc: 'reverse engineering workbench — ghidra/jadx/cutter (defensive)',
    category: PurposeCategory.security,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'siem',
    desc: 'xdr/siem — wazuh manager compose',
    category: PurposeCategory.security,
    minCpus: 4,
    minGiB: 8,
  ),
  DevPurpose(
    id: 'vuln-scan',
    desc: 'vulnerability scanning — openvas/gvm greenbone toolkit',
    category: PurposeCategory.security,
    minCpus: 4,
    minGiB: 8,
  ),

  DevPurpose(
    id: 'osint',
    desc: 'osint recon — theharvester + spiderfoot + shodan-cli + amass',
    category: PurposeCategory.security,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'fleet',
    desc: 'endpoint visibility — fleetdm osquery fleet manager + mysql',
    category: PurposeCategory.security,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'velociraptor',
    desc: 'dfir — velociraptor endpoint agent + gui (windows-only server? no — linux ok)',
    category: PurposeCategory.security,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'sast',
    desc: 'sast — semgrep + bandit + gosec + golangci-lint scanners',
    category: PurposeCategory.security,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'secret-scan',
    desc: 'secret scanning — gitleaks + trufflehog binaries',
    category: PurposeCategory.security,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'supply-chain',
    desc: 'supply chain — cosign + syft + trivy + slsa-verifier',
    category: PurposeCategory.security,
    minGiB: 2,
  ),
  DevPurpose(
    id: 'web-fuzz',
    desc: 'web fuzzing — ffuf + nuclei + httpx + katana + feroxbuster',
    category: PurposeCategory.security,
    minGiB: 2,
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
  DevPurpose(
    id: 'k8s-lab',
    desc: 'kind ephemeral kubernetes clusters inside docker (4CPU/8G)',
    category: PurposeCategory.testing,
    minCpus: 4,
    minGiB: 8,
  ),

  DevPurpose(
    id: 'e2e-lab',
    desc: 'ui e2e testing — playwright/selenium grid bits',
    category: PurposeCategory.testing,
    minCpus: 4,
    minGiB: 8,
  ),

  DevPurpose(
    id: 'loadtest',
    desc: 'load testing — k6 + hey + vegeta + iperf3 throughput probes',
    category: PurposeCategory.testing,
    minGiB: 1,
  ),
  DevPurpose(
    id: 'nested-virt',
    desc: 'nested virtualization lab — kvm/libvirt inside the guest (needs host nested=1)',
    category: PurposeCategory.testing,
    minCpus: 4,
    minGiB: 4,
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
  DevPurpose(
    id: 'open-webui',
    desc: 'open webui llm front-end — compose + api probe (4G)',
    category: PurposeCategory.ai,
    minGiB: 4,
  ),
  DevPurpose(
    id: 'comfyui',
    desc: 'comfyui node diffusion ui — git + venv, gpu optional (4CPU/8G)',
    category: PurposeCategory.ai,
    minCpus: 4,
    minGiB: 8,
  ),
];
