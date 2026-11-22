import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/vm_lock.dart';

void main() {
  group('VmLock', () {
    test('keyFor namespaces per VM', () {
      expect(VmLock.keyFor('a'), 'vmlock.a');
      expect(VmLock.keyFor('a'), isNot(VmLock.keyFor('b')));
    });

    test('isLocked only for non-empty stored hashes', () {
      expect(VmLock.isLocked(null), isFalse);
      expect(VmLock.isLocked(''), isFalse);
      expect(VmLock.isLocked(42), isFalse);
      expect(VmLock.isLocked(VmLock.hash('1234')), isTrue);
    });

    test('verify accepts the right PIN and rejects others', () {
      final stored = VmLock.hash('4321');
      expect(VmLock.verify('4321', stored), isTrue);
      expect(VmLock.verify('1234', stored), isFalse);
      expect(VmLock.verify('4321', null), isFalse);
      expect(VmLock.verify('4321', ''), isFalse);
    });

    test('hash is stable and PIN-namespaced', () {
      expect(VmLock.hash('1234'), VmLock.hash('1234'));
      expect(VmLock.hash('1234'), isNot(VmLock.hash('12345')));
    });

    test('validate requires at least 4 characters', () {
      expect(VmLock.validate(null), 'min4');
      expect(VmLock.validate(''), 'min4');
      expect(VmLock.validate('abc'), 'min4');
      expect(VmLock.validate('abcd'), isNull);
    });
  });
}
