// quickgui-cli — scriptable access to the Quickgui library.
//
// First slice (PLAT-07): library inventory and .conf read/write.
// VM lifecycle (start/stop/snapshots) stays in `quickemu` — this tool
// only covers what is app-side: pool scanning and conf editing with
// the same comment-preserving atomic store the UI uses.
//
//   quickgui-cli list [--dir PATH]…
//   quickgui-cli show VM [--dir PATH]…
//   quickgui-cli config get VM KEY [--dir PATH]…
//   quickgui-cli config set VM KEY VALUE [--dir PATH]…
//
// Flags: --dir PATH (repeatable; else $QUICKGUI_DIRS colon-list; else
// cwd), --format json|text (default text). --format json emits the
// quickemu v1 response envelope (schemas/v1/response.schema.json).

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:quickgui/features/machines/domain/vm_config_value.dart';
import 'package:quickgui/features/machines/domain/vm_grouping.dart';
import 'package:quickgui/infrastructure/storage/vm_config.dart';

const _toolName = 'quickgui-cli';
const _toolVersion = '0.1.0';
const _listKeys = [
  'guest_os',
  'network',
  'ram',
  'cpu_cores',
  'disk_img',
  'display',
];

class _Args {
  final List<String> dirs = [];
  String format = 'text';
  bool force = false;
  final List<String> positional = [];
}

/// Operational failure (not-found, ambiguous) — distinct from argument
/// errors so the dispatcher can map it to a structured envelope entry.
class _CliException implements Exception {
  _CliException(this.message);
  final String message;
  @override
  String toString() => message;
}

_Args _parseArgs(List<String> argv) {
  final out = _Args();
  for (var i = 0; i < argv.length; i++) {
    final arg = argv[i];
    // After the `vm` verb every token is verbatim passthrough — even
    // --format/--dir/--force must reach quickemu untouched.
    if (out.positional.isNotEmpty && out.positional.first == 'vm') {
      out.positional.add(arg);
      continue;
    }
    if (arg == '--dir') {
      if (++i >= argv.length) _usage('missing value for --dir');
      out.dirs.add(argv[i]);
    } else if (arg.startsWith('--dir=')) {
      out.dirs.add(arg.substring(6));
    } else if (arg == '--format') {
      if (++i >= argv.length) _usage('missing value for --format');
      out.format = argv[i];
    } else if (arg.startsWith('--format=')) {
      out.format = arg.substring(9);
    } else if (arg == '--force') {
      out.force = true;
    } else if (arg == '-h' || arg == '--help') {
      _usage(null);
    } else if (arg.startsWith('-')) {
      _usage('unknown flag: $arg');
    } else {
      out.positional.add(arg);
    }
  }
  if (out.format != 'text' && out.format != 'json') {
    _usage('--format must be text or json');
  }
  if (out.dirs.isEmpty) {
    final env = Platform.environment['QUICKGUI_DIRS'];
    if (env != null && env.trim().isNotEmpty) {
      out.dirs.addAll(env.split(':').where((d) => d.trim().isNotEmpty));
    }
  }
  // Fall back to the app's own prefs (workingDirectory + extra pool
  // dirs) so `list` just works for the configured library.
  if (out.dirs.isEmpty) out.dirs.addAll(_prefsLibraryDirs());
  if (out.dirs.isEmpty) out.dirs.add(Directory.current.path);
  return out;
}

/// The app's shared_preferences.json — `$QUICKGUI_PREFS` override,
/// else under XDG_DATA_HOME, honouring `QUICKGUI_PROFILE` exactly as
/// the app's appDataDir() does (PLAT-06: the CLI reads the same
/// profile the app would).
File _prefsFile() {
  final env = Platform.environment;
  if (env['QUICKGUI_PREFS'] != null) return File(env['QUICKGUI_PREFS']!);
  final dataHome = env['XDG_DATA_HOME'] ?? '${env['HOME']}/.local/share';
  final profile = env['QUICKGUI_PROFILE'];
  final safe = profile != null && RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(profile)
      ? '/profiles/$profile'
      : '';
  return File('$dataHome/quickgui$safe/shared_preferences.json');
}

