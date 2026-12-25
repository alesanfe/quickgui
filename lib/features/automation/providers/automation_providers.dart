import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';
import 'package:path/path.dart' as p;

import 'package:quickgui/core/extensions/preferences_repository_x.dart';
import 'package:quickgui/core/constants/preference_keys.dart';
import 'package:quickgui/core/logging/app_logging.dart';
import 'package:quickgui/features/activity/domain/app_operation.dart';
import 'package:quickgui/features/activity/providers/activity_providers.dart';
import 'package:quickgui/features/automation/application/ports/automation_backend.dart';
import 'package:quickgui/features/automation/domain/automation_event.dart';
import 'package:quickgui/features/automation/domain/automation_profile.dart';
import 'package:quickgui/features/automation/domain/profile_validation.dart';
import 'package:quickgui/features/automation/domain/automation_run.dart';
import 'package:quickgui/features/automation/infrastructure/quickprovision_backend.dart';
import 'package:quickgui/features/machines/application/ports/proc.dart';
import 'package:quickgui/features/machines/providers/backend_providers.dart';
import 'package:quickgui/infrastructure/process/host_process.dart';
import 'package:quickgui/infrastructure/process/system_process_runner.dart';
import 'package:quickgui/infrastructure/secrets/secret_store.dart';
import 'package:quickgui/shared/models/operation_state.dart';
import 'package:quickgui/shared/providers/preferences_providers.dart';
import 'package:quickgui/shared/providers/working_directory_provider.dart';
import 'package:quickgui/core/io/atomic_file_io.dart';
part 'automation_controller.dart';
part 'automation_controller_discovery.dart';
part 'automation_controller_watcher.dart';
part 'automation_controller_env.dart';

/// The automation engine backend (`quickprovision` CLI adapter).
final automationBackendProvider = Provider<AutomationBackend>(
  (ref) => QuickprovisionBackend(
    SystemProcessRunner(),
    workingDirectory: () => ref.read(workingDirectoryProvider),
  ),
);

/// `quickprovision` availability on PATH — null while probing.
final automationAvailableProvider = FutureProvider<bool>(
  (ref) => ref.watch(automationBackendProvider).checkAvailability(),
);

/// GUEST-06: the session keyring backing store — overridable in tests.
final automationSecretsProvider = Provider<SecretStore>((ref) => SecretStore());

/// UI-facing state of the automation feature: the last plan preview
/// plus the live/finished run the event stream produced.
class AutomationUiState {
  const AutomationUiState({
    this.plan,
    this.profilePath,
    this.run,
    this.log = const [],
    this.busy = false,
    this.rawToml,
    this.rawTomlModified = false,
    this.externalRuns = const [],
    this.hiddenRunKeys = const {},
    this.planError,
    this.logDropped = 0,
    this.discoveryFailures = 0,
  });

  /// Envelope `data` from `quickprovision plan` — steps/provider/warnings.
  final ProvisionPlan? plan;

  /// Where the generated TOML profile was written.
  final String? profilePath;

  /// Folded event-stream state — null until the first run.
  final AutomationRun? run;

  /// Described event lines, newest last (bounded tail).
  final List<String> log;

  /// A blocking request (plan/write) is in flight.
  final bool busy;

  /// AUT-TOML-002: when set, this TOML — not `profile.toToml()` — is
  /// the source of truth for the next plan/run. The form keeps its
  /// values for display but never silently overwrites the edit.
  final String? rawToml;

  /// True once the user edited the raw TOML by hand.
  final bool rawTomlModified;

  /// AUT-RUN-004: runs discovered on disk under the work dir's VM
  /// folders (external/CLI/batch origins), newest first.
  final List<AutomationRunSummary> externalRuns;

  /// AUT-RUN-004: `vmDir|runId` keys the user hid from the found-runs
  /// list — persisted in preferences, never deletes evidence.
  final Set<String> hiddenRunKeys;

  /// AUT-TOML-003: engine-reported plan failure (syntax/schema with
  /// line/column context) — distinct from a missing binary.
  final String? planError;

  /// AUT-UX-004: how many log lines the bounded tail discarded —
  /// the full stream lives in the run's events.jsonl artifact.
  final int logDropped;

  /// AUT-DISC-007: VM dirs the last discovery scan could not inspect
  /// (deleted, permission denied, engine error). >0 means the run
  /// list may be incomplete — surfaced as a note, never silent.
  final int discoveryFailures;

  AutomationUiState copyWith({
    ProvisionPlan? Function()? plan,
    String? profilePath,
    AutomationRun? run,
    List<String>? log,
    bool? busy,
    String? Function()? rawToml,
    bool? rawTomlModified,
    List<AutomationRunSummary>? externalRuns,
    Set<String>? hiddenRunKeys,
    String? Function()? planError,
    int? logDropped,
    int? discoveryFailures,
  }) => AutomationUiState(
    plan: plan != null ? plan() : this.plan,
    profilePath: profilePath ?? this.profilePath,
    run: run ?? this.run,
    log: log ?? this.log,
    busy: busy ?? this.busy,
    rawToml: rawToml != null ? rawToml() : this.rawToml,
    rawTomlModified: rawTomlModified ?? this.rawTomlModified,
    externalRuns: externalRuns ?? this.externalRuns,
    hiddenRunKeys: hiddenRunKeys ?? this.hiddenRunKeys,
    planError: planError != null ? planError() : this.planError,
    logDropped: logDropped ?? this.logDropped,
    discoveryFailures: discoveryFailures ?? this.discoveryFailures,
  );
}

/// Drives quickprovision runs: profile → TOML file → process → folded
/// [AutomationRun], mirrored into the activity centre as one
/// [OperationKind.automation] operation.
