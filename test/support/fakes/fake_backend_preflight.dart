import 'package:quickgui/features/diagnostics/application/ports/backend_preflight.dart';
import 'package:quickgui/features/diagnostics/domain/backend_preflight.dart';

/// Fake [BackendPreflightProbe] returning a configurable result.
class FakeBackendPreflightProbe implements BackendPreflightProbe {
  FakeBackendPreflightProbe([this.result]);

  BackendPreflight? result;
  int calls = 0;

  @override
  Future<BackendPreflight> run() async {
    calls++;
    return result ??
        const BackendPreflight([
          PreflightItem(
            id: 'backend',
            title: 'quickemu / quickget',
            status: PreflightStatus.ok,
            severity: PreflightSeverity.required,
          ),
        ]);
  }

  /// A preflight with a missing required backend + a degraded tool.
  static BackendPreflight missingBackend() => const BackendPreflight([
    PreflightItem(
      id: 'backend',
      title: 'quickemu / quickget',
      status: PreflightStatus.missing,
      severity: PreflightSeverity.required,
      remediation: [
        RemediationStep.command(
          'Install quickemu',
          'sudo apt install quickemu',
        ),
        RemediationStep.url('Install guide', 'https://example.com/install'),
        RemediationStep.note(
          'Add Homebrew to PATH',
          'Ensure /opt/homebrew/bin is on PATH.',
        ),
      ],
    ),
    PreflightItem(
      id: 'kvm',
      title: 'KVM',
      status: PreflightStatus.missing,
      severity: PreflightSeverity.recommended,
      remediation: [
        RemediationStep.note(
          'Enable hardware virtualization',
          'Enable VT-x in BIOS.',
        ),
      ],
    ),
  ]);
}
