import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:quickgui/features/catalog/infrastructure/os_icon_assets.dart';

/// OS identity mark for list rows and cards: the bundled SVG when
/// [resolveOsIconAsset] matches, otherwise a deterministic letter
/// avatar so every one of the ~400 catalogue entries carries its own
/// colour+initial instead of repeating a generic monitor icon.
class OsIcon extends StatelessWidget {
  const OsIcon({
    required this.code,
    required this.icons,
    this.size = 32,
    super.key,
  });

  /// OS code or VM name — the resolver strips `-` variants.
  final String code;
  final Map<String, String> icons;
  final double size;

  @override
  Widget build(BuildContext context) {
    final asset = resolveOsIconAsset(icons, code);
    if (asset != null) {
      // Decorative — the row's name text already announces the OS.
      return SvgPicture.asset(
        asset,
        width: size,
        height: size,
        excludeFromSemantics: true,
      );
    }
    final letter =
        RegExp('[A-Za-z0-9]').firstMatch(code)?.group(0)?.toUpperCase() ?? '?';
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: _colorFor(code),
      child: Text(
        letter,
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.45,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }

  /// Stable hue from the code — String.hashCode is not guaranteed
  /// stable across runs, so the colour must not derive from it.
  static Color _colorFor(String code) {
    var hash = 0;
    for (final unit in code.codeUnits) {
      hash = (hash * 31 + unit) & 0x3FFFFFFF;
    }
    return HSLColor.fromAHSL(1, (hash % 360).toDouble(), 0.55, 0.48).toColor();
  }
}
