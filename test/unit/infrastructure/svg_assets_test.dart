// BUG-002: flutter_svg silently drops SVG elements it cannot render
// (the runtime only prints "unhandled element <filter/>; Picture key:
// Svg loader"). The FreeBSD icon shipped three <filter> blur defs and
// every capture logged the warning. This guard compiles every bundled
// icon through the same vector_graphics_compiler pipeline flutter_svg
// uses, with warnings promoted to errors, so an unsupported element
// fails the suite instead of degrading a shipped icon.
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
// Pinned transitively by flutter_svg — the package that compiles these
// assets at runtime; the guard needs its warningsAsErrors parser.
import 'package:vector_graphics_compiler/vector_graphics_compiler.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('every bundled SVG compiles with zero unhandled elements', () async {
    final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
    final svgs =
        manifest.listAssets().where((key) => key.endsWith('.svg')).toList()
          ..sort();
    expect(svgs, isNotEmpty, reason: 'no SVG assets found in manifest');

    final failures = <String>[];
    for (final asset in svgs) {
      final svg = await rootBundle.loadString(asset);
      try {
        parseWithoutOptimizers(svg, key: asset, warningsAsErrors: true);
      } on Object catch (e) {
        failures.add('$asset: $e');
      }
    }
    expect(
      failures,
      isEmpty,
      reason:
          'SVGs contain elements flutter_svg cannot render:\n'
          '${failures.join('\n')}',
    );
  });
}
