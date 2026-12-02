import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/backend_envelopes.dart';

void main() {
  group('VfioDevice.groupPeers', () {
    test('returns peer ids from a list payload', () {
      const d = VfioDevice({
        'id': '0000:04:00.0',
        'groupPeers': ['0000:04:00.1', '0000:04:00.2'],
      });
      expect(d.groupPeers, ['0000:04:00.1', '0000:04:00.2']);
    });

    test('degrades to empty on missing or null payload', () {
      expect(const VfioDevice({}).groupPeers, isEmpty);
      expect(const VfioDevice({'groupPeers': null}).groupPeers, isEmpty);
    });

    test('degrades to empty on wrong-typed payloads', () {
      // Envelope contract: wrong-typed values degrade to null/empty
      // rather than throwing TypeError at access time — a corrupt
      // vfio-scan payload must not crash the diagnostics view.
      expect(const VfioDevice({'groupPeers': 'eth0'}).groupPeers, isEmpty);
      expect(const VfioDevice({'groupPeers': 42}).groupPeers, isEmpty);
      expect(
        const VfioDevice({
          'groupPeers': {'a': 1},
        }).groupPeers,
        isEmpty,
      );
    });
  });
}
