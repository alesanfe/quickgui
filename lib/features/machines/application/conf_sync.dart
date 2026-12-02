import 'dart:io';

import 'package:quickgui/features/machines/application/ports/virtualization_backend.dart';

/// Re-migrates `<name>.toml` after a `.conf` write when the VM was
/// migrated — the backend prefers `.toml`, so a `.conf`-only edit is
/// invisible to it until the next migration run. No-op when no `.toml`
/// sibling exists (unmigrated VMs) or the backend lacks `--migrate-conf`.
Future<void> remigrateConfIfNeeded(
  VirtualizationBackend backend,
  String confPath,
) async {
  // Callers may pass the backend-facing `.toml`; the migration source
  // is always the `.conf` sibling.
  final conf = confPath.endsWith('.toml')
      ? '${confPath.substring(0, confPath.length - '.toml'.length)}.conf'
      : confPath;
  if (!conf.endsWith('.conf')) return;
  final toml = '${conf.substring(0, conf.length - '.conf'.length)}.toml';
  if (!File(toml).existsSync()) return;
  try {
    await backend.migrateConfToToml(conf);
  } catch (_) {
    // Backend without --migrate-conf support: same degradation the
    // conf editor accepts — the .conf still applies on unmigrated
    // installs; a migrated one stays stale until the next migrate.
  }
}
