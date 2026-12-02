import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/domain/guest_platforms.dart';

/// One coded profile problem — the Dart mirror of quickprovision's
/// `ValidationIssue` (tools/quickprovision/validation.go). Codes are
/// the contract the UI localizes; [message] is the engine's English
/// text, shown as-is when no translation exists. The backend remains
/// authoritative — this mirror only predicts rejection early.
class ProfileIssue {
  const ProfileIssue({
    required this.code,
    required this.field,
    required this.message,
    this.parameters = const {},
  });

  /// Stable issue code — EXPECT_NOT_ALLOWED_FOR_SILENT_CHECK,
  /// UNKNOWN_PLATFORM, UNKNOWN_CHECK_TYPE, INVALID_FIELD_VALUE or
  /// PROFILE_INVALID. Never localized.
  final String code;

  /// JSON-pointer-ish path — `/verify/<index>/<toml-field>`.
  final String field;
  final String message;
  final Map<String, Object?> parameters;
}

// Issue codes — MUST stay identical to validation.go's constants;
// the parity test pins the shared fixture expectations.
const codeExpectSilentCheck = 'EXPECT_NOT_ALLOWED_FOR_SILENT_CHECK';
const codeUnknownPlatform = 'UNKNOWN_PLATFORM';
const codeUnknownCheckType = 'UNKNOWN_CHECK_TYPE';
const codeInvalidField = 'INVALID_FIELD_VALUE';
const codeProfileInvalid = 'PROFILE_INVALID';

/// Check types that emit no stdout on POSIX/Windows — rc-only probes,
/// so `expect` (an output-substring match) can never satisfy them
/// there. Mirrors `silentCheckTypes` in validation.go; sysctl is NOT
/// silent (it emits the key's value) and neither is dns — its answer
/// probes print the resolved line so expect can pin an address.
/// RouterOS compiles the same types to :put-emitting commands, so a
/// routeros-only platforms[] gate keeps expect usable.
const _silentCheckTypes = <String>{
  'service',
  'file',
  'port',
  'http',
  'binary',
  'mount',
  'listener',
  'process',
};

/// The engine's closed verify-type enum — mirrors `knownCheckTypes`
/// in validation.go.
const _knownCheckTypes = <String>{
  '',
  'command',
  'manual',
  'metric',
  'service',
  'file',
  'port',
  'http',
  'package',
  'process',
  'tcp',
  'binary',
  'mount',
  'sysctl',
  'listener',
  'dns',
  'version',
  'log',
  'derive',
  'chain',
  'group',
  'qmp',
  'qmp-probe',
  'proc',
  'snapshot',
  'manifest',
  'preset',
  'tls',
  'banner',
};

/// expectForbidden — mirror of the Go predicate: `expect` on a silent
/// type is meaningless unless platforms[] restricts the check to
/// routeros (whose compilers emit verdicts for those types).
bool expectForbiddenFor(AutomationCheck c) {
  if (c.expect.isEmpty || !_silentCheckTypes.contains(c.type)) {
    return false;
  }
  if (c.platforms.isEmpty) return true;
  return c.platforms.any((pl) => pl != 'routeros');
}

/// checkCompatibilityIssues mirrors `ValidateCheckCompatibility` —
/// the per-check rules validateProfile enforces, returned as coded
/// issues so the form can predict engine rejection before the profile
/// is written. [index] is the check's position in [[verify]] and only
/// feeds issue paths.
List<ProfileIssue> checkCompatibilityIssues(AutomationCheck check, int index) {
  String path(String field) => '/verify/$index/$field';
  final issues = <ProfileIssue>[];

  for (final pl in check.platforms) {
    if (!guestPlatformIds.contains(pl)) {
      issues.add(
        ProfileIssue(
          code: codeUnknownPlatform,
          field: path('platforms'),
          message: 'unknown platform "$pl"',
          parameters: {'platform': pl, 'index': index},
        ),
      );
    }
  }

  if (expectForbiddenFor(check)) {
    issues.add(
      ProfileIssue(
        code: codeExpectSilentCheck,
        field: path('expect'),
        message:
            'type ${check.type} emits no output on POSIX/Windows — '
            'expect "${check.expect}" can never match',
        parameters: {
          'type': check.type,
          'expect': check.expect,
          'index': index,
        },
      ),
    );
  }

  if (!const {'', 'required', 'warning', 'info'}.contains(check.severity)) {
    issues.add(
      ProfileIssue(
        code: codeInvalidField,
        field: path('severity'),
        message: 'severity "${check.severity}" is not required|warning|info',
        parameters: {'severity': check.severity, 'index': index},
      ),
    );
  }

  if (check.timeoutSec < 0) {
    issues.add(
      ProfileIssue(
        code: codeInvalidField,
        field: path('timeout_sec'),
        message: 'timeout_sec ${check.timeoutSec} is negative',
        parameters: {'timeoutSec': check.timeoutSec, 'index': index},
      ),
    );
  }
  if (check.retries < 0) {
    issues.add(
      ProfileIssue(
        code: codeInvalidField,
        field: path('retries'),
        message: 'retries ${check.retries} is negative',
        parameters: {'retries': check.retries, 'index': index},
      ),
    );
  }

  // unknown type — mirrors the Go validator, which emits this last.
  if (!_knownCheckTypes.contains(check.type)) {
    issues.add(
      ProfileIssue(
        code: codeUnknownCheckType,
        field: path('type'),
        message: 'unknown type "${check.type}"',
        parameters: {'type': check.type, 'index': index},
      ),
    );
  }
  return issues;
}

/// Localized rendering hook — the form maps codes to translated
/// strings; unknown codes fall back to the engine message so a newer
/// backend's codes still surface readably.
String profileIssueText(ProfileIssue issue) => issue.message;

/// Aggregate check for a whole profile's custom checks — indexes match
/// the [[verify]] order only when the caller passes the expanded list
/// (defaultChecks + custom checks + preset expansions are engine-side;
/// the GUI can only index what it declared).
List<ProfileIssue> profileCheckIssues(Iterable<AutomationCheck> checks) {
  final issues = <ProfileIssue>[];
  var i = 0;
  for (final c in checks) {
    issues.addAll(checkCompatibilityIssues(c, i));
    i++;
  }
  return issues;
}

/// AutomationCheck → the TOML [[verify]] fields the mirror reads —
/// kept here so tests and the dialog build candidates identically.
AutomationCheck checkFromDialog({
  required String name,
  required String type,
  String run = '',
  String expect = '',
  String severity = 'required',
  int timeoutSec = 0,
  int retries = 0,
  List<String> platforms = const [],
}) => AutomationCheck(
  name: name,
  type: type,
  run: run,
  expect: expect,
  severity: severity,
  timeoutSec: timeoutSec,
  retries: retries,
  platforms: platforms,
);
