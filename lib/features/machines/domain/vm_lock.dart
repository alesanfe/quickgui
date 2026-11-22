import 'dart:convert';

import 'package:crypto/crypto.dart';

/// SEC-04: app-level access lock for a VM. This is a UI gate — the PIN
/// hash lives in app preferences, never in the .conf, so it survives
/// conf exports without leaking. It is deliberately NOT encryption:
/// the VM directory stays readable on disk; the lock only stops casual
/// operations through Quickgui.
class VmLock {
  const VmLock._();

  static String keyFor(String vm) => 'vmlock.$vm';

  static String hash(String pin) =>
      sha256.convert(utf8.encode('quickgui-lock:$pin')).toString();

  /// True when [stored] is a non-empty hash, i.e. the VM is locked.
  static bool isLocked(Object? stored) => stored is String && stored.isNotEmpty;

  static bool verify(String pin, Object? stored) =>
      isLocked(stored) && hash(pin) == stored;

  /// 4+ chars, same spirit as a desktop PIN without pretending to be
  /// cryptography-grade.
  static String? validate(String? pin) {
    final p = pin ?? '';
    if (p.length < 4) return 'min4';
    return null;
  }
}
