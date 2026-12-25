import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/core/io/atomic_file_io.dart';

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('qg-atomic-'));
  tearDown(() => dir.deleteSync(recursive: true));

  test('writeStringAtomicSync lands the content and leaves no residue', () {
    final path = '${dir.path}/data.conf';
    writeStringAtomicSync(path, 'key="value"\n');
    expect(File(path).readAsStringSync(), 'key="value"\n');
    final residue = dir
        .listSync()
        .where((e) => e.path.contains('quickgui-tmp'))
        .toList();
    expect(residue, isEmpty);
  });

  test('overwrite replaces the previous content completely', () {
    final path = '${dir.path}/data.conf';
    writeStringAtomicSync(path, 'first\n');
    writeStringAtomicSync(path, 'second\n');
    expect(File(path).readAsStringSync(), 'second\n');
  });

  test('writeBytesAtomicSync is byte-faithful — no UTF-8 round-trip', () {
    final path = '${dir.path}/blob.bin';
    // 0xFF alone is invalid UTF-8: a string round-trip would mangle it.
    final bytes = [0xFF, 0x00, 0x41, 0xFE];
    writeBytesAtomicSync(path, bytes);
    expect(File(path).readAsBytesSync(), bytes);
  });

  test('a failure writing the target cleans the staging file', () {
    // Target inside a missing directory: the staging write itself
    // throws before any rename, and nothing may be left behind.
    final path = '${dir.path}/missing-dir/data.conf';
    expect(
      () => writeStringAtomicSync(path, 'x'),
      throwsA(isA<FileSystemException>()),
    );
    final residue = dir
        .listSync(recursive: true)
        .where((e) => e.path.contains('quickgui-tmp'))
        .toList();
    expect(residue, isEmpty);
  });
}