/// `<XDG>/quickgui` — the base data root regardless of the active
/// profile (profile dirs sit under its `profiles/`).
Directory _dataRoot() {
  final env = Platform.environment;
  final dataHome = env['XDG_DATA_HOME'] ?? '${env['HOME']}/.local/share';
  return Directory('$dataHome/quickgui');
}

/// PLAT-06: profiles discovered on disk (`profiles/<name>/` dirs
/// created by the app or by the CLI writing prefs under them).
void _cmdProfiles(String format) {
  final dir = Directory('${_dataRoot().path}/profiles');
  final names = <String>[
    if (dir.existsSync())
      for (final e in dir.listSync())
        if (e is Directory) e.path.split('/').last,
  ]..sort();
  final active = Platform.environment['QUICKGUI_PROFILE'];
  if (format == 'json') {
    _emit('profiles', true, {
      'profiles': names,
      'active': ?active,
    }, format: format);
    return;
  }
  if (names.isEmpty) {
    stdout.writeln('(no profiles — QUICKGUI_PROFILE=<name> creates one)');
    return;
  }
  for (final n in names) {
    stdout.writeln(n == active ? '* $n' : '  $n');
  }
}

/// `default` names the base data root; anything else must pass the
/// same name rule the app resolver enforces (no traversal).
Directory _profileDir(String name) {
  if (name == 'default') return _dataRoot();
  if (!RegExp(r'^[A-Za-z0-9._-]+$').hasMatch(name)) {
    throw _CliException(
      'invalid profile name: $name '
      '(letters, digits, dot, dash, underscore only)',
    );
  }
  return Directory('${_dataRoot().path}/profiles/$name');
}

/// PLAT-06 remainder: `profiles copy SRC DST` migrates a profile —
/// copies the whole profile dir (prefs + secrets vault + any other
/// app state) recursively. `default` (the base root) is a valid SRC;
/// its `profiles/` subdir is always skipped so nested profiles are
/// never duplicated. An existing non-empty DST needs --force and is
/// merged per-entry: entries present in SRC replace theirs in DST,
/// DST-only entries are kept. Refuses while the app runs — a running
/// app under DST would clobber the copied prefs from its cache.
void _cmdProfilesCopy(String src, String dst, String format, bool force) {
  final srcDir = _profileDir(src);
  final dstDir = _profileDir(dst);
  if (!srcDir.existsSync()) {
    throw _CliException('no such profile: $src');
  }
  if (srcDir.path == dstDir.path) {
    throw _CliException('source and destination are the same profile');
  }
  if (_appRunning() && !force) {
    throw _CliException(
      'quickgui is running — it would clobber the copied prefs '
      '(close it or pass --force)',
    );
  }
  dstDir.createSync(recursive: true);
  final dstEmpty = dstDir.listSync(recursive: true).isEmpty;
  if (!dstEmpty && !force) {
    throw _CliException(
      'profile "$dst" already exists and is not empty (--force merges)',
    );
  }
  var copied = 0;
  void copyDir(Directory from, Directory to) {
    for (final e in from.listSync()) {
      final name = e.path.split('/').last;
      if (name == 'profiles') continue; // never nest profiles inside DST
      final target = '${to.path}/$name';
      if (e is Directory) {
        copyDir(e, Directory(target)..createSync(recursive: true));
      } else if (e is File) {
        e.copySync(target);
        copied++;
      }
    }
  }

  copyDir(srcDir, dstDir);
  if (format == 'json') {
    _emit('profiles-copy', true, {
      'src': src,
      'dst': dst,
      'files': copied,
    }, format: format);
    return;
  }
  stdout.writeln('copied $copied files: $src → $dst');
}

