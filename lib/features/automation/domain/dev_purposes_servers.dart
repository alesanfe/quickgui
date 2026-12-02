part of 'dev_purposes.dart';

/// Server roles — slice of the engine catalogue; order mirrors
/// purposes.go and the picker layout.
const _devPurposesServers = <DevPurpose>[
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
];
