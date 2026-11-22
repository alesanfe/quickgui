# ADR 0001: VirtualizationBackend boundary

## Status: accepted

## Context
quickgui originally invoked `quickemu`/`quickget` via raw `Shell().run`
calls scattered across pages, coupling UI to CLI internals.

## Decision
All external virtualization operations go through `VirtualizationBackend`,
implemented by `QuickemuBackend` over the v1 JSON envelope
(`--format json` → `runVmJson`/`runVmAction`). Presentation code never
spawns processes directly; use cases return typed `Result`/`Failure`.

*Amended:* the text/CSV parsing fallbacks were removed once quickemu
went Go-only — the envelope is the single protocol, and non-envelope
output surfaces as a typed `backendContract` failure.

## Consequences
- Tests run with `FakeVirtualizationBackend` — no VM or quickemu needed.
- A backend that cannot emit the v1 envelope is unsupported: calls fail
  with typed `AppFailure`s instead of degrading silently.
- Backend absence/incompatibility surfaces as typed failures.