/// `profiles export NAME FILE` — pack the profile into a tar archive
/// (contents rooted at '.', `profiles/` excluded for 'default').
/// `profiles import FILE [NAME]` — extract into a profile dir: the
/// name defaults to the archive basename; refuses non-empty targets
/// without --force and rejects absolute/../ entries BEFORE any byte
/// lands on disk (a hostile archive must not write outside the dir).
void _cmdProfilesExport(String name, String file, String format) {
  final dir = _profileDir(name);
  if (!dir.existsSync()) {
    throw _CliException('no such profile: $name');
  }
  final args = ['-cf', file, '-C', dir.path];
  if (name == 'default') args.add('--exclude=./profiles');
  args.add('.');
  final r = Process.runSync('tar', args);
  if (r.exitCode != 0) {
    throw _CliException('tar failed: ${r.stderr}');
  }
  final bytes = File(file).lengthSync();
  if (format == 'json') {
    _emit('profiles-export', true, {
      'profile': name,
      'file': file,
      'bytes': bytes,
    }, format: format);
    return;
  }
  stdout.writeln('exported $name → $file ($bytes bytes)');
}

void _cmdProfilesImport(String file, String? name, String format, bool force) {
  if (!File(file).existsSync()) {
    throw _CliException('no such archive: $file');
  }
  final list = Process.runSync('tar', ['-tf', file]);
  if (list.exitCode != 0) {
    throw _CliException('not a tar archive: $file');
  }
  final entries = (list.stdout as String).split('\n');
  for (final e in entries) {
    final p = e.trim();
    if (p.isEmpty) continue;
    if (p.startsWith('/') || p.split('/').contains('..')) {
      throw _CliException('archive contains unsafe path: $e');
    }
  }
  final dst =
      name ??
      file
          .split('/')
          .last
          .replaceFirst(RegExp(r'\.tar(\.gz|\.bz2|\.xz|\.zst)?$'), '');
  final dstDir = _profileDir(dst);
  if (dstDir.existsSync() &&
      dstDir.listSync(recursive: true).isNotEmpty &&
      !force) {
    throw _CliException(
      'profile "$dst" already exists and is not empty (--force merges)',
    );
  }
  dstDir.createSync(recursive: true);
  final r = Process.runSync('tar', ['-xf', file, '-C', dstDir.path]);
  if (r.exitCode != 0) {
    throw _CliException('tar failed: ${r.stderr}');
  }
  if (format == 'json') {
    _emit('profiles-import', true, {
      'file': file,
      'profile': dst,
      'entries': entries.length - 1,
    }, format: format);
    return;
  }
  stdout.writeln('imported ${entries.length - 1} entries → profile $dst');
}

Map<String, Object?> _readPrefs() {
  try {
    final decoded = jsonDecode(_prefsFile().readAsStringSync());
    return decoded is Map ? decoded.cast<String, Object?>() : const {};
  } catch (_) {
    return const {};
  }
}

/// Writes the whole prefs map atomically (temp + rename) — the app or
/// another CLI reading concurrently must never see a torn JSON.
void _writePrefs(Map<String, Object?> prefs) {
  final file = _prefsFile();
  file.parent.createSync(recursive: true);
  final tmp = File('${file.path}.quickgui-cli-tmp');
  tmp.writeAsStringSync(jsonEncode(prefs), flush: true);
  tmp.renameSync(file.path);
}

/// True when the quickgui app binary is running (Linux /proc scan).
/// Prefs writes while it runs are unsafe: the app caches prefs in
/// memory and its next save would clobber the external edit. On
/// platforms without /proc this can't be verified — fails open, since
/// the prefs file itself is only the Linux storage backend anyway.
bool _appRunning() {
  final proc = Directory('/proc');
  if (!proc.existsSync()) return false;
  for (final e in proc.listSync()) {
    final comm = File('${e.path}/comm');
    try {
      if (comm.existsSync() && comm.readAsStringSync().trim() == 'quickgui') {
        return true;
      }
    } catch (_) {
      // Process exited between listSync and read — ignore.
    }
  }
  return false;
}

