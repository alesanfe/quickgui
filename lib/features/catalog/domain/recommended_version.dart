import 'option.dart';
import 'version.dart';

/// Picks the release a "quick start"/default action should offer out
/// of [versions]. The catalogue order is inconsistent — Debian and
/// Fedora come newest-first, Ubuntu is chronological (so `.first` is
/// 14.04!), macOS is a codename list — and Fedora's head entry is a
/// beta. A blind `.first` therefore offered Ubuntu 14.04 and macOS
/// Lion. Falls back to the last entry for non-numeric lists, matching
/// the chronological convention macOS follows.
Version recommendedVersionFor(String code, List<Version> versions) {
  // assert() is debug-only — a catalogue entry with zero versions
  // (real data) would otherwise reach `reduce` on an empty pool and
  // surface as an opaque StateError in release builds.
  ArgumentError.checkNotNull(versions.isNotEmpty ? versions : null, 'versions');
  final stable = versions.where((v) => !_unstable.hasMatch(v.version));
  final pool = (stable.isEmpty ? versions : stable).toList();
  if (code == 'ubuntu' || code == 'ubuntu-server') {
    // Long-term support = April releases (YY.04). Taking the numeric
    // max also prefers the newest point release (24.04.5 > 24.04).
    final lts = pool.where((v) => _ubuntuLts.hasMatch(v.version)).toList();
    if (lts.isNotEmpty) return _maxDotted(lts);
  }
  if (code == 'macos') return pool.last; // chronological codename list
  final numeric = pool.map((v) => _dotted(v.version)).toList();
  if (numeric.every((n) => n != null)) return _maxDotted(pool);
  return pool.last;
}

/// Picks the edition/flavour [options] a default action should use.
/// Fedora's flagship is Workstation (the list leads with Budgie) and
/// Debian's `standard` live image is console-only, so desktop users
/// want GNOME. Anything unlisted keeps catalogue order (`.first`).
Option? recommendedOptionFor(String code, List<Option> options) {
  if (options.isEmpty) return null;
  final want = _preferredOption[code];
  if (want != null) {
    for (final o in options) {
      if (o.option.toLowerCase() == want) return o;
    }
  }
  return options.first;
}

final _unstable = RegExp(
  r'(?:^|[^a-z])(?:beta|alpha|rc\d*|daily|nightly|test|preview|'
  r'insider|snapshot|dev)(?:[^a-z]|$)',
  caseSensitive: false,
);

final _ubuntuLts = RegExp(r'^\d+\.04(?:\.\d+)*$');

const _preferredOption = {'fedora': 'workstation', 'debian': 'gnome'};

List<int>? _dotted(String version) {
  final parts = version.split('.');
  if (parts.isEmpty) return null;
  final nums = <int>[];
  for (final p in parts) {
    final n = int.tryParse(p);
    if (n == null) return null;
    nums.add(n);
  }
  return nums;
}

Version _maxDotted(List<Version> pool) => pool.reduce(
  (a, b) =>
      _compareDotted(_dotted(a.version)!, _dotted(b.version)!) >= 0 ? a : b,
);

int _compareDotted(List<int> a, List<int> b) {
  for (var i = 0; i < a.length && i < b.length; i++) {
    if (a[i] != b[i]) return a[i] - b[i];
  }
  return a.length - b.length;
}
