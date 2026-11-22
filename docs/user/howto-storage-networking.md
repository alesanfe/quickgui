# How-to — storage pools, disk options and networking

## Storage pools

A pool is a directory the library scans for machines — the primary
working directory plus any extras you register.

**Settings → Virtual machines → Storage pools** lists every pool with
its free space. Add a directory to register it; remove it to hide it.
Removal never touches files — a pool that still holds machine configs
asks for explicit confirmation and those VMs simply disappear from the
list until the pool is re-added.

Where pools are honoured:

- **Downloads** — the customise dialog picks the destination pool and
  shows per-pool free space; writability and low-space checks run
  against the chosen target.
- **Import** — importing a disk image asks which pool the VM lands in
  when more than one is registered.
- **Clone** — the clone dialog can target another pool (full clones
  only; linked clones stay next to their backing disk).
- **Move / Rename** — the move dialog offers the registered pools as
  destinations.
- Every VM row shows which pool it lives in.

## Disk encryption (LUKS)

`disk_encrypt = luks` in a machine's storage settings creates the main
qcow2 disk as a LUKS-encrypted image. The key lives in a `0600`
`<disk>.key` file next to the image — losing it loses the disk.

Current limits, all enforced with explicit errors rather than silent
breakage:

- qcow2 only; the option is ignored once the image exists.
- Linked clones are refused (a full clone copies the ciphertext plus
  the key byte-identically).
- External snapshots are refused — use an internal snapshot while the
  machine is running, or a backup.
- Export archives contain the `.key` — the warning is printed because
  the archive decrypts the disk for anyone who holds it.
- Keys are files, not an OS keychain — but the *Security* view can
  **Back up key to keyring** so the passphrase also lives in Secret
  Service, and **Restore key from keyring** writes it back to
  `<disk>.key` (0600) when the file is lost. The backup is a copy:
  repeat it after every rotation or the keyring entry goes stale.

**Rotate disk key** — the *Security* view of a LUKS machine offers
passphrase rotation. The machine must be stopped; the backend
re-encrypts the image into a fresh LUKS container under a newly
generated `.key` and swaps key+image atomically enough to recover
`.old` backups if it crashes mid-swap. CLI equivalent:
`quickemu --vm <name>.conf --luks-rekey`.

## Appliance export/import (OVA)

**Export as OVA** (machine menu) writes an OVF 1.x archive: descriptor,
SHA256 manifest and the system disk converted to `streamOptimized`
VMDK — the layout VirtualBox/VMware accept. The VM must be stopped;
LUKS disks are refused because OVF has nowhere to carry the key.

**Import** accepts `.ova` next to raw disk images: the picker previews
the descriptor (name, CPU, memory, network, unsupported elements),
lets you choose the target pool and runs `quickemu --ova-import`,
which verifies the manifest, rejects hostile archives (path traversal,
links, special files, member caps) and converts the packaged disk to
qcow2. CLI equivalents: `--ova-export <path>` / `--ova-import <file>
--into <dir>`.

## Console recordings

Stopping a recording offers a format (GIF always; MP4/WebM when the
host has ffmpeg) and a destination:

- **Choose location…** — the classic save-file dialog.
- **VM folder** — writes to `<vmdir>/recordings/` and auto-rotates,
  keeping the newest 10 files per format.

## Disk controllers

`storage =` selects the bus the system disk attaches to:

| value | QEMU emit | use when |
|---|---|---|
| *(empty)* | guest-tuned default (virtio-blk) | almost always |
| `nvme` | `nvme,drive=SystemDisk` | guests that expect NVMe |
| `sata` | own AHCI bus + `ide-hd` | older Windows guests |
| `ide` | plain `if=ide` drive | legacy/ATA-only guests |
| `scsi` | `virtio-scsi` + `scsi-hd` | guests with virtio-scsi drivers |

Changing the controller on an installed guest may remove its boot
device — the settings help text warns about this.

`extra_disks` accepts `path:format` entries (qcow2, raw, vmdk, vdi,
vhdx, img). Missing files are skipped with a launch warning.

## Remote disks (iSCSI, Ceph, NBD)

`disk_img` — and `extra_disks` — accept a network URI instead of a
file; QEMU's block layer speaks the protocol natively, so no local
image is created or lock-probed:

```
disk_img="iscsi://nas.local:3260/iqn.2024-01.local.nas:vm1/0"
disk_img="rbd:vms/vm1"
disk_img="nbd://nas.local:10809/export1"
```

The remote store is provisioned out of band — quickemu never creates
or resizes a remote volume — and credentials stay in QEMU's own URI
options. Match `disk_format` to the volume's real format (`raw` is
typical for iSCSI/RBD LUNs). A remote `disk_img` counts as
provisioned, so installer media detaches at boot.

Before launch the launcher probes the URI's TCP endpoint (defaults
`iscsi` 3260, `nbd` 10809, `ssh` 22, `gluster` 24007) and warns when
nothing answers — a warning only, never a block. `rbd:` carries no
inline endpoint; the monitors come from Ceph's own config.

