import 'dart:io';

import 'package:test/test.dart';

// Architecture contract enforced by filesystem scan: feature domains
// never import Flutter, application layers never import widgets, and
// presentation never touches the backend implementation.
Iterable<File> dartFiles(String dir) {
  final d = Directory(dir);
  if (!d.existsSync()) return const [];
  return d
      .listSync(recursive: true)
      .whereType<File>()
      .where((f) => f.path.endsWith('.dart'));
}

/// Every feature directory — discovered, not listed, so a new feature
/// can't dodge the contract by being absent from a hardcoded list.
Iterable<File> featureFiles(String layer) =>
    dartFiles('lib/features').where((f) => f.path.contains('/$layer/'));

bool badImports(File f, Pattern p) => f.readAsStringSync().contains(p);

void main() {
  test('feature domains do not import flutter or dart:io', () {
    final bad = featureFiles('domain')
        .where(
          (f) => badImports(f, RegExp("import '(package:flutter|dart:io)")),
        )
        .map((f) => f.path)
        .toList();
    expect(bad, isEmpty, reason: bad.join(', '));
  });

  test('feature application layers do not import flutter widgets', () {
    final bad = featureFiles('application')
        .where((f) => badImports(f, "import 'package:flutter/"))
        .map((f) => f.path)
        .toList();
    expect(bad, isEmpty, reason: bad.join(', '));
  });

  /// QG-020: the domain layer is pure — `flutter`/`dart:io` are already
  /// banned above, but importing an infrastructure file would couple
  /// the pure layer to OS integration just as hard (VmEvent lived in
  /// `infrastructure/quickemu/` until QG-006 and the notifications
  /// domain reached in for it).
  test('feature domains do not import infrastructure implementations', () {
    final bad = featureFiles('domain')
        .where((f) => badImports(f, "import 'package:quickgui/infrastructure"))
        .map((f) => f.path)
        .toList();
    expect(bad, isEmpty, reason: bad.join(', '));
  });

  /// QG-020: application may not reach into infrastructure at all —
  /// the ports are its only boundary. `import_image.dart` lived here
  /// and pulled dialogs, pickers and runHost — it was UI flow, now in
  /// `create/presentation/`.
  test('application does not import infrastructure implementations', () {
    final bad = featureFiles('application')
        .where((f) => badImports(f, "import 'package:quickgui/infrastructure"))
        .map((f) => f.path)
        .toList();
    expect(bad, isEmpty, reason: bad.join(', '));
  });

  /// QG-020: core and shared are the bottom of the stack — importing a
  /// feature inverts the arrow. The pinned set is the existing debt:
  /// each entry must still import a feature (a stale exception is
  /// removed, not kept) and the set may only shrink.
  const allowedSharedFeatureImports = {
    // Ergonomic re-export of the settings preferences port — the port
    // itself lives in features/settings/application/ports.
    'preferences_repository_x.dart',
    'preferences_providers.dart',
    // Shared warning banner reads backend/preflight providers to
    // decide visibility — no port exists for that composite query yet.
    'dependency_warning.dart',
  };
  test('core and shared do not import feature code (pinned exceptions)', () {
    final bad = [...dartFiles('lib/core'), ...dartFiles('lib/shared')]
        .where(
          (f) =>
              badImports(f, "import 'package:quickgui/features") &&
              !allowedSharedFeatureImports.any((a) => f.path.endsWith(a)),
        )
        .map((f) => f.path)
        .toList();
    expect(bad, isEmpty, reason: bad.join(', '));
    for (final a in allowedSharedFeatureImports) {
      final still = [...dartFiles('lib/core'), ...dartFiles('lib/shared')]
          .where((f) => f.path.endsWith(a))
          .any((f) => badImports(f, "import 'package:quickgui/features"));
      expect(
        still,
        isTrue,
        reason:
            '$a is pinned but no longer imports features — '
            'remove the exception',
      );
    }
    expect(
      allowedSharedFeatureImports.length,
      lessThanOrEqualTo(3),
      reason: 'shared→feature exceptions may only shrink, never grow',
    );
  });

  test('presentation never imports the backend implementation', () {
    final bad = dartFiles('lib')
        .where((f) => f.path.contains('presentation'))
        .where((f) => badImports(f, 'quickemu_backend.dart'))
        .map((f) => f.path)
        .toList();
    expect(bad, isEmpty, reason: bad.join(', '));
  });

  /// Only the process/executor layer may spawn processes — new call
  /// sites for `Process.run`/`Process.start` elsewhere are a bug. The
  /// structured `runVmJson` contract is the only VM-action path; a raw
  /// `runAction` escape hatch no longer exists on the port.
  ///
  /// Governance (QGU-019): every entry must still exist and still
  /// contain a spawn call — a stale exception is removed, not kept.
  /// The exact set is pinned so growing it is a deliberate diff.
  const allowedProcess = {
    'host_process.dart',
    'system_process_runner.dart',
    'system_host_probe.dart',
    // PLAT-06 profile switch relaunches the app itself detached —
    // not a host command, and overridable via profileSwitchProvider
    // in tests.
    'profile_providers.dart',
  };
  test('no direct process spawns outside the boundary', () {
    final bad = dartFiles('lib')
        .where(
          (f) =>
              badImports(f, RegExp(r'Process\.(run|start)\(')) &&
              !allowedProcess.any((a) => f.path.endsWith(a)),
        )
        .map((f) => f.path)
        .toList();
    expect(bad, isEmpty, reason: bad.join(', '));
  });

  test('process-spawn exceptions stay justified and minimal', () {
    final spawnRe = RegExp(r'Process\.(run|start)\(');
    final seen = <String>{};
    for (final f in dartFiles('lib')) {
      if (spawnRe.hasMatch(f.readAsStringSync())) {
        for (final a in allowedProcess) {
          if (f.path.endsWith(a)) seen.add(a);
        }
      }
    }
    // Every allowed file must exist, still spawn, and be unique —
    // a file that stopped spawning loses its exception.
    for (final a in allowedProcess) {
      expect(
        seen.contains(a),
        isTrue,
        reason: '$a is allowlisted but spawns no process — remove it',
      );
    }
    expect(
      allowedProcess.length,
      lessThanOrEqualTo(4),
      reason:
          'process boundary exceptions may only shrink, never grow '
          'silently — justify each addition in review',
    );
  });

  /// Port signatures must not leak dart:io process types into the
  /// application layer — callers go through `ProcResult`/`RunningProc`
  /// (ports/proc.dart) so the boundary stays platform-free.
  test('application port signatures do not import dart:io', () {
    final bad = dartFiles('lib/features')
        .where(
          (f) => f.path.contains(
            '${Platform.pathSeparator}ports${Platform.pathSeparator}',
          ),
        )
        .where((f) => badImports(f, "import 'dart:io'"))
        .map((f) => f.path)
        .toList();
    expect(bad, isEmpty, reason: bad.join(', '));
  });

  /// Accessibility contract, verified live on AT-SPI: IconButton puts
  /// no `label` on its own Semantics node (material/icon_button.dart),
  /// and a `tooltip:` sits on a sibling node the Linux AT-SPI bridge
  /// never merges into the button's accessible name — icon-only
  /// buttons announce as unlabeled "button" to Orca. Every
  /// IconButton whose icon arg is a plain `Icon(...)` must carry a
  /// `semanticLabel` (it merges into the button node like a Text
  /// child's label does). Blocks wrapping the button in an outer
  /// Semantics(label:) merge pass via the 'labeledIcon' escape.
  test('icon-only IconButtons carry semanticLabel', () {
    final bad = <String>[];
    for (final f in dartFiles('lib')) {
      final src = f.readAsStringSync();
      for (final m in RegExp(r'IconButton\s*\(').allMatches(src)) {
        // Balanced-paren scan of the call block.
        var depth = 0;
        var j = m.end - 1;
        var end = -1;
        String? q;
        for (; j < src.length; j++) {
          final c = src[j];
          if (q != null) {
            if (c == r'\') j++;
            if (j < src.length && src[j] == q) q = null;
            continue;
          }
          if (c == "'" || c == '"') {
            q = c;
          } else if (c == '(') {
            depth++;
          } else if (c == ')') {
            depth--;
            if (depth == 0) {
              end = j;
              break;
            }
          }
        }
        if (end < 0) continue;
        final blk = src.substring(m.start, end);
        final im = RegExp(r'icon\s*:\s*(?:const\s+)?Icon\s*\(').firstMatch(blk);
        if (im == null) continue; // text/custom child — named elsewhere
        if (blk.contains('semanticLabel') || blk.contains('labeledIcon')) {
          continue;
        }
        final line = '\n'.allMatches(src.substring(0, m.start)).length + 1;
        bad.add('${f.path}:$line');
      }
    }
    expect(bad, isEmpty, reason: bad.join(', '));
  });

  /// QG-ARC-002: secrets must flow through providers, not direct
  /// infrastructure imports — a presentation file instantiating
  /// `SecretStore()` bypasses the DI seam and makes the credential
  /// path untestable. Pinned exceptions are the existing debt: each
  /// must still import the store (stale entries are removed, not
  /// kept) and the set may only shrink.
  const allowedSecretImports = {
    // Provider definitions — the DI seam itself.
    'secret_store_provider.dart',
    'automation_providers.dart',
    // Presentation fallbacks pending refactor to read the provider.
    'manager.dart',
    'vm_security_view.dart',
    'ssh_connect_dialog.dart',
    'settings_page.dart',
  };
  test('secret store is only touched via providers (pinned exceptions)', () {
    final bad = dartFiles('lib')
        .where(
          (f) =>
              badImports(f, 'infrastructure/secrets') &&
              // The implementation dir may reference its own files.
              !f.path.contains('/infrastructure/secrets/'),
        )
        .where((f) => !allowedSecretImports.any((a) => f.path.endsWith(a)))
        .map((f) => f.path)
        .toList();
    expect(bad, isEmpty, reason: bad.join(', '));
    for (final a in allowedSecretImports) {
      final still = dartFiles('lib')
          .where((f) => f.path.endsWith(a))
          .any((f) => badImports(f, 'infrastructure/secrets'));
      expect(
        still,
        isTrue,
        reason: '$a is pinned but no longer imports secrets — remove it',
      );
    }
    expect(
      allowedSecretImports.length,
      lessThanOrEqualTo(6),
      reason: 'secret boundary exceptions may only shrink, never grow',
    );
  });

  /// The host-spawn boundary builds an argv LIST (`runHost`) — every
  /// arg reaches `flatpak-spawn` verbatim, including metacharacters.
  /// The retired `hostWrap()` instead interpolated a whole command
  /// into `flatpak-spawn --host $cmd`, which a shell re-parses: a
  /// crafted VM name/path could inject extra host commands. Ban the
  /// pattern so it cannot resurface (QG-090: dead public API removed).
  test('no shell-interpolated flatpak-spawn command strings', () {
    final bad = dartFiles('lib')
        .where(
          (f) => RegExp(
            r'''flatpak-spawn\s+--host\s+\$|flatpak-spawn\s+--host\s+"|'flatpak-spawn --host''',
          ).hasMatch(f.readAsStringSync()),
        )
        .map((f) => f.path)
        .toList();
    expect(bad, isEmpty, reason: bad.join(', '));
  });
}
