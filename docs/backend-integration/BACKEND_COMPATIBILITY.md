# Backend compatibility contract (quickgui ↔ quickemu)

This is the **normative** contract between quickgui and the external
`quickemu`/`quickget` executables. `quickemu.md` (same directory)
describes the wiring; this file pins down what is stable, what is
internal, and how each side must degrade. Upstream source of truth:
quickemu `docs/architecture/public-cli-contract.md`.

## Supported surface

quickgui consumes the backend **only** through:

1. **`quickemu --capabilities`** — machine-readable capability
   descriptor (JSON, schema v1). Reported `schemaVersion` and
   capability flags are the versioning mechanism; quickgui branches on
   capabilities, **never** on `applicationVersion`.
2. **`--format json`** — versioned JSON envelopes for `--status`,
   `--list-vms`, and the structured command set routed through
   `StructuredQuickemu` (`lib/infrastructure/quickemu/`). Shapes are
   declared in quickemu `schemas/v1/`.
3. **`quickget --list-json`** — OS catalogue.
4. **`.conf` files** — `key="value"` VM configs via `VmConfigFileStore`
   (atomic writes, fingerprints, `.bak` rotation, three-way merges).

Minimum supported backend: quickemu **≥ 4.9.8** emitting the v1 JSON
envelope (`minimum_version` in
`assets/capabilities/capability_manifest.json`, `contract_version: 1`).

## Envelope rules

- quickgui always appends `--format json` for structured calls; the
  backend MUST answer with the v1 envelope `{ success, data|error,
  command, schemaVersion, ... }`.
- **Non-envelope output is a typed contract failure** — never
  reinterpreted as text, never silently retried as human output.
- Human output (`--format human`, the default) is **not** a stable API
  and must not be parsed for machine decisions.
- `success: false` or a non-zero exit is a failure regardless of body
  content; stdout/stderr/exitCode stay separate (see
  `StructuredQuickemu`).

## Exit codes

| Code | Meaning |
|------|---------|
| 0 | Success — including "VM stopped" / "nothing to do" answers. |
| 1 | Failure: bad args, missing conf/tool, action failed. |
| 2 | Reserved — do not rely on it. |

## Stability policy

- `schemaVersion` bumps **only** on breaking changes; additive fields
  keep the same version. quickgui MUST tolerate unknown additive fields.
- A capability flag absent from `--capabilities` means the operation is
  unsupported on that backend — quickgui MUST hide/disable the GUI
  action rather than call it and parse the failure.
- `.conf` keys quickgui does not understand MUST be preserved verbatim
  on write (three-way merge already guarantees this).
- Runtime artefacts (`*.pid`, `*.ports`, `*.sock`) are best-effort;
  prefer `--list-vms`/`--status --format json` for liveness.

## Degradation order

When a structured call cannot be satisfied:

1. Use a declared capability alternative (different flag/subcommand).
2. Fall back to CSV/text parsing **only** where a documented fallback
   exists (older backends pre-envelope) — see the exhaustive list below.
3. Otherwise surface a typed `AppFailure` with an actionable message —
   never a raw process error.

### Documented legacy fallbacks (exhaustive)

Exactly two operations may degrade for pre-envelope backends, and only
when the structured command **fails to execute** (non-zero exit, spawn
failure). Every use is recorded in `LegacyTelemetry` and surfaced on
the diagnostics screen:

| Operation | Structured form | Legacy fallback |
|-----------|-----------------|-----------------|
| OS catalogue | `quickget --list-json` | `quickget --list-csv` |
| VM inventory | `quickemu --list-vms --format json` | scan `*.conf` in the working directory |

**Malformed output at the protocol level is never a fallback trigger.**
When a structured command exits 0 but its output cannot be parsed at
all — an unparseable envelope, or an unparseable `--list-json`
document, which *is* the protocol surface — quickgui reports a typed
`backendContract` failure (e.g. `MALFORMED_CATALOGUE_JSON`). Re-reading
a corrupt backend through a secondary format would mask the corruption.

**Malformed payload shapes inside a valid envelope degrade, but never
silently.** A success envelope whose `data` carries a wrong-shaped or
missing payload field (e.g. `vms` not being a list) triggers the
deliberate resilience policy: skip the broken elements or degrade to
the documented fallback — and the degradation is recorded in
`LegacyTelemetry` so it is visible on the diagnostics screen.

## Host prerequisites (runtime, not contract)

The contract assumes a working quickemu install. Host deps the GUI
cannot fix but MUST diagnose clearly: `qemu-system-*`, `qemu-img`,
`swtpm`, KVM (`/dev/kvm`), GTK3, and on macOS both Homebrew prefixes.
See `../release/artifact-support-matrix.md` → *Portable artifacts*.

## Versioning & compatibility tests

- `test/capabilities/` enforces the "no orphan capability" invariant
  against `capability_manifest.json`.
- `test/integration/` + `test/support/real_backend_probe.dart` resolve
  the newest v1 backend automatically (`../quickemu/bin/quickemu` →
  PATH `quickemu` → `/usr/bin/quickemu`), probing `--capabilities
  --format json`; non-envelope backends skip cleanly.
- `test/contract/` pins envelope shapes.

*If quickemu changes a stable surface, this doc and
`capability_manifest.json` change in the same commit.*
