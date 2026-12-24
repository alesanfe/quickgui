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
    default:
      return issue.code;
  }
}