List<String> _prefsLibraryDirs() {
  final prefs = _readPrefs();
  return [
    if (prefs['flutter.workingDirectory'] case final d?) '$d',
    if (prefs['flutter.extraLibraryDirs'] case final List<dynamic> dirs)
      for (final d in dirs) '$d',
  ].where((d) => d.isNotEmpty).toList();
}

Never _usage(String? error) {
  final sink = error == null ? stdout : stderr;
  if (error != null) sink.writeln('error: $error\n');
  sink.writeln('''
usage: $_toolName [--dir PATH]… [--format json|text] <command>

commands:
  list                        list VMs found in the library dirs
  groups                      collections from vm tags (group:<name>)
  profiles                    app profiles under the data root
                              (\$QUICKGUI_PROFILE selects one)
  profiles copy SRC DST       migrate a profile (prefs+vault+state);
                              'default' = base root; an existing
                              non-empty DST needs --force (merges)
  profiles export NAME FILE   pack a profile into a tar archive
  profiles import FILE [NAME] unpack it into a profile (name from
                              filename if omitted; unsafe entries
                              rejected; non-empty needs --force)
  prefs [KEY]                 app preferences: all or one key
  prefs set KEY VALUE         write a pref (JSON values typed; needs
                              the app closed, or --force)
  prefs unset KEY             remove a pref (same running-app guard)
  show VM                     dump a VM's .conf entries
  config get VM KEY           read one conf key
  config set VM KEY VALUE     write one conf key (atomic, keeps comments)
  config unset VM KEY         remove a conf key entirely (≠ empty value)
  vm VM <quickemu flags…>     run a lifecycle command via quickemu:
                              resolves VM to its conf across the
                              pools, then execs `quickemu --vm CONF`
                              with the remaining flags verbatim

dirs: --dir flags, else \$QUICKGUI_DIRS (colon-separated), else the
app's workingDirectory+extraLibraryDirs prefs, else cwd.
prefs: \$QUICKGUI_PREFS, else \$XDG_DATA_HOME/quickgui/shared_preferences.json;
\$QUICKGUI_PROFILE=<name> points every prefs read/write at
.../quickgui/profiles/<name>/shared_preferences.json — the same
profile the app resolves.
VM lifecycle stays in quickemu(1); this tool covers app-side ops.''');
  exit(error == null ? 0 : 64);
}

/// Pools → subdirs → `<name>/<name>.conf`, same layout as loadLibraryPools.
List<MapEntry<String, String>> _scanConfs(List<String> dirs) {
  final out = <MapEntry<String, String>>[];
  for (final dir in dirs) {
    final root = Directory(dir);
    if (!root.existsSync()) continue;
    for (final sub in root.listSync()) {
      if (sub is! Directory) continue;
      final name = p.basename(sub.path);
      final conf = File(p.join(sub.path, '$name.conf'));
      if (conf.existsSync()) out.add(MapEntry(name, conf.path));
    }
  }
  out.sort((a, b) => a.key.compareTo(b.key));
  return out;
}

String _findConf(String vm, List<MapEntry<String, String>> confs) {
  final hits = confs.where((e) => e.key == vm).toList();
  if (hits.isEmpty) throw _CliException('VM not found: $vm');
  if (hits.length > 1) {
    throw _CliException(
      'VM "$vm" exists in more than one dir: ${hits.map((e) => e.value).join(', ')}',
    );
  }
  return hits.first.value;
}

void _emit(
  String command,
  bool success,
  Object? data, {
  required String format,
  List<Map<String, Object?>> errors = const [],
  List<String> warnings = const [],
}) {
  if (format == 'json') {
    stdout.writeln(
      const JsonEncoder.withIndent('  ').convert({
        'schemaVersion': 1,
        'command': command,
        'success': success,
        'data': data,
        'warnings': warnings,
        'errors': errors,
        'meta': {
          'quickemuVersion': '$_toolName/$_toolVersion',
          'timestamp': DateTime.now().toUtc().toIso8601String(),
        },
      }),
    );
  } else if (data is String) {
    stdout.writeln(data);
  } else if (data == null && errors.isNotEmpty) {
    // Text mode has no envelope — surface the error message itself.
    for (final e in errors) {
      stderr.writeln('error: ${e['message']}');
    }
  } else {
    stdout.writeln(const JsonEncoder.withIndent('  ').convert(data));
  }
  if (!success) exit(1);
}

