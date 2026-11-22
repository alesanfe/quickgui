import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/layout/app_breakpoints.dart';

void main() {
  test('size classes land on the band edges', () {
    expect(AppBreakpoints.classOf(0), AppSizeClass.compact);
    expect(AppBreakpoints.classOf(639), AppSizeClass.compact);
    expect(AppBreakpoints.classOf(640), AppSizeClass.medium);
    expect(AppBreakpoints.classOf(899), AppSizeClass.medium);
    expect(AppBreakpoints.classOf(900), AppSizeClass.expanded);
    expect(AppBreakpoints.classOf(1199), AppSizeClass.expanded);
    expect(AppBreakpoints.classOf(1200), AppSizeClass.wide);
  });

  testWidgets('context helpers follow the window width', (tester) async {
    late BuildContext captured;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            captured = context;
            return const SizedBox();
          },
        ),
      ),
    );
    tester.view.physicalSize = const Size(500, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pump();
    expect(captured.sizeClass, AppSizeClass.compact);
    expect(captured.isExpandedUp, isFalse);
    expect(captured.prefersCompactControls, isTrue);

    tester.view.physicalSize = const Size(1000, 800);
    await tester.pump();
    expect(captured.sizeClass, AppSizeClass.expanded);
    expect(captured.isExpandedUp, isTrue);
    expect(captured.prefersCompactControls, isFalse);
    expect(captured.showsActionLabels, isFalse);

    tester.view.physicalSize = const Size(1300, 900);
    await tester.pump();
    expect(captured.showsActionLabels, isTrue);
  });

  testWidgets('enlarged text compacts controls at any width', (tester) async {
    late BuildContext captured;
    tester.view.physicalSize = const Size(1300, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
        child: MaterialApp(
          home: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      ),
    );
    expect(captured.hasEnlargedText, isTrue);
    expect(captured.prefersCompactControls, isTrue);
    expect(captured.showsActionLabels, isFalse);
  });
}
