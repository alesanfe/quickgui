import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:quickgui/features/catalog/domain/operating_system.dart';
import 'package:quickgui/features/catalog/domain/option.dart';
import 'package:quickgui/features/catalog/domain/version.dart';
import 'package:quickgui/features/catalog/infrastructure/os_icon_assets.dart';
import 'package:quickgui/features/catalog/presentation/operating_system_selection.dart';
import 'package:quickgui/features/catalog/providers/catalog_providers.dart';

import '../test/support/harness/test_app.dart';

OperatingSystem _os(String code, {int versions = 2}) {
  final os = OperatingSystem(code.toUpperCase(), code);
  for (var v = 0; v < versions; v++) {
    final version = Version('2$v.0')..options.add(Option('edition-0', 'curl'));
    os.versions.add(version);
  }
  return os;
}

Map<String, Object?> _stats(List<ui.FrameTiming> frames) {
  List<double> ms(Duration Function(ui.FrameTiming) pick) =>
      [for (final f in frames) pick(f).inMicroseconds / 1000]..sort();
  double at(List<double> v, double p) =>
      v.isEmpty ? 0 : v[((v.length - 1) * p).round()];
  final build = ms((f) => f.buildDuration);
  final raster = ms((f) => f.rasterDuration);
  final span = ms((f) => f.totalSpan);
  final jank = frames.where((f) => f.totalSpan.inMilliseconds > 16).length;
  return {
    'frames': frames.length,
    'jankPct': frames.isEmpty ? 0 : ((jank * 10000) ~/ frames.length) / 100.0,
    'build': {'p50': at(build, .5), 'p95': at(build, .95), 'max': build.last},
    'raster': {
      'p50': at(raster, .5),
      'p95': at(raster, .95),
      'max': raster.last,
    },
    'span': {'p50': at(span, .5), 'p95': at(span, .95), 'max': span.last},
  };
}

/// Real-hardware frame profiling (VISTA-041): the 950-row catalogue
/// scrolled under a --profile build, FrameTimings collected from the
/// engine itself. Run via `flutter drive --profile -d linux` — a
/// widget-test run cannot produce real raster timings.
void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('catalogue scroll frame times (profile, real GPU)', (
    tester,
  ) async {
    final icons = await tester.runAsync(loadOsIcons) ?? const {};
    // Every row carries a real SVG so the raster path is the one
    // production runs — codes cycle through the bundled icon set.
    final keys = icons.keys.toList();
    final catalogue = [
      for (var i = 0; i < 950; i++) _os(keys[i % keys.length]),
    ];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          osCatalogueProvider.overrideWithValue(Future.value(catalogue)),
          osIconsProvider.overrideWithValue(icons),
        ],
        child: testApp(home: const OperatingSystemSelection()),
      ),
    );
    await tester.pumpAndSettle();

    final frames = <ui.FrameTiming>[];
    void collect(List<ui.FrameTiming> t) => frames.addAll(t);
    SchedulerBinding.instance.addTimingsCallback(collect);
    try {
      final list = find.byType(ListView);
      for (var i = 0; i < 12; i++) {
        await tester.fling(list, const Offset(0, -4000), 12000);
        await tester.pump();
      }
      await tester.pumpAndSettle();
      // FrameTiming callbacks land on a post-frame timer — flush real
      // async so the last frames of the scroll are included.
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 500)),
      );
    } finally {
      SchedulerBinding.instance.removeTimingsCallback(collect);
    }

    final stats = _stats(frames);
    await tester.runAsync(() async {
      await File('/tmp/quickgui_perf.json').writeAsString(jsonEncode(stats));
    });
    binding.reportData = {'catalogue_scroll': stats};
    // ignore: avoid_print
    print('PERF catalogue_scroll ${jsonEncode(stats)}');

    expect(frames, isNotEmpty, reason: 'no frames were timed');
    // Catastrophic-regression floor: 30 fps under the real raster
    // thread. The p95 numbers reported are the real verdict.
    expect(
      (stats['raster']! as Map)['p95'],
      lessThan(33.0),
      reason: 'raster p95 exceeds a 30fps frame budget',
    );
  });
}
