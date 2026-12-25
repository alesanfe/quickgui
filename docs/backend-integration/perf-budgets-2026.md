# Performance budgets — measured evidence

Frame profiling on real hardware (P0-058): the 950-row catalogue with real
SVG icons, scrolled programmatically at maximum velocity — a stress input
far beyond human scrolling. Method: `integration_test/perf_frame_test.dart`
collects `FrameTiming` straight from the engine during a `flutter drive`
run; widget tests cannot measure real raster.

## How to reproduce

```bash
flutter drive --driver=test_driver/integration_test.dart \
  --target=integration_test/perf_frame_test.dart --profile -d linux
# FrameTiming JSON → /tmp/quickgui_perf.json
```

The AGENTS.md sysroot recipe applies on hosts without GTK dev packages.
Profile mode is the meaningful configuration — debug builds inflate build
times 5–10× and say nothing about the shipped artifact.

## Measurements (2026-12-25, WSL2 + WSLg compositor, x86_64)

**Profile build** — the budget measurement:

| metric | p50 | p95 | max |
| --- | --- | --- | --- |
| build | 3.86 ms | 10.37 ms | 23.8 ms |
| raster | 4.84 ms | 17.97 ms | 35.6 ms |
| total span | 15.06 ms | 30.04 ms | 52.7 ms |

388 frames, jank (>16.7 ms span) 39.7 %.

**Debug build** (same scenario, for contrast): build p50 34.4 ms, jank
69.7 % — confirming debug numbers are meaningless for budgets.

## Interpretation

- **Build times — the part the Dart layer controls — are healthy**: p95
  10.4 ms fits inside the 16.7 ms frame with headroom. The 950-row
  catalogue renders lazily through `ListView.builder`; rows outside the
  viewport cost nothing.
- **Raster dominates the heavy frames**. The p95 raster of 18 ms is the
  WSLg software compositing path (no GPU pass-through in this
  environment), not the widget tree — build and raster overlap in the
  pipeline, so span exceeds either component. On hosts with real GPU
  compositing the raster path is expected to drop substantially; the
  recipe above reproduces the measurement there.
- The programmatic scroll flings 950 rows in seconds — human scroll
  velocities are an order of magnitude lower. The jank percentage is an
  upper bound under stress input on the slowest realistic compositor.

## What the numbers gate

These measurements are evidence, not a CI gate: frame timing varies with
host compositing too much for a portable assertion. The harness is
repeatable (`perf_frame_test.dart` plus the drive command) so regressions
can be re-measured on demand on any Linux host with a display.
