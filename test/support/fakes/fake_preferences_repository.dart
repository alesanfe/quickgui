import 'dart:async';

import 'package:quickgui/features/settings/application/ports/preferences_repository.dart';

class FakePreferencesRepository implements PreferencesRepository {
  final store = <String, Object?>{};

  /// When set, `set` parks on this completer — lets a widget test hold
  /// an in-flight write (and the async chain above it) mid-flight.
  Completer<void>? setGate;

  @override
  Future<Object?> get(String key) async => store[key];

  @override
  Future<void> set(String key, Object? value) async {
    await setGate?.future;
    store[key] = value;
  }

  @override
  Future<void> remove(String key) async => store.remove(key);

  @override
  Future<Set<String>> keys() async => store.keys.toSet();

  Future<T?> getAs<T>(String key) async => store[key] as T?;
}
