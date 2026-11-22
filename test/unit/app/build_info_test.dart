import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// REL-001/REL-003: `BuildInfo.version`/`buildNumber` are compile-time
/// constants (the early `--version` path cannot await
/// `package_info_plus`). This test is the drift gate — bumping
/// `pubspec.yaml`'s `version:` without updating `build_info.dart`
/// fails here.
void main() {
  test('BuildInfo constants match pubspec.yaml version', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final m = RegExp(
      r'^version:\s*(\d+\.\d+\.\d+)\+(\d+)\s*$',
      multiLine: true,
    ).firstMatch(pubspec);
    expect(m, isNotNull, reason: 'pubspec.yaml lacks version: X.Y.Z+N');
    // Read the consts via source so this test needs no app imports.
    final src = File('lib/app/build_info.dart').readAsStringSync();
    final ver = RegExp(r"version = '(\d+\.\d+\.\d+)'").firstMatch(src);
    final build = RegExp(r"buildNumber = '(\d+)'").firstMatch(src);
    expect(
      ver?.group(1),
      m!.group(1),
      reason: 'BuildInfo.version drifted from pubspec.yaml',
    );
    expect(
      build?.group(1),
      m.group(2),
      reason: 'BuildInfo.buildNumber drifted from pubspec.yaml',
    );
  });
}
