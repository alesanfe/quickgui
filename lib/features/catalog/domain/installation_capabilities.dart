/// Typed installation capabilities for a catalogue artifact.
///
/// The GUI must never infer capabilities from visible text or from the
/// mere presence of a tag id in isolation — capabilities are resolved
/// here, once, from structured inputs (OS code + scoped tag set), and
/// every verdict carries the reason a control is enabled or disabled.
///
/// Backend contract mirrored (quickemu/tools/quickget-vm):
/// - `--unattended` is honoured for `ubuntu-server`
///   (`genUbuntuAutoinstall`, subiquity user-data + NoCloud seed) and
///   inside the Windows custom pipeline (`flag == "--unattended"`
///   builds `unattended.iso` + virtio-win drivers). Every other OS
///   prints a warning and ignores the flag.
/// - Retail Windows ISOs (Win10/11 filename pattern) get an
///   `unattended.iso` built automatically; `--disable-unattended`
///   suppresses it. The flag is meaningless for guests without
///   automatic unattended media.
/// - `--cloud-init` attaches a NoCloud `seed.iso` for ANY image
///   (`wantSeed` in conf_gen.go) — the mechanism is universal; whether
///   the guest consumes it depends on the OS, not the artifact.
/// - `*-cloud` catalog entries are pre-imaged disks: the seed is
///   generated even without the flag (QE-041).
///
/// Until quickget emits per-artifact capability declarations (E4),
/// this resolver is the single place that encodes those rules. It is
/// covered by drift tests; do not scatter `osCode ==` checks in the UI.
library;

import 'package:meta/meta.dart';

/// Installation modes the download flow can request via quickget flags.
enum InstallationCapability {
  /// `--unattended`: quickget configures an unattended installation.
  /// Implemented for ubuntu-server (autoinstall) and Windows guests
  /// (unattended media + virtio drivers).
  unattendedInstall,

  /// `--disable-unattended`: suppresses automatic unattended media.
  /// Meaningful only where quickget builds that media automatically —
  /// Windows guests today.
  unattendedOptOut,

  /// `--cloud-init`: attach a NoCloud seed.iso to the VM config.
  /// Universal mechanism — honoured for every downloadable image.
  cloudInitSeed,

  /// Seed attached without any flag: `*-cloud` pre-imaged entries
  /// always get cloud-init (QE-041).
  cloudInitAutomatic,
}

/// Verdict for a single capability.
enum CapabilityState {
  /// Confirmed supported — the control may be enabled.
  supported,

  /// Supported with caveats (e.g. partial automation).
  partial,

  /// Confirmed NOT supported — quickget would ignore or reject it.
  unsupported,

  /// No evidence either way — treat as not confirmed, never as
  /// supported.
  unknown,
}

class CapabilityVerdict {
  const CapabilityVerdict(this.state, {this.reason = ''});

  const CapabilityVerdict.supported([this.reason = ''])
    : state = CapabilityState.supported;
  const CapabilityVerdict.partial([this.reason = ''])
    : state = CapabilityState.partial;
  const CapabilityVerdict.unsupported([this.reason = ''])
    : state = CapabilityState.unsupported;
  const CapabilityVerdict.unknown([this.reason = ''])
    : state = CapabilityState.unknown;

  final CapabilityState state;

  /// Machine-usable reason: a taxonomy tag id or a short backend-rule
  /// reference. Presentation translates it; logic never parses it.
  final String reason;

  bool get isSupported =>
      state == CapabilityState.supported || state == CapabilityState.partial;
}

/// Immutable per-artifact capability set.
@immutable
class InstallationCapabilities {
  const InstallationCapabilities._(this._verdicts);

  final Map<InstallationCapability, CapabilityVerdict> _verdicts;

  factory InstallationCapabilities.resolved(
    Map<InstallationCapability, CapabilityVerdict> verdicts,
  ) => InstallationCapabilities._(
    Map.unmodifiable({
      for (final c in InstallationCapability.values)
        c: verdicts[c] ?? const CapabilityVerdict.unknown(),
    }),
  );

  CapabilityVerdict verdict(InstallationCapability c) =>
      _verdicts[c] ?? const CapabilityVerdict.unknown();

  /// True only when the capability is confirmed supported (or partial).
  /// Unknown is NOT supported — an unconfirmed capability must not
  /// produce a flag the backend may silently ignore.
  bool supports(InstallationCapability c) => verdict(c).isSupported;

  @override
  bool operator ==(Object other) =>
      other is InstallationCapabilities &&
      InstallationCapability.values.every(
        (c) =>
            _verdicts[c]?.state == other._verdicts[c]?.state &&
            _verdicts[c]?.reason == other._verdicts[c]?.reason,
      );

  @override
  int get hashCode => InstallationCapability.values.fold(
    0,
    (h, c) => h * 31 + (_verdicts[c]?.state.index ?? 0),
  );
}

