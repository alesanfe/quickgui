import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/widgets/dispose_on_unmount.dart';

void main() {
  testWidgets('onDispose callbacks run when the subtree unmounts', (
    tester,
  ) async {
    var disposed = 0;
    await tester.pumpWidget(
      DisposeOnUnmount(
        onDispose: [() => disposed++, () => disposed += 10],
        child: const SizedBox(),
      ),
    );
    expect(disposed, 0);
    await tester.pumpWidget(const SizedBox());
    expect(disposed, 11);
  });

  // Dialog controllers must outlive the exit transition: the field
  // unmounts before its ancestor-owned controller is disposed, so the
  // "used after being disposed" assert never fires (debug-mode crash
  // the raw .whenComplete/await-then-dispose approaches hit).
  testWidgets('an ancestor-owned field controller disposes safely', (
    tester,
  ) async {
    final controller = TextEditingController();
    await tester.pumpWidget(
      MaterialApp(
        home: DisposeOnUnmount(
          onDispose: [controller.dispose],
          child: Scaffold(
            body: TextField(controller: controller, autofocus: true),
          ),
        ),
      ),
    );
    await tester.pump();
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    // The controller really was disposed — attaching a listener now
    // trips the debug "used after disposed" assertion.
    expect(() => controller.addListener(() {}), throwsA(anything));
  });
}
