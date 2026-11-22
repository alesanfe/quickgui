// Shared scenario builders (QA backlog QGU-040).
//
// VM .conf files are `key="value"` line files consumed by
// VmConfigFileStore and the real quickemu. Dozens of tests used to
// hand-write the same literals (`guest_os="linux"\nram="4G"\n`); these
// builders keep the important values visible at each call site while
// making the conf shape consistent — and give hostile-input tests a
// `rawLines` escape hatch for content no key/value pair can express.
//
// Deliberately small: no boolean-flag builder, no inheritance chain.
// When a test needs something unusual, write the literal — clarity of
// the case beats reuse.

import 'dart:io';

/// Ordered key/value entries for [vmConfContent]. Iteration order is
/// preserved (Dart maps are insertion-ordered), which matters because
/// the conf parser is first-match-wins.
typedef VmConfEntries = Map<String, String>;

/// Builds .conf file content: `key="value"` lines in [entries] order,
/// then any [rawLines] verbatim (for malformed/binary-adjacent cases).
///
/// Values are emitted verbatim — callers pass already-safe strings;
/// tests that need quotes/newlines inside a value should use
/// [rawLines] instead of trying to smuggle them through a key.
String vmConfContent(
  VmConfEntries entries, {
  List<String> rawLines = const [],
}) {
  final buf = StringBuffer();
  entries.forEach((k, v) => buf.writeln('$k="$v"'));
  for (final line in rawLines) {
    buf.writeln(line);
  }
  return buf.toString();
}

/// The canonical minimal bootable-ish conf most tests need:
/// `guest_os` + optional `ram`, plus any extra entries merged in
/// (later keys win on duplicate names — pass distinct keys).
String minimalVmConf({
  String guestOs = 'linux',
  String ram = '4G',
  VmConfEntries extra = const {},
  List<String> rawLines = const [],
}) => vmConfContent({
  'guest_os': guestOs,
  'ram': ram,
  ...extra,
}, rawLines: rawLines);

/// Writes [content] (usually from [minimalVmConf]/[vmConfContent]) to
/// `<dir>/<name>` and returns the file path. Parent dirs are created.
String writeVmConfFile(Directory dir, String name, String content) {
  final f = File('${dir.path}/$name');
  f.createSync(recursive: true);
  f.writeAsStringSync(content);
  return f.path;
}

/// Shorthand: write a minimal conf and return its path.
String writeMinimalVmConf(
  Directory dir,
  String name, {
  String guestOs = 'linux',
  String ram = '4G',
  VmConfEntries extra = const {},
  List<String> rawLines = const [],
}) => writeVmConfFile(
  dir,
  name,
  minimalVmConf(guestOs: guestOs, ram: ram, extra: extra, rawLines: rawLines),
);
