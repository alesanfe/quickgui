import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/usb_device_classify.dart';

void main() {
  group('looksLikeWebcam', () {
    test('detects camera-like labels', () {
      for (final label in [
        'HD Pro Webcam C920',
        'Integrated Camera',
        'FaceTime HD Camera',
        'USB 2.0 UVC Camera',
        'BRIO Ultra HD Webcam',
      ]) {
        expect(looksLikeWebcam(label), isTrue, reason: label);
      }
    });

    test('rejects non-camera devices', () {
      for (final label in [
        'USB Flash Drive',
        'USB2.0-CRW',
        'Wireless Mouse',
        'RTL8111 Ethernet',
      ]) {
        expect(looksLikeWebcam(label), isFalse, reason: label);
      }
    });
  });

  group('webcamsFirst', () {
    test('orders webcam-like devices first, preserving order', () {
      final devices = [
        'USB Flash Drive',
        'Integrated Camera',
        'Wireless Mouse',
        'HD Pro Webcam',
      ];
      expect(webcamsFirst(devices, (d) => d), [
        'Integrated Camera',
        'HD Pro Webcam',
        'USB Flash Drive',
        'Wireless Mouse',
      ]);
    });
  });
}