/// Backend-rule mirror, kept deliberately small and centralized so a
/// drift test can compare it against quickget-vm.
class _BackendRules {
  /// `--unattended` autoinstall path (image_unattended.go genUbuntuAutoinstall).
  static const unattendedAutoinstall = 'ubuntu-server';

  /// OS-code prefixes whose custom pipeline honours `--unattended` /
  /// `--disable-unattended` for unattended media (image_unattended.go).
  static const unattendedMediaPrefixes = ['windows'];

  /// `*-cloud` entries always get a cloud-init seed (conf_gen.go QE-041).
  static const cloudSuffix = '-cloud';
}

/// Resolves capabilities for one artifact selection.
///
/// [osCode] is the quickget catalogue code (structured id, not display
/// text). [tags] is the scoped tag set for the chosen
/// release/edition/architecture (`metadata.tagsFor(...)`) — curated
/// installation tags can refine a verdict, and explicit negative
/// automation tags downgrade it. Backend rules remain authoritative
/// for the flags quickget actually implements.
InstallationCapabilities installationCapabilitiesFor({
  required String osCode,
  Set<String> tags = const {},
}) {
  bool hasAny(Iterable<String> ids) => tags.any(ids.contains);

  // -- unattendedInstall -------------------------------------------------
  // Backend implements --unattended for ubuntu-server (autoinstall)
  // and for Windows guests (unattended media). Everywhere else the
  // flag is ignored with a warning → unsupported, a fact about the
  // tool, not an unknown.
  final CapabilityVerdict unattended;
  if (hasAny(const ['automation-broken'])) {
    unattended = const CapabilityVerdict.unsupported('automation-broken');
  } else if (hasAny(const ['unattended-partial'])) {
    unattended = const CapabilityVerdict.partial('unattended-partial');
  } else if (osCode == _BackendRules.unattendedAutoinstall) {
    unattended = const CapabilityVerdict.supported('unattended-supported');
  } else if (_BackendRules.unattendedMediaPrefixes.any(osCode.startsWith)) {
    unattended = const CapabilityVerdict.supported('windows-unattended-media');
  } else if (hasAny(const ['unattended-supported', 'autoinstall'])) {
    unattended = const CapabilityVerdict.supported('unattended-supported');
  } else {
    unattended = const CapabilityVerdict.unsupported(
      'quickget-unattended-scope',
    );
  }

  // -- unattendedOptOut --------------------------------------------------
  // --disable-unattended only matters where quickget auto-builds
  // unattended media (Windows guests today).
  final CapabilityVerdict optOut;
  if (_BackendRules.unattendedMediaPrefixes.any(osCode.startsWith)) {
    optOut = const CapabilityVerdict.supported('windows-unattended-media');
  } else if (hasAny(const ['automation-broken'])) {
    optOut = const CapabilityVerdict.unsupported('automation-broken');
  } else {
    optOut = const CapabilityVerdict.unsupported('no-auto-unattended');
  }

  // -- cloudInitSeed -----------------------------------------------------
  // Universal: conf_gen.go attaches seed.iso for any image when the
  // flag (or *-cloud) requests it.
  final CapabilityVerdict seed;
  if (hasAny(const ['automation-broken'])) {
    seed = const CapabilityVerdict.unsupported('automation-broken');
  } else {
    seed = const CapabilityVerdict.supported('cloud-init');
  }

  // -- cloudInitAutomatic ------------------------------------------------
  final CapabilityVerdict auto;
  if (osCode.endsWith(_BackendRules.cloudSuffix)) {
    auto = const CapabilityVerdict.supported('cloud-image');
  } else {
    auto = const CapabilityVerdict.unknown('not-cloud-image');
  }

  return InstallationCapabilities.resolved({
    InstallationCapability.unattendedInstall: unattended,
    InstallationCapability.unattendedOptOut: optOut,
    InstallationCapability.cloudInitSeed: seed,
    InstallationCapability.cloudInitAutomatic: auto,
  });
}

/// Maps a non-[CapabilityState.supported] verdict to a stable reason
/// key the presentation layer translates via `context.t`. Reasons are
/// deliberately coarse — the UI explains the *category* of block, not
/// backend internals.
String capabilityBlockKey(
  InstallationCapability capability,
  CapabilityVerdict verdict,
) {
  if (verdict.state == CapabilityState.supported ||
      verdict.state == CapabilityState.partial) {
    return '';
  }
  return switch (capability) {
    InstallationCapability.unattendedInstall =>
      verdict.reason == 'automation-broken'
          ? 'install-blocked-automation'
          : 'install-blocked-unattended-scope',
    InstallationCapability.unattendedOptOut =>
      verdict.reason == 'automation-broken'
          ? 'install-blocked-automation'
          : 'install-blocked-no-auto-unattended',
    InstallationCapability.cloudInitSeed =>
      verdict.reason == 'automation-broken'
          ? 'install-blocked-automation'
          : 'install-blocked-unconfirmed',
    InstallationCapability.cloudInitAutomatic => 'install-blocked-unconfirmed',
  };
}
