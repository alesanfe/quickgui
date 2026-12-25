import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

/// QGUI-P1-065: process-wide admission control for disk conversions.
/// qemu-img conversion is CPU- and IO-heavy; simultaneous conversions
/// thrash the disk both compete for, so admissions queue here instead.
final conversionSlotsProvider = Provider<ConversionSlots>(
  (ref) => ConversionSlots(),
);

/// A counting semaphore with handoff release. Dart's single-threaded
/// event loop makes the check-and-increment race-free as long as no
/// await sits between them — hence the synchronous fast path.
class ConversionSlots {
  int _active = 0;
  final List<Completer<void>> _waiters = [];

  /// Runs [action] once a slot is free. [cap] 0 means unlimited —
  /// the caller passes the live preference so a changed cap applies
  /// to the next admission without restarting anything.
  Future<T> run<T>(int cap, Future<T> Function() action) async {
    if (cap <= 0) return await action();
    await _acquire(cap);
    try {
      return await action();
    } finally {
      _release();
    }
  }

  Future<void> _acquire(int cap) async {
    if (_active < cap) {
      _active++;
      return;
    }
    final waiter = Completer<void>();
    _waiters.add(waiter);
    await waiter.future;
  }

  void _release() {
    if (_waiters.isNotEmpty) {
      // Direct handoff — the slot passes to the next waiter and the
      // count stays constant, so a flood of waiters can never
      // over-admit through the release path.
      _waiters.removeAt(0).complete();
    } else {
      _active--;
    }
  }
}
