# ADR 0006: In-repo property-testing harness

## Status: accepted

## Context
E11 required property-based tests for high-risk domain/application
behaviour (total orders, classification boundaries, parser totality,
serialization round-trips). `glados` — the obvious Dart choice — is
unmaintained (1.1.7, 2023, SDK constraint `<3.0.0`) and cannot run on
Dart 3.13.

## Decision
`test/support/property_testing.dart` provides deterministic seeded
generators (seeded `Random`, string/int/map/list/JSON generators,
shrink/totality helpers, iteration control). Suites live in
untagged `test/property/` so they run in every fast CI lane:

- `domain_properties_test.dart` — failure classification/retry
  policy, message bounding, `compareVersionStrings` /
  `compareOptionStrings` total orders, facet grouping/matching,
  edition-tag mapping, artifact-row totality.
- `fuzz_parsers_test.dart` — malformed JSON/strings/bytes against
  catalogue, `--check-json`, response and contract parsers:
  degrade-or-reject, never an uncaught exception.
- `serialization_properties_test.dart` — history entries, retry
  specs and contract envelopes survive JSON round-trips.

Manual mutation testing (`docs/testing/mutation.md`) complements the
suite: mutants are applied by hand on the highest-risk files. The
first E11 campaign killed 7/7 — two mutants survived every unit suite
and were caught only by the property corpus.

## Consequences
- No new dependency; generators are deterministic so failures
  reproduce from the seed.
- Properties state invariants (totality, monotonicity, round-trip),
  not examples — they keep working as the code evolves.
- Mutation evidence is manual but recorded: killed/survived verdicts
  and the pinning tests are in `docs/testing/mutation.md`.
