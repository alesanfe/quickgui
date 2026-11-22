# ADR 0004: Single generated vocabulary source

## Status: accepted

## Context
Tag membership was declared in three places that drifted: the Dart
`_vocabulary` map (17 `CatalogTagCategory` runtime sets), the JSON
`tag-vocabulary.json` (9 audit dimensions), and a hand-maintained
`catalogTags` single-category shim. The audit counted 1,162 "fallback"
labels because it scored dimension-vocabulary ids that are never
rendered, while UI labels came from a `switch` that could silently
miss emitted ids.

## Decision
`assets/catalog/tag-vocabulary.json` is the single source of truth:
`dimensions` (9 audit projections), `categories` (17 runtime UI
sets), `aliases`, canonical architectures, and a machine-readable
`labels` map. `tool/generate_vocabulary.dart` emits
`lib/features/catalog/domain/tag_vocabulary.g.dart`; `--check` mode
fails on drift and runs in CI. `catalogTagCategories`, canonical
architecture ids and `catalogTagLabels` all derive from the
generated file; `catalogTags` is deprecated (multi-category
membership made the flat map lossy — it shadowed tags).

Backend-declared artifact tags (`metadata.artifacts[].tags` in
`catalog.json` → `--list-json`) win over local heuristics;
`editionTagsFor` fires only when the `tags` key is absent, and an
explicit `[]` suppresses fallback. Telemetry exposes
`editionTagsDeclared` so fallback usage is measurable.

## Consequences
- One edit point: vocabulary changes are data edits, reviewed as JSON.
- Drift is a build failure, not a runtime surprise: JSON↔generated,
  JSON↔label-switch (`tag_label_drift_test.dart`), and declared-tag
  membership (`artifact_tags_drift_test.dart`) are all gated.
- Label quality is scored on *emitted runtime ids* (314/314 explicit),
  not on latent dimension vocabulary.
