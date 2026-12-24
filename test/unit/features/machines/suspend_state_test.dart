import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/suspend_state.dart';

void main() {
  group('classifySuspendImage', () {
    test('absent when no image exists', () {
      expect(
        classifySuspendImage(
          imageExists: false,
          imageBytes: null,
          metaParseable: false,
        ),
        SuspendImageState.absent,
      );
    });

    test('valid when image has content and the completion sidecar parses', () {
      expect(
        classifySuspendImage(
          imageExists: true,
          imageBytes: 4096,
          metaParseable: true,
        ),
        SuspendImageState.valid,
      );
    });

    test('corrupt when the sidecar never landed — interrupted migrate', () {
      expect(
        classifySuspendImage(
          imageExists: true,
          imageBytes: 4096,
          metaParseable: false,
        ),
        SuspendImageState.corrupt,
      );
    });

    test('corrupt when the image is zero-length even with a sidecar', () {
      expect(
        classifySuspendImage(
          imageExists: true,
          imageBytes: 0,
          metaParseable: true,
        ),
        SuspendImageState.corrupt,
      );
    });

    test('probe failure is not condemnation — the sidecar decides', () {
      expect(
        classifySuspendImage(
          imageExists: true,
          imageBytes: null,
          metaParseable: true,
        ),
        SuspendImageState.valid,
      );
      expect(
        classifySuspendImage(
          imageExists: true,
          imageBytes: null,
          metaParseable: false,
        ),
        SuspendImageState.corrupt,
      );
    });
  });

  group('suspendMetaParseable', () {
    test('accepts a flat JSON object', () {
      expect(
        suspendMetaParseable('{"guest_os":"linux","arch":"x86_64"}'),
        isTrue,
      );
    });

    test('accepts surrounding whitespace', () {
      expect(suspendMetaParseable('  {"a":1}\n'), isTrue);
    });

    test('rejects a truncated write', () {
      expect(suspendMetaParseable('{"guest_os":"lin'), isFalse);
    });

    test('rejects empty and non-object content', () {
      expect(suspendMetaParseable(''), isFalse);
      expect(suspendMetaParseable('not json'), isFalse);
    });
  });
}
