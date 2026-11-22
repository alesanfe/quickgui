# ADR 0003: Multidimensional evidence-aware catalogue taxonomy

## Status: accepted

## Context
The download catalogue originally classified every OS under a single
flat `category` string (`Popular`, `Linux`, `Windows`, `Utility`,
`Other`, …). That mixed orthogonal concepts — what a system *is*
(family/base), what it is *for* (purpose/audience), how it is
*distributed* (desktop/architecture/install media), and whether the
*project* is alive — and pushed ~40% of entries into `Other`. Users
could not express queries like "Debian-based, security-oriented, Live
ISO, x86-64, active, verified, unattended-installable".

## Decision
Every catalogue row carries structured claims across independent
dimensions, each backed by typed `CatalogEvidence` (source, kind,
observedAt, optional reviewAfter):

- **Identity**: `family`, `base` — what the system is.
- **Intent**: `purpose`, `audience` — what it is for.
- **Artifact facts**: `desktop`, `architecture`, `install`, release
  model, format, size, checksum, language, requirements.
- **Project state**: active / discontinued / archived / experimental,
  download availability.
- **Provenance**: editorial claims expire (`reviewAfter`, 6-month
  cadence); backend/test evidence may stay non-expiring.

Claims are only valid when the tag exists in the generated vocabulary
and the evidence kind matches the tag's execution class
(`CatalogClaim.isValid`). The 9-dimension audit
(`tool/audit_catalog.dart`) projects every system onto the mandatory
dimensions and gates regressions via a committed baseline.

## Consequences
- Filters compose: OR within a facet category, AND across categories —
  the same rule in catalogue chips, version facets and option facets.
- `Other` is no longer a dumping ground; unmapped tags surface in the
  audit report as structured-data candidates instead of being hidden.
- Editorial truthfulness is enforced by dates, not memory: stale
  evidence fails `catalog_curation_evidence_test.dart`.
- Cost: vocabulary and labels are generated artifacts — see ADR 0004.
