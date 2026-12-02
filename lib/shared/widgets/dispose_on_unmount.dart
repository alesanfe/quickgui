import 'package:flutter/widgets.dart';

/// Runs [onDispose] callbacks when this widget unmounts.
///
/// Dialog helpers create their TextEditingControllers/ValueNotifiers
/// outside the widget tree, where nothing ever disposes them — and
/// disposing in `.whenComplete`/right after `await showDialog` crashes,
/// because the pop future resolves at `didPop` while the exit
/// transition still rebuilds the field ("used after being disposed").
///
/// Element unmount is leaf-to-root: this widget's `State.dispose` runs
/// after descendant text fields have detached, so the resources are
/// released exactly when it is safe.
class DisposeOnUnmount extends StatefulWidget {
  const DisposeOnUnmount({
    required this.onDispose,
    required this.child,
    super.key,
  });

  /// Tear-offs like `controller.dispose`, run once at unmount.
  final List<VoidCallback> onDispose;

  final Widget child;

  @override
  State<DisposeOnUnmount> createState() => _DisposeOnUnmountState();
}

class _DisposeOnUnmountState extends State<DisposeOnUnmount> {
  @override
  void dispose() {
    for (final dispose in widget.onDispose) {
      dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
