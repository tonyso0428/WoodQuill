import 'package:flutter/material.dart';

class ColorUtils {
  /// Parses "#RRGGBB" or "RRGGBB" into a Flutter [Color].
  static Color fromHex(String? hex, {Color fallback = const Color(0xFF94A8BA)}) {
    if (hex == null || hex.trim().isEmpty) return fallback;
    var cleaned = hex.trim().replaceFirst('#', '');
    if (cleaned.length == 6) {
      cleaned = 'FF$cleaned';
    }
    final parsed = int.tryParse(cleaned, radix: 16);
    if (parsed == null) return fallback;
    return Color(parsed);
  }

  /// Returns uppercase "#RRGGBB" string (without alpha).
  static String toHex(Color color) {
    final r = (color.r * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final g = (color.g * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    final b = (color.b * 255).round().clamp(0, 255).toRadixString(16).padLeft(2, '0');
    return '#${(r + g + b).toUpperCase()}';
  }

  /// Returns 6-char RGB hex without leading '#' for OpenXML (`<w:color w:val="..."/>`).
  static String toOoxmlHex(String hex) {
    final cleaned = hex.trim().replaceFirst('#', '').toUpperCase();
    if (cleaned.length == 8) return cleaned.substring(2);
    if (cleaned.length == 6) return cleaned;
    return '2F2A26';
  }

  /// Picks a cozy readable title color (espresso dark ink or warm cream white)
  /// automatically based on background luminance.
  static Color autoReadableTextColor(Color background) {
    return background.computeLuminance() > 0.48
        ? const Color(0xFF2F2A26)
        : const Color(0xFFFAF6F0);
  }
}
