# Persistence, corrupt data and migrations

What the app writes, where, and what happens when what it reads back
is not what it wrote.

## Storage map

| Data | Location | Format |
| --- | --- | --- |
| VM definitions | `<pool>/<name>.conf` (+ `.backup`) | `key="value"` quickemu format |
| VM runtime state | `<pool>/<name>/<name>.{pid,ports,sock}` | owned by quickemu, read-only to us |
| App settings | shared_preferences + JSON file backend | key/value, typed by key prefix |
| Activity journal | app data directory | JSON lines, bounded retention |
| Settings backups | `<data>/backups/` | versioned JSON, newest-five rotation |
| Diagnostics/log file | app data directory | structured records, 5 MB rotation |

Two backends implement `PreferencesRepository`: the platform
shared_preferences store and a JSON file backend used for portable
configurations. They must stay behaviorally identical — the contract
tests run the same suite against both.

## Design rules

**Never lose user data by corruption.** A JSON preferences file that
exists but does not parse is *quarantined*, not erased: the unreadable
file is renamed aside to `.corrupt-<timestamp>` so recovery is
possible by hand, and the session starts from defaults. Individual
values that fail validation or type checks fall back to their defaults
for the session without rewriting the store. In both directions a
transient disk hiccup cannot downgrade into silent data loss.

**Atomic writes.** Conf saves go through write-temp-then-rename so a
crash mid-write leaves the old file intact, not a truncated one. A
`.backup` copy of the previous content is kept for the same reason.

**Bounded everything.** Every store the app writes unboundedly by
nature — activity history, logs, automatic backups — carries a
rotation or cap: days+count for the journal, size rotation for logs,
newest-five for settings backups. Nothing in the data directory may
grow without a user-visible limit.

## Schema evolution

There is no migration framework, and that is deliberate: the stores
are key/value or append-only, so evolution is additive.

- New preference keys read as absent → default on old installs; old
  keys read as ignored orphans on new installs. Both directions are
  safe, so mixed-version upgrades and downgrades never brick the app.
- The activity journal tolerates unknown fields and missing new
  fields; unknown enum values degrade (`unknown` states) rather than
  throwing.
- Settings backups carry a format version and validate strictly on
  import: wrong shape or hostile keys (secret-looking keys, internal
  `flutter.` keys) are rejected or stripped, never applied blindly.
  Restore is additive — keys absent from the backup are untouched, and
  restore never deletes unrelated settings. An automatic snapshot of
  the current configuration is taken before every restore.

If a future change ever needs destructive migration, it must ship as
an explicit, reversible step with its own user-facing explanation —
never as a silent rewrite at startup.

## External modification is a first-class case

Users edit conf files by hand and quickemu writes runtime state next
to them. The app never assumes exclusive ownership:

- The machine library re-scans pools and shows externally-created VMs
  without any import step.
- Conf saves detect external edits by fingerprint and offer
  reload/overwrite/merge instead of clobbering.
- Runtime state (`stale`/`unknown`) is re-derived from evidence on
  every scan, never cached as truth.
