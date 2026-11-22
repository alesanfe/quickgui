# ADR 0005: Typed download failures and resumable retry

## Status: accepted

## Context
quickget failures reached the UI as raw stderr text and an exit code.
The activity journal could not distinguish "retry will probably work"
from "the catalogue entry is wrong", so Retry either spammed doomed
commands or gave up on transient network faults. quickget already
stages downloads as `.part` files and resumes them on identical argv —
the GUI just never re-issued the same command.

## Decision
`lib/features/downloads/domain/download_failure.dart` classifies
quickget output into stable machine-readable codes
(`DOWNLOAD_HTTP_*`, `DOWNLOAD_CHECKSUM_MISMATCH`,
`DOWNLOAD_BAD_PAYLOAD`, `DOWNLOAD_NETWORK`, `DOWNLOAD_NO_SPACE`,
`DOWNLOAD_PERMISSION`, `DOWNLOAD_URL_UNRESOLVED`,
`DOWNLOAD_UNSUPPORTED_URL`, `DOWNLOAD_USAGE`, `DOWNLOAD_SIGNAL`,
`DOWNLOAD_EXCEPTION`, fallbacks `DOWNLOAD_FAILED`/`DOWNLOAD_EXIT_*`)
with an explicit retry policy: transient faults retryable, permanent
catalogue/argument/disk/permission faults not.

`RetrySpec.parameters` carries the structured download payload (OS,
release, edition, flags, directory, configuration); the
`activityRetryHandlersProvider` dispatch re-issues **identical**
quickget argv so `.part` staging resumes, and
`ActivityController.completeRetry` resolves the original entry as
recovered or requires-action. History stores a bounded diagnostic
tail, not the raw 64 KB blob; failures emit `AppLog.download` events
into the diagnostics export.

## Consequences
- Retry is honest: only faults where re-running the same command can
  plausibly succeed are retryable; everything else tells the user what
  to fix.
- Resume is free — identical argv means quickget picks up `.part`.
- The classifier is pure domain code: 12 unit tests + seeded property
  tests pin the HTTP boundary, checksum rule, scheme case-insensitivity
  and message bounding; mutation campaign killed 4/4 mutants
  (docs/testing/mutation.md).
