import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/shared/components/molecules/filter_search_field.dart';

import '../support/harness/test_app.dart';

/// `value` is the documented query source for state-managed callers —
/// the field must display it and follow external changes, not just
/// feed the clear button's visibility.
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(testApp(home: Scaffold(body: child)));
    await tester.pumpAndSettle();
  }

  testWidgets('a non-empty value is shown in the field', (tester) async {
    await pump(
      tester,
      FilterSearchField(hint: 'Search', value: 'needle', onChanged: (_) {}),
    );
    final field = tester.widget<TextField>(find.byType(TextField));
    expect(field.controller!.text, 'needle');
  });

  testWidgets('an external value change updates the field text', (
    tester,
  ) async {
    var query = 'first';
    await pump(
      tester,
      StatefulBuilder(
        builder: (context, setState) => FilterSearchField(
          hint: 'Search',
          value: query,
          onChanged: (v) => setState(() => query = v),
        ),
      ),
    );
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      'first',
    );
    // Simulate the parent resetting the query (e.g. "clear filters")
    // — the visible field must follow, not stay stale.
    query = '';
    await tester.pumpWidget(
      testApp(
        home: Scaffold(
          body: FilterSearchField(
            hint: 'Search',
            value: query,
            onChanged: (_) {},
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller!.text,
      '',
    );
  });
}
