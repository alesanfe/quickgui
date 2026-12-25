import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/telemetry/metrics_sampler.dart';
import 'package:quickgui/core/logging/app_logging.dart';

import '../../../support/harness/test_app.dart';

/// Installs the sampler from a real widget tree — the production call
/// site — then drives fake-async time across sampling windows.
class _Host extends ConsumerWidget {
  const _Host();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    MetricsSampler.install(ref);
    return const SizedBox();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    LogStore.reset();
    MetricsSampler.enabledOverride = true;
    MetricsSampler.window = const Duration(seconds: 2);
    MetricsSampler.frameCount = 0;
  });

  tearDown(() {
    MetricsSampler.dispose();
    MetricsSampler.enabledOverride = null;
    MetricsSampler.window = const Duration(seconds: 10);
    MetricsSampler.frameCount = 0;
  });

  testWidgets('emits a structured metrics record per window', (tester) async {
    await tester.pumpWidget(ProviderScope(child: testApp(home: const _Host())));
    await tester.pump();

    // No report before the first window elapses.
    expect(
      LogStore.records.where((r) => r.message.contains('metrics.window')),
      isEmpty,
    );

    await tester.pump(const Duration(seconds: 2));

    final reports = LogStore.records
        .where((r) => r.message.contains('metrics.window'))
        .toList();
    expect(reports, hasLength(1));
    final message = reports.single.message;
    // The structured surface the diagnostics export carries — every
    // field the letter asks for, present and machine-parseable.
    for (final field in [
      'rss_mb=',
      'active_ops=',
      'ops_started=',
      'ops_finished=',
      'events_per_s=',
      'frames=',
      'elements=',
      'backend_watches=',
      'managed_processes=',
    ]) {
      expect(message, contains(field), reason: 'missing $field');
    }
    // The element walk ran against the real tree — a positive count.
    final elements = int.parse(
      RegExp(r'elements=(\d+)').firstMatch(message)!.group(1)!,
    );
    expect(elements, greaterThan(0));

    // The periodic timer must not outlive the body — fake-async
    // fails the test on pending timers before tearDown runs.
    MetricsSampler.dispose();
  });

  testWidgets('windows accumulate: a second report follows the first', (
    tester,
  ) async {
    await tester.pumpWidget(ProviderScope(child: testApp(home: const _Host())));
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 2));

    final reports = LogStore.records.where(
      (r) => r.message.contains('metrics.window'),
    );
    expect(reports.length, greaterThanOrEqualTo(2));
    MetricsSampler.dispose();
  });

  testWidgets('respects the opt-in gate when the override is off', (
    tester,
  ) async {
    MetricsSampler.enabledOverride = false;
    await tester.pumpWidget(ProviderScope(child: testApp(home: const _Host())));
    await tester.pump(const Duration(seconds: 4));

    expect(
      LogStore.records.where((r) => r.message.contains('metrics.window')),
      isEmpty,
    );
  });

  testWidgets('a sampler that observes throws nothing — best-effort by '
      'construction', (tester) async {
    await tester.pumpWidget(ProviderScope(child: testApp(home: const _Host())));
    // Frames pump through the timings callback without exceptions even
    // with no operations, no machines and an empty history.
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
    MetricsSampler.dispose();
  });
}
