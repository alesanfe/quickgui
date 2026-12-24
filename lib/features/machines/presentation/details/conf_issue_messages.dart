import 'package:flutter/widgets.dart';
import 'package:gettext_i18n/gettext_i18n.dart';

import 'package:quickgui/features/machines/domain/conf_validation.dart';

/// Translates a [ConfIssue] into the user-facing sentence. Lives in the
/// presentation layer because the domain validator cannot reach
/// `context.t` — every literal here is visible to the extractor.
String describeConfIssue(BuildContext context, ConfIssue issue) {
  final p = issue.params;
  String at(int i) => i < p.length ? p[i] : '';
  switch (issue.code) {
    case 'cpu_cores.invalid':
      return context.t(
        'cpu_cores: "{0}" is not a positive integer — the guest will not start.',
        args: [at(0)],
      );
    case 'cpu_cores.overcommit':
      return context.t(
        'cpu_cores: {0} cores exceeds the {1} the host has — expect heavy contention.',
        args: [at(0), at(1)],
      );
    case 'ram.invalid':
      return context.t(
        'ram: "{0}" is not a size quickemu understands (examples: 4G, 512M).',
        args: [at(0)],
      );
    case 'ram.overcommit':
      return context.t(
        "ram: {0} MiB exceeds the host's {1} MiB — the guest cannot be given memory the machine does not have.",
        args: [at(0), at(1)],
      );
    case 'ram.too_low':
      return context.t(
        'ram: {0} MiB is below what virtually any guest needs to boot (128 MiB floor).',
        args: [at(0)],
      );
    case 'disk_size.invalid':
      return context.t(
        'disk_size: "{0}" is not a size quickemu understands (examples: 32G, 64G).',
        args: [at(0)],
      );
    case 'path.missing':
      return context.t(
        '{0}: the file "{1}" does not exist — the machine cannot use it.',
        args: [issue.key ?? '', at(0)],
      );
    case 'boot.no_media':
      return context.t(
        'No bootable media: the machine needs at least one of disk_img, iso or img — nothing can boot without one.',
      );
    case 'arch.unknown':
      return context.t(
        'arch: "{0}" is not a known architecture (x86_64, aarch64).',
        args: [at(0)],
      );
    case 'display.unknown':
      return context.t(
        'display: "{0}" is not a display type this quickemu version documents.',
        args: [at(0)],
      );
    case 'boot_order.unknown':
      return context.t(
        '{0}: unknown boot-order entries: {1}.',
        args: [issue.key ?? '', at(0)],
      );
    case 'port.invalid':
      return context.t(
        '{0}: "{1}" is not a valid unprivileged port (1024–65535).',
        args: [issue.key ?? '', at(0)],
      );
    case 'port.duplicate':
      return context.t(
        '{0}: port {1} is also used by {2} — two devices cannot share one host port.',
        args: [issue.key ?? '', at(0), at(1)],
      );
    case 'mac.invalid':
      return context.t(
        '{0}: "{1}" is not a MAC address (expected six hex pairs, e.g. 52:54:00:ab:cd:ef).',
        args: [issue.key ?? '', at(0)],
      );
    case 'dimension.invalid':
      return context.t(
        '{0}: "{1}" is not a positive pixel count.',
        args: [issue.key ?? '', at(0)],
      );
    case 'bool.spelling':
      return context.t(
        '{0}: "{1}" is not an on/off spelling quickemu recognises — it will be silently treated as off.',
        args: [issue.key ?? '', at(0)],
      );
    case 'firmware.secureboot_needs_efi':
      return context.t(
        'secureboot requires efi="on" — without EFI firmware the secure boot request is a no-op.',
      );
    case 'keys.duplicate':
      return context.t(
        'Duplicate keys: {0} — bash applies the last occurrence, silently discarding the earlier ones.',
        args: [at(0)],
      );
    case 'quoting.embedded_quote':
      return context.t(
        '{0}: the value embeds double quotes that would break the key="value" round-trip when saved.',
        args: [issue.key ?? ''],
      );
    case 'extra_args.host_mount':
      return context.t(
        '{0}: "{1}" shares host filesystem with the guest — software inside the VM can read and modify everything it reaches.',
        args: [issue.key ?? '', at(0)],
      );
    case 'extra_args.host_device':
      return context.t(
        '{0}: "{1}" passes a host device through to the guest — the VM gains direct control of the hardware.',
        args: [issue.key ?? '', at(0)],
      );
    case 'extra_args.host_write':
      return context.t(
        '{0}: "{1}" writes to a host file — the guest output lands outside the virtual machine.',
        args: [issue.key ?? '', at(0)],
      );
    case 'extra_args.host_disk':
      return context.t(
        '{0}: "{1}" gives the guest direct access to a host file or device — a raw /dev path can destroy host data.',
        args: [issue.key ?? '', at(0)],
      );
    case 'extra_args.host_net':
      return context.t(
        '{0}: "{1}" integrates the guest into the host network stack (TAP) — beyond the isolated default NAT.',
        args: [issue.key ?? '', at(0)],
      );
    case 'share.system_root':
      return context.t(
        '{0}: "{1}" is a system directory — sharing it exposes host system files to the guest with full access.',
        args: [issue.key ?? '', at(0)],
      );
    case 'share.home_root':
      return context.t(
        '{0}: "{1}" is your whole home directory — everything in it, including credentials and documents, becomes visible to the guest. Share a narrower folder instead.',
        args: [issue.key ?? '', at(0)],
      );
    case 'share.credentials':
      return context.t(
        '{0}: "{1}" holds credentials (keys, tokens) — sharing it hands them to the guest verbatim.',
        args: [issue.key ?? '', at(0)],
      );
    case 'share.missing':
      return context.t(
        '{0}: the folder "{1}" does not exist — the share will silently do nothing.',
        args: [issue.key ?? '', at(0)],
      );
    case 'share.symlink':
      return context.t(
        '{0}: "{1}" is a symbolic link — the guest will see wherever it resolves to, which may not be what you meant to share.',
        args: [issue.key ?? '', at(0)],
      );
    default:
      return issue.code;
  }
}
