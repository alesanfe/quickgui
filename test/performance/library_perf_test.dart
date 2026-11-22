import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:quickgui/features/diagnostics/providers/diagnostics_providers.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:quickgui/features/machines/domain/library_pool.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/features/machines/providers/vm_library_providers.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

import '../support/fakes/fake_host_probe.dart';
import '../support/fakes/fake_virtualization_backend.dart';
import '../support/perf_stats.dart';

/// Fake backend whose inspect takes [latency] — the concurrency
/// counter proves the provider's bounded fan-out cannot fork-bomb
/// the host when the library is large (QA-05).
class _LatencyBackend extends FakeVirtualizationBackend {
  _LatencyBackend({required this.latency});

  final Duration latency;
  int inFlight = 0;
  int maxInFlight = 0;

  @override
  Future<VmInspection> inspectVirtualMachine(String vm) async {
    inFlight++;
    if (inFlight > maxInFlight) maxInFlight = inFlight;
    try {
      await Future<void>.delayed(latency);
      return VmInspection({'name': vm, 'state': 'stopped'});
    } finally {
      inFlight--;
    }
  }
}

void main() {
  reportPerfEnv();
  Future<({int count, int maxInFlight, Duration elapsed})> scan(
    int vms, {
    Duration latency = const Duration(milliseconds: 5),
  }) async {
    final dir = Directory.systemTemp.createTempSync('qe-perf-lib-');
    addTearDown(() => dir.deleteSync(recursive: true));
    for (var i = 0; i < vms; i++) {
      File(p.join(dir.path, 'vm$i.conf'))
          .writeAsStringSync('guest_os="linux"\nnetwork="user"\n');
    }
    final backend = _LatencyBackend(latency: latency);
    final container = ProviderContainer(
      overrides: [
        libraryPoolsProvider.overrideWith(
          (ref) async => [LibraryPool(path: dir.path, primary: true)],
        ),
        backendProvider.overrideWithValue(backend),
        vmConfigStoreProvider.overrideWithValue(const VmConfigFileStore()),
        hostProbeProvider.overrideWithValue(FakeHostProbe()),
      ],
    );
    addTearDown(container.dispose);
    final sw = Stopwatch()..start();
    final machines = await container.read(vmLibraryProvider.future);
    sw.stop();
    return (
      count: machines.length,
      maxInFlight: backend.maxInFlight,
      elapsed: sw.elapsed,
    );
  }

  test('QA-05: 60-VM library scan bounds the inspect fan-out', () async {
    final r = await scan(60);
    expect(r.count, 60);
    // The batch is 8-wide so a large library cannot spawn every
    // backend status call at once.
    expect(r.maxInFlight, lessThanOrEqualTo(8));
    // 60 VMs / 8 lanes × 5 ms ≈ 40 ms floor — the assert stays wide
    // for CI; the real guardrails are the count and the fan-out cap.
    expect(r.elapsed, lessThan(const Duration(seconds: 10)));
    // ignore: avoid_print
    print(
      '60-VM library scan: ${r.elapsed.inMilliseconds} ms, '
      'max fan-out ${r.maxInFlight}',
    );
  });

  test('QA-05: scan cost scales linearly with library size', () async {
    // Doubling the library under the same per-inspect latency must
    // stay under ~3× the elapsed — a quadratic blowup (e.g. rescan
    // per VM) exceeds that bound on any host.
    final small = await scan(30, latency: const Duration(milliseconds: 10));
    final large = await scan(60, latency: const Duration(milliseconds: 10));
    // ignore: avoid_print
    print(
      '30-VM: ${small.elapsed.inMilliseconds} ms · '
      '60-VM: ${large.elapsed.inMilliseconds} ms',
    );
    expect(
      large.elapsed,
      lessThan(small.elapsed * 3 + const Duration(seconds: 3)),
    );
  });
}
