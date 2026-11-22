/// Heuristics for identifying webcam-like devices in `lsusb` output —
/// lsusb gives vendor:product plus a human label but not the USB class,
/// so camera detection is label-based (DISP-08).
library;

final _webcamLabel = RegExp(
  r'camera|webcam|facetime|integrated\s*cam|\buvc\b',
  caseSensitive: false,
);

bool looksLikeWebcam(String label) => _webcamLabel.hasMatch(label);

/// Orders host USB devices with webcam-like ones first so the picker
/// surfaces likely cameras on top; relative order is preserved.
List<T> webcamsFirst<T>(List<T> devices, String Function(T) labelOf) {
  final cams = <T>[];
  final rest = <T>[];
  for (final d in devices) {
    (looksLikeWebcam(labelOf(d)) ? cams : rest).add(d);
  }
  return [...cams, ...rest];
}
