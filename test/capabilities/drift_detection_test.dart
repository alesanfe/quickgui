// Capability drift detection (pattern: Capability Drift Detection,
// No Orphan Capability).
//
// Two layers:
//  1. Snapshot gate (always on): every canonical backend option recorded in
//     [_knownBackendOptions] is claimed by at least one manifest capability,
//     and every manifest flag resolves to a known option — catches typos.
//  2. Live gate (when a quickemu checkout is reachable): the option surface
//     extracted from the Go CLI parsers — `case "--x"` arms and
//     subcommandAliases keys across every non-test .go file of
//     tools/quickemu-cli and tools/quickget-cli — must equal the snapshot.
//     A new upstream option fails the suite until someone classifies it in
//     the manifest. Scanning whole package dirs (not a fixed file list)
//     keeps the gate alive when the parser moves between files.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/capabilities/capability_manifest.dart';

import '../support/skip_reasons.dart';

/// Quickemu version the [_knownBackendOptions] snapshot was audited
/// against — mirrors `QEVersion` in `tools/qelib/qelib.go` of the
/// reference checkout. This is a deliberate pin, not a floating
/// reference: when upstream bumps `QEVersion`, the live version test
/// below fails until someone re-verifies the option surface, updates
/// the snapshot and bumps this constant in the same change.
const String _snapshotQuickemuVersion = '5.3.0';