Map<String, Object?> _err(String code, String message) => {
  'code': code,
  'message': message,
  'severity': 'error',
  'retryable': false,
};

/// `vm VM <flags…>` — explicit delegation to `quickemu(1)`: resolves
/// the VM name to its conf across the pools (the part quickemu can't
/// do — it needs a path), then execs `quickemu --vm CONF <flags…>`
/// with stdio and exit code passed through. `$QUICKEMU` overrides the
/// binary; `--format` belongs *after* the VM name to reach quickemu.
Future<Never> _cmdVm(
  List<MapEntry<String, String>> confs,
  List<String> vmArgs,
) async {
  if (vmArgs.isEmpty) _usage('vm requires a VM name');
  if (vmArgs.length == 1) {
    _usage('vm requires quickemu flags, e.g. vm ${vmArgs[0]} --status');
  }
  final conf = _findConf(vmArgs[0], confs);
  final exe = Platform.environment['QUICKEMU'] ?? 'quickemu';
  final Process proc;
  try {
    proc = await Process.start(exe, [
      '--vm',
      conf,
      ...vmArgs.sublist(1),
    ], mode: ProcessStartMode.inheritStdio);
  } on ProcessException {
    throw _CliException(
      r'quickemu not found — install it or point $QUICKEMU at the binary',
    );
  }
  exit(await proc.exitCode);
}

Future<void> main(List<String> argv) async {
  final args = _parseArgs(argv);
  if (args.positional.isEmpty) _usage('missing command');
  const store = VmConfigFileStore();
  final confs = _scanConfs(args.dirs);
  final cmd = args.positional;
  try {
    switch (cmd[0]) {
      case 'list':
        if (cmd.length != 1) _usage('list takes no arguments');
        _cmdList(store, confs, args.format);
      case 'groups':
        if (cmd.length != 1) _usage('groups takes no arguments');
        _cmdGroups(confs, args.format);
      case 'profiles':
        if (cmd.length == 1) {
          _cmdProfiles(args.format);
        } else if (cmd.length == 4 && cmd[1] == 'copy') {
          _cmdProfilesCopy(cmd[2], cmd[3], args.format, args.force);
        } else if (cmd.length == 4 && cmd[1] == 'export') {
          _cmdProfilesExport(cmd[2], cmd[3], args.format);
        } else if ((cmd.length == 3 || cmd.length == 4) && cmd[1] == 'import') {
          _cmdProfilesImport(
            cmd[2],
            cmd.length == 4 ? cmd[3] : null,
            args.format,
            args.force,
          );
        } else {
          _usage(
            'usage: profiles | profiles copy SRC DST | '
            'profiles export NAME FILE | profiles import FILE [NAME]',
          );
        }
      case 'prefs':
        if (cmd.length == 1 ||
            (cmd.length == 2 && cmd[1] != 'set' && cmd[1] != 'unset')) {
          _cmdPrefs(cmd.length == 2 ? cmd[1] : null, args.format);
        } else if (cmd[1] == 'set' && cmd.length == 4) {
          _cmdPrefsWrite(
            cmd[2],
            cmd[3],
            unset: false,
            force: args.force,
            format: args.format,
          );
        } else if (cmd[1] == 'unset' && cmd.length == 3) {
          _cmdPrefsWrite(
            cmd[2],
            null,
            unset: true,
            force: args.force,
            format: args.format,
          );
        } else {
          _usage('prefs [KEY | set KEY VALUE | unset KEY]');
        }
      case 'show':
        if (cmd.length != 2) _usage('show requires a VM name');
        _cmdShow(store, _findConf(cmd[1], confs), args.format);
      case 'config':
        _cmdConfig(store, confs, cmd.sublist(1), args.format);
      case 'pools':
        if (cmd.length != 1) _usage('pools takes no arguments');
        _emit('pools', true, {'dirs': args.dirs}, format: args.format);
      case 'vm':
        await _cmdVm(confs, cmd.sublist(1));
      default:
        _usage('unknown command: ${cmd[0]}');
    }
  } on _CliException catch (e) {
    _emit(
      cmd[0],
      false,
      null,
      errors: [_err('NOT_FOUND', e.message)],
      format: args.format,
    );
  } on VmConfigWriteException catch (e) {
    _emit(
      cmd[0],
      false,
      null,
      errors: [_err('WRITE_FAILED', '$e')],
      format: args.format,
    );
  }
}

