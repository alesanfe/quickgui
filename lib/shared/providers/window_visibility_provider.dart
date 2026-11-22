import 'package:flutter_riverpod/flutter_riverpod.dart';

/// True while the app window is hidden or minimized — lets pollers
/// back off when nobody can see their output (QA-05 backpressure).
/// The app shell's `WindowListener` flips this flag; poll loops read
/// it with `ref.read` each iteration so a transition never rebuilds
/// or re-runs a watched stream.
final windowHiddenProvider = NotifierProvider<WindowHidden, bool>(
  WindowHidden.new,
);

class WindowHidden extends Notifier<bool> {
  @override
  bool build() => false;

  void apply({required bool hidden}) {
    if (state != hidden) state = hidden;
  }
}