/// Canonical `--long` option surface of quickemu
/// [_snapshotQuickemuVersion] and quickget, re-audited for 5.3.0
/// (adds quickget `--cache`/`--overlay` disk modes — classified
/// unsupported in the manifest; the guest/ssh/migrate-conf/
/// live-migration modifiers are classified unsupported too).
/// Bareword subcommands dispatched to flags are included as `--x`
/// tokens.
const Set<String> _knownBackendOptions = {
  // quickemu --options
  '--access', '--autostart', '--backup', '--backup-list', '--backup-prune',
  '--backup-restore', '--backup-verify', '--braille', '--capabilities',
  '--check', '--clone', '--cpu-pinning', '--delete', '--delete-disk',
  '--delete-plan', '--delete-shortcut', '--delete-vm', '--disk-compact',
  '--disk-resize', '--display', '--doctor', '--dry-run', '--echo',
  '--events', '--export', '--external', '--extra_args', '--fix',
  '--format', '--full', '--full-screen', '--fullscreen', '--height',
  '--help', '--host-info', '--hotplug-disk', '--hotplug-usb',
  '--hotunplug', '--ignore-msrs-always', '--ignore-tsc-warning', '--import',
  '--inspect-conf', '--inventory', '--keyboard', '--keyboard_layout',
  '--kill', '--linked-clone', '--list-vms', '--migrate-conf', '--monitor',
  '--monitor-cmd', '--monitor-telnet-host', '--monitor-telnet-port',
  '--mouse', '--move', '--offline', '--op-cancel', '--op-list',
  '--op-status', '--op-watch', '--operation-cancel', '--operation-list',
  '--operation-status', '--operation-watch', '--pause', '--persist',
  '--plan-id', '--plugin', '--plugins', '--profile', '--public-dir',
  '--rename', '--reset', '--resume', '--screenshot', '--send-keys',
  '--serial', '--serial-telnet-host', '--serial-telnet-port', '--shortcut',
  '--shutdown', '--snapshot', '--snapshot-tree', '--snapshot-verify',
  '--sound-card', '--sound-duplex', '--spice-port', '--ssh-access',
  '--ssh-port', '--stats', '--status', '--status-quo', '--suspend',
  '--trash',
  '--backup-incr', '--backup-incr-list', '--snapshot-policy', '--dry',
  '--memory', '--quiesce', '--snapshot-desc',
  '--trash-empty', '--trash-list', '--trash-restore', '--type',
  '--usb-controller', '--usb-passthrough', '--version', '--vfio-scan',
  '--viewer', '--vm', '--width',
  // go-cli surface additions (flag variants + actions accepted by the
  // Go parser that options.sh reached through normalisation)
  '--start', '--stop', '--extra-args', '--keyboard-layout',
  '--serial-console', '--monitor-console', '--disk-resize-commit',
  // quickemu bareword subcommands (dispatched to --flag form)
  '--restart', '--snapshot-apply', '--snapshot-create', '--snapshot-delete',
  '--snapshot-info', '--snapshot-list', '--create-disk', '--resize-commit',
  '--console', '--vnc', '--spice-console', '--publicdir', '--ignore-msrs',
  '--list', '--vms', '--conf', '--plan', '--scan', '--keys', '--cmd',
  '--disk', '--watch', '--cancel', '--restore', '--verify', '--quo',
  '--msrs', '--msrs-always', '--apply', '--info', '--create', '--resize',
  // quickget --options
  '--arch', '--check-all-arch', '--check-artifact', '--check-artifact-json',
  '--check-json',
  '--cloud-init',
  '--create-config',
  '--disable-unattended', '--download', '--insecure',
  '--list-csv', '--list-json', '--open-homepage', '--show', '--unattended',
  '--update', '--url', '--minimum-trust', '--chunkcheck', '--variants',
  '--cache', '--overlay',
  // lifecycle/disk ops reachable as flags (not only bareword aliases)
  '--powerdown', '--wol', '--disk-check', '--disk-repair',
  '--luks-rekey', '--reconnect-disks', '--ova-export', '--ova-import',
  '--into', '--cli.extra-args',
  // guest-agent exec/pull options (after `guest <verb>`)
  '--env', '--force', '--hold', '--iface', '--ipv4', '--ipv6',
  '--max-output', '--max-size', '--no-wait', '--restricted', '--shell',
  '--timeout', '--unsafe',
  // ssh/scp/sftp client options (after the ssh verb)
  '--ansible', '--host', '--jump', '--port', '--user', '--verbose',
  // migrate-conf options
  '--file', '--history',
  // live-migration options (QMP migrate + -incoming listener)
  '--migrate', '--migrate-status', '--migrate-blk', '--incoming',
  // quickemu subcommand families (dispatchGuest/dispatchSSH verbs —
  // these reach the CLI as bare words after `quickemu`, not --flags)
  'guest ping', 'guest info', 'guest exec', 'guest push', 'guest pull',
  'guest shutdown', 'guest reboot', 'guest halt', 'guest fsfreeze',
  'ssh', 'scp', 'sftp', 'ssh-config', 'ssh-forget',
  // quickget bareword subcommand (live provider support matrix)
  'macos-support',
};

/// Tool package dirs whose parsers define the accepted-option surface.
const _parserPackages = ['tools/quickemu-cli', 'tools/quickget-cli'];

/// A quickemu checkout is recognised by its workspace manifest plus the
/// tools/ tree — deliberately not a specific source file, so the gate
/// survives the parser moving between files.
bool _looksLikeCheckout(Directory d) =>
    File('${d.path}/go.work').existsSync() &&
    Directory('${d.path}/tools').existsSync();

/// Resolves the quickemu checkout used by the live drift gate.
///
/// Candidate order:
///  1. `QUICKEMU_REPO` env var — CI and non-standard layouts;
///  2. `<repoRoot>/../quickemu` — the sibling-checkout convention used
///     by this workspace and documented in AGENTS.md;
///  3. `<ancestor>/quickemu` for each ancestor of [repoRoot] — covers
///     monorepo/nested checkouts.
///
/// [env] and [repoRoot] are injectable so the resolution rules are
/// testable without mutating the process environment. Returns null when
/// no candidate is a valid checkout — the live gate then skips.
Directory? resolveQuickemuCheckout({
  Map<String, String>? env,
  String? repoRoot,
}) {
  final e = env ?? Platform.environment;
  final override = e['QUICKEMU_REPO'];
  if (override != null && override.isNotEmpty) {
    final d = Directory(override);
    if (_looksLikeCheckout(d)) return d;
  }
  final root = repoRoot ?? _repoRoot();
  if (root == null) return null;
  final parent = Directory('${Directory(root).parent.path}/quickemu');
  if (_looksLikeCheckout(parent)) return parent;
  var dir = Directory(root);
  while (dir.parent.path != dir.path) {
    dir = dir.parent;
    final cand = Directory('${dir.path}/quickemu');
    if (_looksLikeCheckout(cand)) return cand;
  }
  return null;
}