void _cmdList(
  VmConfigFileStore store,
  List<MapEntry<String, String>> confs,
  String format,
) {
  final vms = <Map<String, String?>>[
    for (final e in confs)
      {
        'name': e.key,
        'conf': e.value,
        'dir': p.dirname(e.value),
        ...store.readKeys(e.value, _listKeys),
      },
  ];
  if (format == 'json') {
    _emit('list', true, {'vms': vms, 'count': vms.length}, format: format);
  } else {
    final lines = vms
        .map(
          (v) =>
              '${v['name']}  os=${v['guest_os'] ?? '-'}  net=${v['network'] ?? '-'}  disk=${v['disk_img'] ?? '-'}  ${p.dirname(v['conf']!)}',
        )
        .join('\n');
    _emit(
      'list',
      true,
      lines.isEmpty ? '(no VMs found)' : lines,
      format: format,
    );
  }
}

/// Collections from the app's tag store (`group:<name>` convention)
/// cross-referenced with the VMs actually on disk — the same
/// grouping the library view shows.
void _cmdGroups(List<MapEntry<String, String>> confs, String format) {
  final prefs = _readPrefs();
  final tagsByVm = <String, List<String>>{};
  final raw = prefs['flutter.vmTags'];
  if (raw is String && raw.isNotEmpty) {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is Map) {
        for (final e in decoded.entries) {
          if (e.value is List) {
            tagsByVm['${e.key}'] = [for (final t in e.value as List) '$t'];
          }
        }
      }
    } on FormatException {
      // Malformed vmTags (hand-edited prefs) — treat as ungrouped.
    }
  }
  // Declared-but-empty collections live in their own pref so they
  // still show up as (empty) groups, same as the app.
  final declared = <String>{};
  final rawDeclared = prefs['flutter.vmCollections'];
  if (rawDeclared is String && rawDeclared.isNotEmpty) {
    try {
      final decoded = jsonDecode(rawDeclared);
      if (decoded is List) declared.addAll(decoded.map((e) => '$e'));
    } on FormatException {
      // Malformed pref — ignore.
    }
  }
  final grouped = groupMachines(
    confs.map((e) => e.key),
    tagsByVm,
    declared: declared,
  );
  if (format == 'json') {
    _emit('groups', true, {
      'groups': {
        for (final e in grouped.entries) e.key ?? '(ungrouped)': e.value,
      },
      'tags': tagsByVm,
    }, format: format);
  } else {
    _emit(
      'groups',
      true,
      grouped.entries
          .map((e) => '${e.key ?? "(ungrouped)"}: ${e.value.join(', ')}')
          .join('\n'),
      format: format,
    );
  }
}

/// Read-only prefs dump — scripts can query workingDirectory, tags,
/// theme settings… without launching the app. Writes stay in the UI:
/// the running app caches prefs and would clobber external edits.
void _cmdPrefs(String? key, String format) {
  final prefs = _readPrefs();
  // Expose keys unprefixed — `flutter.` is a storage detail.
  final flat = {
    for (final e in prefs.entries)
      if (e.key.startsWith('flutter.')) e.key.substring(8): e.value,
  };
  if (key == null) {
    if (format == 'json') {
      _emit('prefs', true, flat, format: format);
    } else {
      final keys = flat.keys.toList()..sort();
      _emit(
        'prefs',
        true,
        keys.isEmpty
            ? '(no prefs — has the app run yet?)'
            : keys.map((k) => '$k=${flat[k]}').join('\n'),
        format: format,
      );
    }
    return;
  }
  _emit(
    'prefs',
    true,
    format == 'json' ? {'key': key, 'value': flat[key]} : '${flat[key] ?? ''}',
    format: format,
  );
}

