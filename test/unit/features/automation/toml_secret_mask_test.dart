import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/automation/presentation/automation_page.dart';

void main() {
  group('maskTomlSecretLine', () {
    test('masks double-quoted secret assignments', () {
      expect(
        maskTomlSecretLine('password = "hunter2"'),
        'password = "«redacted»"',
      );
      expect(
        maskTomlSecretLine('  api_key   =   "abc123"  '),
        '  api_key = "«redacted»"  ',
      );
    });

    test('masks TOML literal strings (single quotes)', () {
      // `password = 'hunter2'` is valid TOML — literal strings are the
      // idiomatic way to write secrets since they need no escaping.
      // The mask must not leak them into the diff/clipboard.
      expect(
        maskTomlSecretLine("password = 'hunter2'"),
        'password = "«redacted»"',
      );
      expect(
        maskTomlSecretLine("client_secret='s3cr3t'"),
        'client_secret = "«redacted»"',
      );
    });

    test('escaped quotes inside basic strings do not leak', () {
      // `"sec\"ret"` — a naive [^"]* stops at the escaped quote and
      // leaves the tail of the secret visible.
      final masked = maskTomlSecretLine(r'password = "sec\"ret"');
      expect(masked, 'password = "«redacted»"');
      expect(masked.contains('ret'), isFalse);
    });

    test('non-secret lines and env-var refs pass through', () {
      expect(
        maskTomlSecretLine('description = "a plain string"'),
        'description = "a plain string"',
      );
      // password_env_var holds a NAME, not a secret — must stay
      // visible or the diff loses information.
      expect(
        maskTomlSecretLine('password_env_var = "QUICKGUI_VM_PASS"'),
        'password_env_var = "QUICKGUI_VM_PASS"',
      );
      expect(maskTomlSecretLine(''), '');
    });
  });
}