/// Locates this package's root by walking up from the test file's own
/// URI — independent of the process cwd.
String? _repoRoot() {
  try {
    var dir = File.fromUri(Platform.script).parent; // test/capabilities
    while (dir.parent.path != dir.path) {
      if (File('${dir.path}/pubspec.yaml').existsSync() &&
          Directory('${dir.path}/lib').existsSync()) {
        return dir.path;
      }
      dir = dir.parent;
    }
  } catch (_) {
    // Platform.script unavailable (some test runners) — fall through.
  }
  final cwd = Directory.current;
  if (File('${cwd.path}/pubspec.yaml').existsSync()) return cwd.path;
  return null;
}

/// `case` clause headers: from `case` to the first `:` — the Go
/// expression list. The capture is validated by [_caseExprListRe]
/// before use, so clauses with non-literal expressions (function
/// calls, channel receives, composite literals) are skipped instead
/// of leaking false flags.
final _caseClauseRe = RegExp(
  r'^[ \t]*case\s+(.+?)\s*:',
  multiLine: true,
  dotAll: true,
);

/// A case expression list consists solely of quoted literals,
/// commas and whitespace — anything else means the clause is not a
/// flag table and must not contribute options.
final _caseExprListRe = RegExp(r'^(?:"[^"\n]*"|[\s,])+$');
final _flagRe = RegExp('--[a-zA-Z][a-zA-Z0-9_.-]+');

/// Map-key style flag tables: `"--flag": handler` / `"--flag": "verb"`
/// — how quickget-cli binds actions and how the guest/ssh subcommand
/// parsers declare their options. A `--flag` literal directly followed
/// by `:` is an option definition; the same shape inside a validated
/// case list is already covered, so the union is harmless.
final _mapKeyFlagRe = RegExp(r'"(--[a-zA-Z][a-zA-Z0-9_.-]*)"\s*:');
final _aliasBlockRe = RegExp(
  r'subcommandAliases\s*=\s*map\[string\]bool\{([^}]*)\}',
);
final _aliasKeyRe = RegExp(r'"([a-zA-Z][a-zA-Z0-9_-]+)"\s*:\s*true');
final _qeVersionRe = RegExp(r'QEVersion\s*=\s*"([^"]+)"');

/// Removes Go comments (`//` line and `/* … */` block) while preserving
/// string, raw-string and rune literals — flag-shaped text inside a
/// comment must never leak into the extracted option surface. The
/// scanner is small but structural: it tracks literal state instead of
/// pattern-matching comment openers, so `"http://x"` or `'/'` inside
/// code cannot truncate the scan.
String stripGoComments(String src) {
  final out = StringBuffer();
  var i = 0;
  final n = src.length;
  while (i < n) {
    final c = src[i];
    if (c == '/' && i + 1 < n && src[i + 1] == '/') {
      final nl = src.indexOf('\n', i + 2);
      i = nl < 0 ? n : nl; // keep the newline itself
      continue;
    }
    if (c == '/' && i + 1 < n && src[i + 1] == '*') {
      final end = src.indexOf('*/', i + 2);
      i = end < 0 ? n : end + 2;
      continue;
    }
    if (c == '"' || c == "'") {
      // Interpreted string/rune literal: copy verbatim, honouring \.
      final quote = c;
      out.write(c);
      i++;
      while (i < n) {
        final ch = src[i];
        out.write(ch);
        i++;
        if (ch == r'\' && i < n) {
          out.write(src[i]);
          i++;
          continue;
        }
        if (ch == quote) break;
      }
      continue;
    }
    if (c == '`') {
      // Raw string literal: no escapes, ends at the next backtick.
      final end = src.indexOf('`', i + 1);
      final stop = end < 0 ? n : end + 1;
      out.write(src.substring(i, stop));
      i = stop;
      continue;
    }
    out.write(c);
    i++;
  }
  return out.toString();
}

