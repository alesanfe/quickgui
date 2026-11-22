import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/app/cli_args.dart';

void main() {
  group('handleCliArgs — early exits (REL-001)', () {
    test('--version prints version+build and exits 0', () {
      final r = handleCliArgs(['--version'])!;
      expect(r.exitCode, 0);
      expect(r.stdout, contains('Quickgui 2.0.0'));
      expect(r.stdout, contains('build 1'));
      expect(r.stderr, isEmpty);
    });

    test('-V is the short version alias', () {
      final r = handleCliArgs(['-V'])!;
      expect(r.exitCode, 0);
      expect(r.stdout, startsWith('Quickgui '));
    });

    test('--help prints usage and exits 0', () {
      final r = handleCliArgs(['--help'])!;
      expect(r.exitCode, 0);
      expect(r.stdout, contains('Usage: quickgui'));
      expect(r.stdout, contains('--version'));
      expect(r.stderr, isEmpty);
    });

    test('-h is the short help alias', () {
      expect(handleCliArgs(['-h'])!.exitCode, 0);
    });

    test('help wins over version when both are given', () {
      final r = handleCliArgs(['--version', '--help'])!;
      expect(r.exitCode, 0);
      expect(r.stdout, contains('Usage: quickgui'));
    });

    test('unknown flag exits 2 with usage on stderr', () {
      final r = handleCliArgs(['--bogus'])!;
      expect(r.exitCode, 2);
      expect(r.stderr, contains('unknown argument "--bogus"'));
      expect(r.stderr, contains('Usage: quickgui'));
      expect(r.stdout, isEmpty);
    });

    test('positional argument exits 2 — never launches a window', () {
      // Regression for the hung `quickgui --version` GUI process: any
      // arg the caller didn't ask for must fail loudly, not boot.
      final r = handleCliArgs(['somefile.conf'])!;
      expect(r.exitCode, 2);
      expect(r.stderr, contains('unknown argument "somefile.conf"'));
    });

    test('empty args returns null → GUI bootstrap proceeds', () {
      expect(handleCliArgs(const []), isNull);
      expect(handleCliArgs(const ['--', 'x']), isNotNull);
    });
  });
}
