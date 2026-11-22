import 'package:quickgui/features/catalog/domain/installation_capabilities.dart';

/// Installation-mode values shared by the customize dialog and the
/// defended flag builder. `default` emits no install flag, `unattended`
/// emits `--unattended`, `manual` emits `--disable-unattended`.
abstract final class InstallMode {
  static const String standard = 'default';
  static const String unattended = 'unattended';
  static const String manual = 'manual';
}

/// A download option the selected artifact cannot honour. Thrown by
/// [buildDownloadFlags] — the UI disables the control, but restored
/// state or programmatic callers must not bypass validation.
class UnsupportedDownloadOption implements Exception {
  const UnsupportedDownloadOption({
    required this.option,
    required this.osCode,
    required this.capability,
    this.release,
    this.edition,
    this.architecture,
  });

  /// The quickget flag that was rejected (e.g. `--unattended`).
  final String option;

  /// quickget catalogue code of the selected system.
  final String osCode;

  /// The capability that failed validation.
  final InstallationCapability capability;

  final String? release;
  final String? edition;
  final String? architecture;

  @override
  String toString() =>
      'UnsupportedDownloadOption: $option is not supported for '
      '$osCode'
      '${release != null ? ' $release' : ''}'
      '${edition != null && edition!.isNotEmpty ? ' ($edition)' : ''}'
      '${architecture != null ? ' [$architecture]' : ''} '
      '(capability: ${capability.name})';
}

/// Builds the quickget argument tail for a download, defending every
/// installation option against the artifact's resolved
/// [InstallationCapabilities]. This is the single place flags are
/// produced — the customize dialog and any programmatic caller share
/// it, so an unsupported combination can never reach the command
/// line.
///
/// Throws [UnsupportedDownloadOption] when:
/// - `installMode == unattended` but the artifact does not support
///   unattended installation;
/// - `installMode == manual` but the artifact has no automatic
///   unattended media to disable;
/// - `cloudInit` is requested but the seed mechanism is unsupported
///   (defensive — currently universal).
List<String> buildDownloadFlags({
  required String osCode,
  required InstallationCapabilities capabilities,
  String installMode = InstallMode.standard,
  bool cloudInit = false,
  String minimumTrust = '',
  String arch = 'amd64',
  String? release,
  String? edition,
}) {
  UnsupportedDownloadOption reject(
    String option,
    InstallationCapability capability,
  ) => UnsupportedDownloadOption(
    option: option,
    osCode: osCode,
    capability: capability,
    release: release,
    edition: edition,
    architecture: arch,
  );

  if (installMode == InstallMode.unattended &&
      !capabilities.supports(InstallationCapability.unattendedInstall)) {
    throw reject('--unattended', InstallationCapability.unattendedInstall);
  }
  if (installMode == InstallMode.manual &&
      !capabilities.supports(InstallationCapability.unattendedOptOut)) {
    throw reject(
      '--disable-unattended',
      InstallationCapability.unattendedOptOut,
    );
  }
  if (cloudInit &&
      !capabilities.supports(InstallationCapability.cloudInitSeed)) {
    throw reject('--cloud-init', InstallationCapability.cloudInitSeed);
  }

  return [
    if (arch != 'amd64') ...['--arch', arch],
    if (installMode == InstallMode.unattended) '--unattended',
    if (installMode == InstallMode.manual) '--disable-unattended',
    if (cloudInit && installMode != InstallMode.manual) '--cloud-init',
    if (minimumTrust.isNotEmpty) ...['--minimum-trust', minimumTrust],
  ];
}
