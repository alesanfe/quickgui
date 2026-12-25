import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/create/application/conversion_slots.dart';

void main() {
  test('admissions beyond the cap queue until a slot frees', () async {
    final slots = ConversionSlots();
    final order = <String>[];
    final gate1 = Completer<void>();

    // First conversion occupies the only slot.
    final first = slots.run(1, () async {
      order.add('first-start');
      await gate1.future;
      order.add('first-end');
      return 1;
    });
    // Second must wait.
    final second = slots.run(1, () async {
      order.add('second-start');
      return 2;
    });

    await Future<void>.delayed(Duration.zero);
    expect(order, ['first-start']);

    gate1.complete();
    expect(await first, 1);
    expect(await second, 2);
    expect(order, ['first-start', 'first-end', 'second-start']);
  });

  test('cap zero bypasses the semaphore entirely', () async {
    final slots = ConversionSlots();
    final results = await Future.wait([
      for (var i = 0; i < 5; i++) slots.run(0, () async => i),
    ]);
    expect(results, [0, 1, 2, 3, 4]);
  });

  test('the slot is released even when the conversion throws', () async {
    final slots = ConversionSlots();
    await expectLater(
      slots.run(1, () async => throw StateError('qemu-img died')),
      throwsStateError,
    );
    // A second conversion must still be admitted — a leaked slot
    // would deadlock every later import.
    expect(await slots.run(1, () async => 42), 42);
  });

  test('fifo handoff — waiters admit in arrival order', () async {
    final slots = ConversionSlots();
    final order = <int>[];
    final gate = Completer<void>();
    final first = slots.run(1, () async {
      await gate.future;
    });
    final waiters = [
      for (var i = 0; i < 3; i++)
        slots.run(1, () async {
          order.add(i);
        }),
    ];
    await Future<void>.delayed(Duration.zero);
    gate.complete();
    await first;
    await Future.wait(waiters);
    expect(order, [0, 1, 2]);
  });
}