/// `QEVersion` declared by the checkout's `tools/qelib/qelib.go`,
/// or null when the file/constant is absent.
String? liveQuickemuVersion(Directory checkout) {
  final f = File('${checkout.path}/tools/qelib/qelib.go');
  if (!f.existsSync()) return null;
  return _qeVersionRe.firstMatch(stripGoComments(f.readAsStringSync()))?[1];
}

/// Extracts the accepted `--flag` surface from one Go source file:
/// flags named by `case` arms plus `--`-prefixed keys of
/// subcommandAliases blocks (barewords normalised to flag form).
/// Comments are stripped first so commented-out or doc'd flag tables
/// cannot register as live options.
Set<String> extractParserFlags(String src) {
  src = stripGoComments(src);
  final flags = <String>{};
  for (final m in _caseClauseRe.allMatches(src)) {
    final exprs = m[1]!;
    if (!_caseExprListRe.hasMatch(exprs)) continue;
    flags.addAll(_flagRe.allMatches(exprs).map((m) => m[0]!));
  }
  for (final m in _mapKeyFlagRe.allMatches(src)) {
    flags.add(m[1]!);
  }
  for (final block in _aliasBlockRe.allMatches(src)) {
    for (final m in _aliasKeyRe.allMatches(block[1]!)) {
      flags.add('--${m[1]}');
    }
  }
  return flags;
}

/// Reads every non-test .go file directly inside [dir] — subpackages
/// are not descended into (the CLI parsers are flat main packages).
List<File> _goSources(Directory dir) {
  if (!dir.existsSync()) return const [];
  return dir
      .listSync()
      .whereType<File>()
      .where((f) => f.path.endsWith('.go') && !f.path.endsWith('_test.go'))
      .toList();
}

/// Live option surface of the resolved checkout, or an empty set when
/// no checkout/source is reachable (the gate then skips).
Set<String> _liveOptions() {
  final checkout = resolveQuickemuCheckout();
  if (checkout == null) return const {};
  final flags = <String>{};
  for (final pkg in _parserPackages) {
    for (final f in _goSources(Directory('${checkout.path}/$pkg'))) {
      flags.addAll(extractParserFlags(f.readAsStringSync()));
    }
  }
  return flags;
}