At runtime a dead endpoint surfaces in the **Resources** monitor: a
"Disk I/O error" chip names the failing device (fed by `query-block`'s
`io-status` via `--stats`), and the failure is also recorded in the
metrics history. The chip is an action — tapping it issues a
`blockdev-reopen` per failed node. The sampler also retries on its
own: an immediate attempt on detection, then exponential backoff
(30s→5min) with a 10s grace after each success, each try journaled as
`vm.disk-reconnect`.

iSCSI CHAP credentials: embedding `user:pass@host` in the URI works
but exposes the password in QEMU's argv — prefer
`iscsi_secret_file="/path"` (a `0600` file holding the secret). The
launcher emits `-object secret` + `-iscsi password-secret` and the
password never reaches `ps`.

## Networking modes

`network =` in the network settings accepts:

| value | topology |
|---|---|
| `user` | NAT through the host (default) |
| `restrict` | NAT without host services |
| `passt` | NAT via passt |
| `bridge:<if>` | bridged to a host interface |
| `internal:<name>` | isolated VM↔VM segment |
| `qenet:<name>` | managed host-only network with DHCP |

`qenet:<name>` picks a **managed network** run by `quickemu-net`: a
private bridge, gateway and dnsmasq DHCP inside a user+network
namespace — no root, no host interface changes. VMs on the same name
reach each other and the host; there is no external Internet unless
you expose it. The settings form lists other library VMs already on
the network, and `network_preset="hostonly"` maps to `qenet:default`.
Create/manage nets with `quickemu-net create|ls|status|destroy NAME`;
the launcher auto-provisions on first use.

`internal:<name>` wires machines sharing the same segment name into a
private L2 network — no host access, no Internet, **no DHCP**: assign
static IPs inside the guests. Useful for isolated labs and multi-tier
test topologies. While editing a VM's segment, the settings form lists
the **other VMs already on that segment** (primary `network=` or an
`extra_nics` row), so membership is visible without cross-checking
every machine.

`extra_nics` adds additional adapters (each with an optional MAC via
`extra_macs`, positions must match 1:1).

### 802.1Q VLAN tagging

Managed networks run a VLAN-aware bridge. Set **VLAN ID** in the
network settings (`vlan="N"`, 1–4094) for the primary NIC, or use the
inline form `qenet:<name>:<vid>` on `network=`/`extra_nics`. Guests on
the same VLAN reach each other but are L2-isolated from other VLANs
and from the VID-1 gateway/dnsmasq — configure tagged guests with
static IPs or an in-VLAN DHCP server. `vlan=` on a non-managed mode
is rejected at launch.

### IPv6

Under **Settings → Network** the *IPv6 (user networking)* toggle emits
`ipv6="on"`, and the *IPv6 prefix* field sets `ipv6_net` (e.g.
`fd00::/64` — enabling the prefix implies `ipv6` and warns if the
toggle is off). Scope: `user` and `restrict` modes only — slirp then
serves `fec0::/64` (or your prefix) with DHCPv6/SLAAC. `bridge` and
`passt` inherit IPv6 from the host/LAN and ignore the flag;
`internal:` segments have no router at all.

## PCI passthrough (GPUs and NICs)

`gpu_passthrough` takes space-separated PCI addresses
(`0000:01:00.0`) of devices dedicated to the guest. Despite the key
name it is class-agnostic — the launcher binds each address to
`vfio-pci`, so network cards work exactly like GPUs: use "Detect on
this host" in the settings field to pick a device (NICs are listed
with a `[NIC]` tag).

Prerequisites on the host:

- IOMMU enabled in firmware (`intel_iommu=on` / `amd_iommu=on`) — the
  picker warns when no IOMMU groups exist.
- The device bound to `vfio-pci` instead of its native driver (a
  libvirt hook, `vfio-pci.ids` boot parameter, or manual unbind).
  The launcher prints a warning when the driver is wrong.

SR-IOV virtual functions must be created on the host first
(`echo N > /sys/.../sriov_numvfs`) — they then appear in `lspci` and
can be picked like any other device. The diagnostics VFIO scan
annotates each device with its IOMMU group, its SR-IOV role
(PF/VF → physfn, numvfs/totalvfs), whether the host is actively using
it (`in_use_by_host` — passing it through will break host networking),
and group peers not yet bound to `vfio-pci` (`group_non_vfio_peer`)
since an IOMMU group is the smallest passable unit.

## Guest metrics

The guest-agent dialog (running machines → *Guest agent*) reports
measured-in-guest values, not host estimates:

- **Guest memory** — `free -k`: total/used/free/available/swap.
- **Guest disks** — `df -kT`: per-mount usage, pseudo filesystems
  filtered.
- **Guest load** — `/proc/loadavg`: 1/5/15-min load and process count.
- **Guest processes** — `ps aux`: top processes by CPU.

These verbs are Linux-only; other guests report through their own
tooling and the dialog says so instead of guessing.

## Resource monitor

The details pane of a running machine graphs memory (balloon), CPU,
network RX/TX and disk read/write as sparklines:

- The 1m/5m/All selector scopes the window; history persists to
  `.thumbnails/<vm>.metrics.jsonl` (2000-line rotation).
- Hovering a sparkline shows last/max/min over the visible window.
- The Memory/CPU/Network/Disk chips toggle which series draw, for
  side-by-side comparison.
- Export writes the full history as CSV or JSON.
- Metrics that are genuinely absent show "no data" — never a fake zero.
