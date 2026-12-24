# Security model and error taxonomy

How the app handles hostile input, secrets and failure — the two
topics travel together because most security incidents here *are*
error handling done wrong.

## Error taxonomy

Failures are typed, never raw strings. `AppFailure`
(`core/errors/app_failure.dart`) carries a stable backend code, the
operation and machine context, and a user-safe summary. Backend errors
arrive as structured envelopes with stable codes; unknown codes map to
a generic typed failure instead of crashing the parse.

**Presentation never shows raw backend output.** Everything the user
sees passes through the presenter, which produces a human message and
an optional hint pointing at the cause (full disk, missing file, port
conflict). An architecture test scans for leak shapes — raw stderr,
shell quoting artifacts, argument-array dumps — in user-facing paths,
because the first few leaks were found exactly that way.

**Redaction is structural, not best-effort.** Paths and values that
may contain sensitive material (usernames in home paths, API tokens)
are redacted at the *logging/presentation boundary*, so forgetting to
redact at one call site is impossible. The security test suite greps
exports and logs for synthetic secrets planted through the system.

## Secrets

- API tokens live in the `SecretStore` / file vault, never in the
  preferences stores.
- Settings backups exclude secret keys by construction — a smuggled
  secret-shaped key in a hand-crafted backup is stripped at validation
  and never surfaced in diffs.
- Automation/env material imported by the user is validated and never
  echoed into logs.

## Input validation

Everything crossing a trust boundary is validated before use:

- **Machine names / paths**: shell metacharacters and path traversal
  rejected; names that would escape the pool directory cannot reach
  the backend.
- **Conf values**: the editor validates typed values and preserves
  unknown keys; ports and device strings are checked before launch.
- **Shared folders**: sensitive host paths (`/etc`, `/proc`, home
  roots…) are detected and blocked or warned before sharing.
- **Imported files** (backups, manifests): size-capped, leniently
  decoded, schema-validated, hostile keys stripped.
- **TOML/quickprovision imports**: fuzz-tested decode paths.

The property/fuzz suites throw mutated and truncated inputs at every
parser; parsers must never throw uncaught exceptions and must never
mis-associate keys.

## Destructive operations

Deletion of machines or disks requires explicit confirmation — always,
even when risky-action confirmations are relaxed in preferences.
Bulk operations exclude destructive work by design. `undo` exists
where it is physically possible (restoring from backup) and is honest
about where it is not.

## What stays out of scope by design

The app does not sandbox VMs (that is quickemu/qemu's domain), does
not implement its own crypto, and does not talk to network services
beyond the update check and image downloads. The threat model is a
local user managing local machines — the realistic adversaries are
corrupt files, hostile filenames/images metadata and the user's own
mistakes.
