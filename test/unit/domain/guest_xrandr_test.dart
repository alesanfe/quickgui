import 'package:flutter_test/flutter_test.dart';
import 'package:quickgui/features/machines/domain/guest_xrandr.dart';

void main() {
  test('parseXrandrOutputs parses connected outputs with geometry', () {
    final outs = parseXrandrOutputs(
      'Screen 0: minimum 320 x 200, current 2944 x 1080, maximum 8192 x 8192\n'
      'Virtual-1 connected primary 1920x1080+0+0 (normal left inverted right x axis y axis) 0mm x 0mm\n'
      'Virtual-2 connected 1024x768+1920+0 (normal left inverted right x axis y axis) 0mm x 0mm\n'
      'Virtual-3 disconnected (normal left inverted right x axis y axis)\n',
    )!;
    expect(outs.length, 2);
    expect(outs[0].name, 'Virtual-1');
    expect(outs[0].primary, isTrue);
    expect(outs[0].width, 1920);
    expect(outs[0].height, 1080);
    expect(outs[0].x, 0);
    expect(outs[1].name, 'Virtual-2');
    expect(outs[1].primary, isFalse);
    expect(outs[1].x, 1920);
  });

  test('parseXrandrOutputs returns null without connected outputs', () {
    expect(parseXrandrOutputs('xrandr: Failed to get size of gamma'), isNull);
    expect(parseXrandrOutputs(''), isNull);
    expect(parseXrandrOutputs('Virtual-1 disconnected (normal)\n'), isNull);
  });
}
