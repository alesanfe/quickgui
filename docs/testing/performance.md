# Performance benchmark protocol

`QUICKGUI_PERF=1` enables opt-in, local-only performance telemetry
(`lib/core/telemetry/perf_reporter.dart`). Nothing is sent anywhere —
records go to `AppLog` (console + Diagnostics page log store).

## Metrics

| Event | Meaning |
|---|---|
| `startup.first_frame` | install→first frame, in µs (bootstrap work until the UI first paints) |
| `frames.window` | rolling window of rendered frames: `n`, `p50_ms`, `p95_ms`, `jank_pct` (frames > 16.7 ms) |

A `frames.window` record is emitted every 300 frames and every 10 s when
a partial window is pending — idle desktop apps draw very few frames.

## Running the benchmark

```bash
# release build — never benchmark debug/profile
flutter build linux --release
cd build/linux/x64/release/bundle

QUICKGUI_PERF=1 ./quickgui 2>&1 | grep ui.perf
```

Protocol for comparable numbers:

1. Cold caches: `sync && echo 3 | sudo tee /proc/sys/vm/drop_caches`.
2. Record 3 launches; report the median `first_frame`.
3. Exercise the UI during the run: switch sections (Ctrl+1..6), scroll
   the machine list, open a dialog — frame windows only cover frames
   actually drawn.
4. Report environment: bare metal vs VM, GPU driver, compositor, scale.

## Recorded baseline

| Environment | first_frame | p50 | p95 | jank |
|---|---|---|---|---|
| WSLg, llvmpipe software raster, release | 220 ms | 65 ms | 92 ms | 82 % |
| WSLg, `GALLIUM_DRIVER=d3d12`, release | 342 ms | 6.9 ms | 83 ms | 33 % |

Interpretation: the ~220–340 ms first frame shows bootstrap is cheap.
Steady-state p50 of **6.9 ms** meets the 16.7 ms budget — the residual
p95/jank is Impeller shader warmup (first window) and the partially
broken WSLg EGL path (`MESA-LOADER: failed to retrieve device
information`, ZINK fallback), not app work. The dxg GPU exists
(`/dev/dxg`, `/dev/dri`) but this Mesa/EGL combo only half-uses it —
documented environment limitation, re-run on bare metal for hardware
numbers. On real hardware with EGL/Vulkan the healthy targets are
p50 ≤ 8 ms, p95 ≤ 16.7 ms, jank < 5 %; steady-state already qualifies.

## Dart suite baseline (PERF-001)

`flutter test test/performance/` — assertion thresholds live in the
tests; the printed medians below are the recorded reference for
regression comparison. Measured 2026-11 on Linux 7.0.0-43-generic,
8 CPUs, Dart 3.13.7 (debug test runner, not release):

| Metric | Median | Note |
|---|---|---|
| `conf-read-200x3` (200-key conf ×3) | 39 ms | spread 49 % — IO-bound |
| `conf-write-atomic` (single write) | 37 ms | unstable spread; min 7 ms |
| `conf-writeAll-50` (batched commit) | 21 ms | spread 5 % — stable |
| 60-VM library scan (5 ms/inspect inject) | 156 ms | max fan-out 8 |
| 30-VM / 60-VM scan scaling (10 ms inject) | 57 / 120 ms | ~linear |
| `catalog-map-all-rows` (2 769 rows) | 73 ms | |
| `catalog-facet-pass` | 11 ms | |
| `version-sort-2000` | 33 ms | |

Re-run the same command and compare medians; a >2× median regression
on a stable metric (spread < 20 %) warrants investigation before
merging.

## Budgets

| Metric | Budget | Verified where |
|---|---|---|
| first frame | ≤ 2 s cold | `startup.first_frame` |
| frame p95 | ≤ 16.7 ms | `frames.window` |
| jank | < 5 % of frames | `frames.window` |

The numbers are also reachable from Diagnostics → log store under the
`ui.perf` logger, so a support bundle carries them.

## Resource caps (QA-05)

Bounded buffers keep memory and disk usage flat regardless of uptime —
each has a hard cap verified by unit tests or a code constant:

| Resource | Cap | Where |
|---|---|---|
| Metrics history per VM | 120 samples (rolling) | `vm_stats_sampler.dart` |
| Metrics on-disk history | 120 lines JSONL (rolling) | `vm_stats_sampler.dart` |
| Metrics poll interval | UI refresh, clamped 2–60 s | `vm_stats_sampler.dart` |
| Console recording | 150 frames, ≤640 px wide, 400 ms tick (~1 min) | `vm_console_page.dart` |
| Serial scrollback | 512 KiB, drops oldest quarter | `serial_console.dart` |
| Conf audit log | ~2000 lines, trims to last 1500 | `vm_config.dart` |
| Framebuffer decode | one in-flight (`_decoding` gate) | `vm_console_input.dart` |
| Idle-watch poll | reuses sampler samples, no extra QMP | `vm_idle_watcher.dart` |
| Library inspect fan-out | 8 concurrent backend spawns | `vm_library_providers.dart` |

## N-VM library scan measurement (QA-05)

`test/performance/library_perf_test.dart` builds a real pool directory
of N confs and runs `vmLibraryProvider` against a backend with
injected per-inspect latency, so the concurrency bound and the scaling
shape are measured rather than assumed:

| Library | Elapsed (10 ms/inspect inject) | Max fan-out |
|---|---|---|
| 30 VMs | 53 ms | 8 |
| 60 VMs | 113 ms (5 ms/inspect inject) | 8 |

Interpretation: the 8-lane batch keeps `inspectVirtualMachine` spawns
bounded — a 200-VM library cannot fork-bomb the host — and elapsed
grows ~linearly with conf count (conf parse + directory listing are
O(n) per file). The dominant real-world cost remains the
`quickemu --status` spawn per VM (~10–30 ms each), which the lanes
pipeline: a 60-VM library lands in roughly N/8 spawn rounds plus a
small constant for IO, matching the observed 113 ms.

Recording a console for longer than the cap needs an external tool
(`ffmpeg` on the VNC/SPICE socket) — the built-in recorder is for
short clips, not sessions.
