import 'package:quickgui/features/diagnostics/domain/backend_preflight.dart';

/// Port for running the backend preflight — implemented in infrastructure,
/// faked in tests. Produces the structured prerequisite report used by the
/// diagnostics page and the portable-artifact startup warning.
abstract class BackendPreflightProbe {
  Future<BackendPreflight> run();
}
