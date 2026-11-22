# Structured Quickemu contract

How quickgui executes VM commands and what it guarantees.

## Executor

`StructuredQuickemu` (`lib/infrastructure/quickemu/structured_quickemu.dart`)
runs every command as `quickemu <args> --format json` with arguments passed
as a list (no string concatenation), separate stdout/stderr capture and:

- **Timeouts by category** — explicit call timeout → instance default →
  category default (short: status/list/pause/resume/monitor/send-keys;
  medium: doctor/screenshot/delete-plan/snapshots/shutdown; long: clone,
  resize, export/import, backups). Timeout → `BACKEND_TIMEOUT`.
- **Output limit** — stdout/stderr bounded at 4 MB; over the limit the
  process is drained and the command fails with
  `BACKEND_OUTPUT_TOO_LARGE` (never silently truncated).
- **Cancellation** — `cancelSignal` + `onStarted` let callers attach the
  spawned process; cancellation kills gracefully (SIGTERM, escalating to
  SIGKILL after ~3 s) and surfaces `AppFailure(kind: cancelled, code:
  CANCELLED)` — Activity records it as *cancelled*, not failed.

## Envelope validation

The v1 envelope is decoded and checked in `resolve()`:

- `schemaVersion`, `command`, `success`, `data`, `warnings`, `errors`,
  `meta` (`requestId`, `operationId`) are required/typed.
- **Coherence**: `success:true` + non-zero exit code, or
  `success:false` + exit 0 → `INCOHERENT_RESPONSE`.
- `command` mismatch → `COMMAND_MISMATCH`.
- Backend-reported failure → `COMMAND_FAILED` with the envelope's
  error list.
- Missing/malformed envelope → a typed `AppFailure`
  (`kind: backendContract`) carrying one of the envelope-absence
  codes (`EMPTY_RESPONSE`, `MALFORMED_JSON`, `UNEXPECTED_SHAPE`,
  `MISSING_SCHEMA_VERSION`). There is no text-protocol fallback:
  quickemu is Go-only and the v1 envelope is the single contract.

## Single-protocol policy

`runVmAction` (`lib/features/machines/application/structured_action.dart`)
is the single call-site policy for UI actions that display command
output:

- Calls `VirtualizationBackend.runVmJson` and projects `data` onto a
  `ProcResult` (`data.reply`/`data.message`, compact JSON otherwise).
- **Any `AppFailure` propagates as a failed `ProcResult`** with the
  typed `userMessage` — an incoherent or missing envelope never
  degrades into ad-hoc text parsing.
- Read-only queries that do not display output call `runVmJson`
  (or a typed port method) directly; mutating lifecycle operations go
  through `trackedBackendProvider`, which journals them for Activity.

## Typed failures → Activity

`AppFailure` carries `kind`, `code`, `message` and `retryable`.
`ActivityController.run` maps it to `OperationState.failed` /
`cancelled` and persists `failureCode`/`retryable` in history, plus a
safe `RetrySpec` (logical command, normalised args, `regeneratesPlan`,
`requiresConfirmation`, `idempotent`). Retry re-dispatches through
`runVmJson` — destructive operations regenerate the delete plan and
re-ask for confirmation.

## IDs and observability

`AppLog.event` writes structured records (`requestId`, `operationId`,
`vm`, `command`, `durationMs`, `exitCode`, `failureCode`) into
`LogStore` — a bounded local ring (200) exported by the diagnostics
report.