void main() {
  late CapabilityManifest manifest;

  setUpAll(() {
    manifest = CapabilityManifest.parse(
      File('assets/capabilities/capability_manifest.json').readAsStringSync(),
    );
  });

  test('every canonical backend option is claimed by a capability', () {
    final covered = manifest.coveredFlags;
    final missing = _knownBackendOptions.difference(covered);
    expect(
      missing,
      isEmpty,
      reason:
          'backend options with no manifest capability: '
          '${missing.toList()..sort()}',
    );
  });

  test('every manifest flag resolves to a known backend option', () {
    final unknown = manifest.coveredFlags.difference(_knownBackendOptions);
    expect(
      unknown,
      isEmpty,
      reason:
          'manifest flags that do not exist on the backend: '
          '${unknown.toList()..sort()}',
    );
  });

  test('no capability is duplicated across manifest flags', () {
    // quickemu and quickget share spellings (e.g. --list) — a flag is
    // only duplicated when the same executable exposes it twice.
    final seen = <String, String>{};
    final dupes = <String>[];
    for (final c in manifest.capabilities) {
      for (final f in c.backend.flags) {
        final key = '${c.backend.executable} $f';
        final owner = seen[key];
        if (owner != null) dupes.add('$f ($owner & ${c.id})');
        seen[key] = c.id;
      }
    }
    expect(dupes, isEmpty, reason: 'flags claimed by two capabilities: $dupes');
  });

  group('quickemu checkout resolution', () {
    late Directory tmp;

    setUp(() {
      tmp = Directory.systemTemp.createTempSync('qg_checkout_');
    });

    tearDown(() {
      tmp.deleteSync(recursive: true);
    });

    Directory makeCheckout(Directory parent, [String name = 'quickemu']) {
      final d = Directory('${parent.path}/$name')..createSync(recursive: true);
      File('${d.path}/go.work').writeAsStringSync('go 1.25.0\n');
      Directory('${d.path}/tools').createSync();
      return d;
    }

    test('QUICKEMU_REPO wins over the sibling convention', () {
      final envCheckout = makeCheckout(tmp, 'env-qe');
      final sibling = makeCheckout(tmp);
      final root = Directory('${tmp.path}/app')..createSync();
      final found = resolveQuickemuCheckout(
        env: {'QUICKEMU_REPO': envCheckout.path},
        repoRoot: root.path,
      );
      // The explicit override wins even though a valid sibling exists.
      expect(found?.path, envCheckout.path);
      expect(found?.path, isNot(sibling.path));
    });

    test('sibling ../quickemu resolves from repo root', () {
      final workspace = Directory('${tmp.path}/ws')..createSync();
      final qe = makeCheckout(workspace);
      final root = Directory('${workspace.path}/quickgui')..createSync();
      final found = resolveQuickemuCheckout(env: const {}, repoRoot: root.path);
      expect(found?.path, qe.path);
    });

    test('ancestor walk finds quickemu above repo root', () {
      final mono = Directory('${tmp.path}/mono')..createSync();
      final qe = makeCheckout(mono);
      final root = Directory('${mono.path}/projects/quickgui')
        ..createSync(recursive: true);
      final found = resolveQuickemuCheckout(env: const {}, repoRoot: root.path);
      expect(found?.path, qe.path);
    });

    test('absent checkout resolves to null', () {
      final root = Directory('${tmp.path}/lonely/app')
        ..createSync(recursive: true);
      expect(
        resolveQuickemuCheckout(env: const {}, repoRoot: root.path),
        isNull,
      );
    });

    test('malformed QUICKEMU_REPO falls through to siblings', () {
      final workspace = Directory('${tmp.path}/ws2')..createSync();
      final qe = makeCheckout(workspace);
      final root = Directory('${workspace.path}/quickgui')..createSync();
      final found = resolveQuickemuCheckout(
        env: {'QUICKEMU_REPO': '${tmp.path}/does-not-exist'},
        repoRoot: root.path,
      );
      expect(found?.path, qe.path);
    });

    test('a directory without checkout markers is rejected', () {
      final decoy = Directory('${tmp.path}/quickemu')
        ..createSync(recursive: true);
      File('${decoy.path}/README.md').writeAsStringSync('not a checkout');
      final root = Directory('${tmp.path}/app')..createSync();
      expect(
        resolveQuickemuCheckout(env: const {}, repoRoot: root.path),
        isNull,
      );
    });
  });

  group('parser flag extraction', () {
    test('case arms yield --flags across line breaks', () {
      const src = '''
func parse() {
  switch a {
  case "--start", "--stop":
    go()
  case "--multi",
       "--line",
       "--wrapped":
    go()
  case "positional":
    go()
  }
}
''';
      final flags = extractParserFlags(src);
      expect(
        flags,
        containsAll(['--start', '--stop', '--multi', '--line', '--wrapped']),
      );
      expect(flags, isNot(contains('--positional')));
      expect(flags, isNot(contains('positional')));
    });

    test('subcommandAliases keys normalise to --flags', () {
      const src = '''
var subcommandAliases = map[string]bool{
  "status": true, "pause": true,
}
''';
      expect(extractParserFlags(src), {'--status', '--pause'});
    });

    test('help text and error strings do not leak flags', () {
      const src = '''
const usage = "try --not-a-flag or --also-fake"
err := fmt.Errorf("--bogus is not supported")
''';
      expect(extractParserFlags(src), isEmpty);
    });

    test('comments cannot leak flag-shaped text', () {
      const src = '''
// case "--fake-line":
//   go()
/* case "--fake-block":
     "--fake-block-2":
*/
var subcommandAliases = map[string]bool{
  // "ghost": true,
  "status": true,
}
/* var otherAliases = map[string]bool{"--fake-map": true} */
func f() {
  // "--fake-key": handler,
  switch a {
  case "--real":
    go()
  }
}
''';
      expect(extractParserFlags(src), {'--status', '--real'});
    });

    test('comment markers inside strings and runes do not truncate', () {
      const src = '''
const u = "see http://example.com // not a comment"
const r = '/*'
var subcommandAliases = map[string]bool{"watch": true}
''';
      expect(extractParserFlags(src), {'--watch'});
    });

    test('unterminated block comment swallows the rest safely', () {
      const src = '''
/* case "--never": */
var m = map[string]bool{"--ok": true}
/* dangling comment start --fake-dangle
''';
      expect(extractParserFlags(src), {'--ok'});
    });

    test('QEVersion extraction reads qelib.go', () {
      final d = Directory.systemTemp.createTempSync('qg_ver_');
      addTearDown(() => d.deleteSync(recursive: true));
      Directory('${d.path}/tools/qelib').createSync(recursive: true);
      File('${d.path}/tools/qelib/qelib.go').writeAsStringSync('''
package qelib

const QEVersion = "5.1.2-rc1"
''');
      expect(liveQuickemuVersion(d), '5.1.2-rc1');
      File('${d.path}/tools/qelib/qelib.go')
          .writeAsStringSync('package qelib\n// no version here\n');
      expect(liveQuickemuVersion(d), isNull);
    });
  });

  test('snapshot version matches the checkout QEVersion', () {
    final checkout = resolveQuickemuCheckout();
    if (checkout == null) {
      markTestSkipped(
        skipReason(
          SkipKind.backend,
          'quickemu checkout not reachable '
          '(set QUICKEMU_REPO or keep ../quickemu as a sibling)',
        ),
      );
      return;
    }
    final live = liveQuickemuVersion(checkout);
    if (live == null) {
      markTestSkipped(
        skipReason(
          SkipKind.backend,
          'tools/qelib/qelib.go has no QEVersion constant',
        ),
      );
      return;
    }
    expect(
      live,
      _snapshotQuickemuVersion,
      reason:
          'quickemu drifted: the option snapshot was audited '
          'against $_snapshotQuickemuVersion but the checkout reports '
          '$live — re-verify the option surface against the new '
          'version, update _knownBackendOptions and bump '
          '_snapshotQuickemuVersion deliberately',
    );
  });

  test('live backend option surface matches the snapshot', () {
    final live = _liveOptions();
    if (live.isEmpty) {
      markTestSkipped(
        skipReason(
          SkipKind.backend,
          'quickemu checkout not reachable '
          '(set QUICKEMU_REPO or keep ../quickemu as a sibling)',
        ),
      );
      return;
    }
    final newOptions = live.difference(_knownBackendOptions);
    expect(
      newOptions,
      isEmpty,
      reason:
          'backend gained unclassified options — classify them in '
          'capability_manifest.json: ${newOptions.toList()..sort()}',
    );
  });
}
