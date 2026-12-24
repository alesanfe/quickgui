import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/activity/domain/failure_origin.dart';

void main() {
  group('classifyFailureOrigin', () {
    test('null and empty codes are unknown, never guessed', () {
      expect(classifyFailureOrigin(null), FailureOrigin.unknown);
      expect(classifyFailureOrigin(''), FailureOrigin.unknown);
      expect(classifyFailureOrigin('xyzzy'), FailureOrigin.unknown);
    });

    test('download family maps to precise origins', () {
      expect(
        classifyFailureOrigin('DOWNLOAD_HTTP_404'),
        FailureOrigin.upstream,
      );
      expect(
        classifyFailureOrigin('DOWNLOAD_HTTP_500'),
        FailureOrigin.upstream,
      );
      expect(
        classifyFailureOrigin('DOWNLOAD_CHECKSUM_MISMATCH'),
        FailureOrigin.checksum,
      );
      expect(
        classifyFailureOrigin('DOWNLOAD_NO_SPACE'),
        FailureOrigin.resourceExhaustion,
      );
      expect(
        classifyFailureOrigin('DOWNLOAD_PERMISSION'),
        FailureOrigin.permission,
      );
      expect(classifyFailureOrigin('DOWNLOAD_NETWORK'), FailureOrigin.network);
      expect(classifyFailureOrigin('DOWNLOAD_USAGE'), FailureOrigin.validation);
      expect(
        classifyFailureOrigin('DOWNLOAD_URL_UNRESOLVED'),
        FailureOrigin.upstream,
      );
    });

    test('backend envelope codes map by meaning', () {
      expect(
        classifyFailureOrigin('vm.start_blocked'),
        FailureOrigin.validation,
      );
      expect(classifyFailureOrigin('vm.guest_timeout'), FailureOrigin.timeout);
      expect(
        classifyFailureOrigin('port_conflict'),
        FailureOrigin.portConflict,
      );
    });

    test('cancelled is its own bucket regardless of casing', () {
      expect(classifyFailureOrigin('user_cancelled'), FailureOrigin.cancelled);
      expect(classifyFailureOrigin('CANCELLED'), FailureOrigin.cancelled);
    });

    test('unmatched vm-prefixed codes fall to backend, not unknown', () {
      expect(
        classifyFailureOrigin('vm.migrate_refused'),
        FailureOrigin.backend,
      );
    });

    test('timeout wins over other markers — it is the actionable fact', () {
      expect(
        classifyFailureOrigin('guest_boot_timeout'),
        FailureOrigin.timeout,
      );
    });
  });
}