/// `prefs set/unset` — writes while the app runs are refused: its
/// in-memory cache would clobber the external edit on the next save.
/// VALUE is JSON-coerced when it parses (bool/int/double/list), else
/// stored as a string — e.g. `prefs set extraLibraryDirs '["/mnt"]'`.
void _cmdPrefsWrite(
  String key,
  String? value, {
  required bool unset,
  required bool force,
  required String format,
}) {
  if (!force && _appRunning()) {
    throw _CliException(
      'quickgui is running — it caches prefs and would clobber this '
      'write; close it first or pass --force',
    );
  }
  final prefs = Map<String, Object?>.of(_readPrefs());
  final storageKey = 'flutter.$key';
  Object? stored;
  if (unset) {
    if (!prefs.containsKey(storageKey)) {
      throw _CliException('pref not set: $key');
    }
    prefs.remove(storageKey);
  } else {
    try {
      stored = jsonDecode(value!);
    } catch (_) {
      stored = value;
    }
    prefs[storageKey] = stored;
  }
  _writePrefs(prefs);
  _emit(
    unset ? 'prefs.unset' : 'prefs.set',
    true,
    format == 'json'
        ? {'key': key, 'value': stored}
        : unset
        ? '$key removed'
        : '$key=$value',
    format: format,
  );
}

void _cmdShow(VmConfigFileStore store, String confPath, String format) {
  final text = File(confPath).readAsStringSync();
  final entries = <String, String>{};
  final re = RegExp(r'^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*)$');
  for (final line in text.split('\n')) {
    final m = re.firstMatch(line);
    if (m != null && !line.trimLeft().startsWith('#')) {
      entries[m[1]!] = decodeVmValue(
        m[2]!.trim().replaceAll(RegExp(r'^"|"$'), ''),
      );
    }
  }
  _emit(
    'show',
    true,
    format == 'json'
        ? {
            'name': p.basenameWithoutExtension(confPath),
            'conf': confPath,
            'entries': entries,
          }
        : entries.entries.map((e) => '${e.key}="${e.value}"').join('\n'),
    format: format,
  );
}

void _cmdConfig(
  VmConfigFileStore store,
  List<MapEntry<String, String>> confs,
  List<String> sub,
  String format,
) {
  if (sub.isEmpty) _usage('config requires get|set');
  switch (sub[0]) {
    case 'get':
      if (sub.length != 3) _usage('config get VM KEY');
      final conf = _findConf(sub[1], confs);
      final value = store.read(conf, sub[2]);
      _emit(
        'config.get',
        true,
        format == 'json'
            ? {'vm': sub[1], 'key': sub[2], 'value': value}
            : (value ?? ''),
        format: format,
      );
    case 'set':
      if (sub.length != 4) _usage('config set VM KEY VALUE');
      final conf = _findConf(sub[1], confs);
      store.write(conf, sub[2], sub[3]);
      _emit(
        'config.set',
        true,
        format == 'json'
            ? {'vm': sub[1], 'key': sub[2], 'value': sub[3], 'conf': conf}
            : '${sub[1]}: ${sub[2]}="${sub[3]}"',
        format: format,
      );
    case 'unset':
      if (sub.length != 3) _usage('config unset VM KEY');
      final conf = _findConf(sub[1], confs);
      store.delete(conf, sub[2]);
      _emit(
        'config.unset',
        true,
        format == 'json'
            ? {'vm': sub[1], 'key': sub[2], 'conf': conf}
            : '${sub[1]}: ${sub[2]} removed',
        format: format,
      );
    default:
      _usage('unknown config subcommand: ${sub[0]}');
  }
}
