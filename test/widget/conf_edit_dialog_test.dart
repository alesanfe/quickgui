import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/presentation/shared/conf_edit_dialog.dart';

import '../support/harness/test_app.dart';

/// The dialog now writes through the store's atomic pipeline — these
/// tests pin the user-visible outcome (edited conf content) and the
/// invisible one (no staging residue, no torn write surface).
void main() {
  setUpAll(TestLocalizationsDelegate.preload);

  late Directory dir;
  late File conf;
  setUp(() {
    dir = Directory.systemTemp.createTempSync('qg_confedit_');
    conf = File('${dir.path}/vm1.conf')
      ..writeAsStringSync('guest_os="linux"\nram="2G"\ncpu_cores="2"\n');
  });
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  Future<void> openDialog(WidgetTester tester) async {
    await tester.pumpWidget(
      testApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => FilledButton(
              onPressed: () => showConfEditDialog(
                context,
                confPath: conf.path,
                vmName: 'vm1',
                title: 'Resources',
                keys: const {'ram': 'Memory', 'cpu_cores': 'CPUs'},
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  testWidgets('editing a key rewrites the conf with the new value', (
    tester,
  ) async {
    await openDialog(tester);
    // The memory field is the first — replace its content.
    await tester.enterText(find.byType(TextField).first, '4G');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final written = conf.readAsStringSync();
    expect(written, contains('ram="4G"'));
    expect(written, contains('cpu_cores="2"'));
    expect(written, contains('guest_os="linux"'));
  });

  testWidgets('save leaves no staging residue next to the conf', (
    tester,
  ) async {
    await openDialog(tester);
    await tester.enterText(find.byType(TextField).first, '8G');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final residue = dir
        .listSync()
        .where((e) => e.path.contains('quickgui-tmp'))
        .toList();
    expect(residue, isEmpty);
    expect(conf.readAsStringSync(), contains('ram="8G"'));
  });

  testWidgets('an edit to a duplicated key sticks — bash last-wins', (
    tester,
  ) async {
    // bash `source` semantics: the LAST assignment wins. The editor
    // displays the last value, so rewriting only the first occurrence
    // leaves the duplicate winning — the edit silently never applies.
    conf.writeAsStringSync('ram="2G\nram="2G\ncpu_cores="2\n');
    await openDialog(tester);
    await tester.enterText(find.byType(TextField).first, '4G');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();

    final written = conf.readAsStringSync();
    final ramLines = written
        .split('\n')
        .where((l) => l.startsWith('ram='))
        .toList();
    // The effective (last) line must carry the edit, or quickemu — and
    // the editor itself on next open — still reads the old value.
    expect(ramLines.last, 'ram="4G"');
  });

  testWidgets('cancel leaves the conf byte-identical', (tester) async {
    final before = conf.readAsStringSync();
    await openDialog(tester);
    await tester.enterText(find.byType(TextField).first, '16G');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(conf.readAsStringSync(), before);
  });
}
