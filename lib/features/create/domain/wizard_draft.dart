/// QGUI-P0-017 — serializable draft of the creation wizard. Pure
/// domain: no flutter, no dart:io. The draft is the contractual
/// boundary between the wizard's mutable state and the preferences
/// store; serialization lives here so corruption, version drift and
/// partial writes are handled in one tested place.
///
/// Storage contract:
/// - JSON object with a `v` schema version — unknown newer versions
///   are dropped, never half-applied.
/// - Catalogue selections serialize as CODES (os code, version string,
///   option slug), never as embedded objects: the catalogue is the
///   source of truth and a draft must re-resolve against it on
///   restore, which is how catalogue changes are detected.
/// - No secrets: the wizard state carries none by design (resource
///   sizes, viewer choice, profile id) — do not add credential fields
///   here; autoinstall secrets live in the secret store.
library;

import 'dart:convert';

class WizardDraft {
  const WizardDraft({
    required this.step,
    required this.importImage,
    required this.osCode,
    required this.version,
    required this.option,
    required this.profileId,
    required this.profileAuto,
    required this.ram,
    required this.cores,
    required this.disk,
    required this.viewer,
    required this.startAfter,
    required this.savedAt,
  });

  final int step;
  final bool importImage;
  final String? osCode;
  final String? version;
  final String? option;
  final String profileId;
  final bool profileAuto;
  final String ram;
  final String cores;
  final String disk;
  final String viewer;
  final bool startAfter;
  final DateTime savedAt;

  static const schemaVersion = 1;

  Map<String, Object?> toJson() => {
    'v': schemaVersion,
    'step': step,
    'import': importImage,
    if (osCode != null) 'os': osCode,
    if (version != null) 'version': version,
    if (option != null) 'option': option,
    'profile': profileId,
    'profileAuto': profileAuto,
    'ram': ram,
    'cores': cores,
    'disk': disk,
    'viewer': viewer,
    'startAfter': startAfter,
    'savedAt': savedAt.toUtc().toIso8601String(),
  };

  String encode() => jsonEncode(toJson());

  /// Tolerant decode: null on ANY deviation — corrupt JSON, wrong
  /// types, unknown newer schema version. A draft is a convenience,
  /// never data worth crashing or mis-restoring over; the worst
  /// correct outcome of dropping one is the wizard starting blank.
  static WizardDraft? tryDecode(String raw) {
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } catch (_) {
      return null;
    }
    if (decoded is! Map) return null;
    // A typed local — type promotion of the try-assigned variable
    // does not reach the nested closure below, so every read goes
    // through this map instead.
    final Map<dynamic, dynamic> map = decoded;
    final schema = map['v'];
    if (schema is! int || schema > schemaVersion) return null;
    String? str(String key) {
      final v = map[key];
      return v is String ? v : null;
    }

    final step = map['step'];
    final importImage = map['import'];
    final profileId = str('profile');
    final ram = str('ram');
    final cores = str('cores');
    final disk = str('disk');
    final viewer = str('viewer');
    final startAfter = map['startAfter'];
    final savedAtRaw = str('savedAt');
    if (step is! int ||
        importImage is! bool ||
        profileId == null ||
        ram == null ||
        cores == null ||
        disk == null ||
        viewer == null ||
        startAfter is! bool ||
        savedAtRaw == null) {
      return null;
    }
    final profileAutoRaw = map['profileAuto'];
    return WizardDraft(
      step: step.clamp(0, 4),
      importImage: importImage,
      osCode: str('os'),
      version: str('version'),
      option: str('option'),
      profileId: profileId,
      profileAuto: profileAutoRaw is! bool || profileAutoRaw,
      ram: ram,
      cores: cores,
      disk: disk,
      viewer: viewer,
      startAfter: startAfter,
      savedAt:
          DateTime.tryParse(savedAtRaw) ??
          DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
    );
  }
}
