import 'dart:io';

/// Canonical skip taxonomy (QA backlog QGU-043).
///
/// Every `skip:` reason and `markTestSkipped` message in the suite must
/// start with `[<kind>]` so coverage loss is greppable, countable and
/// attributable — a bare free-text reason hides whether the suite lost
/// coverage because a tool is absent, a platform precondition failed or
/// a fixture was never configured.
enum SkipKind {
  /// An external binary the test needs is not installed
  /// (qemu-img, ssh-keygen, socat…).
  tool('tool'),

  /// The host OS/arch doesn't satisfy a documented precondition
  /// (POSIX sh, /proc, symlink privileges…).
  platform('platform'),

  /// Needs a display, device or xvfb runner that isn't available.
  device('device'),

  /// The quickemu/quickget backend is absent or doesn't speak the
  /// contract the test targets.
  backend('backend'),

  /// /dev/kvm exists but isn't usable by this user/runner.
  kvm('kvm'),

  /// A test fixture or env var (BATTERY_CONF, QUICKEMU_REPO…) wasn't
  /// configured for this run.
  fixture('fixture'),

  /// The scenario legitimately doesn't apply here — never a coverage
  /// loss, used sparingly.
  notApplicable('n/a');

  SkipKind(this.tag);

  /// The `[tag]` prefix embedded in every canonical reason.
  final String tag;
}

/// Builds a canonical skip reason: `[<kind>] <detail>`.
String skipReason(SkipKind kind, String detail) => '[${kind.tag}] $detail';

/// Strict-skip mode (QGU-043): when `QUICKGUI_STRICT_SKIPS=1` the
/// precondition helpers return `null` instead of a skip reason, so the
/// tests run and FAIL loudly on a misconfigured runner instead of
/// hiding behind a skip. Enable it on jobs where the precondition is
/// supposed to hold (e.g. the e2e-ui workflow, which installs a real
/// quickemu).
bool get strictSkips => Platform.environment['QUICKGUI_STRICT_SKIPS'] == '1';
