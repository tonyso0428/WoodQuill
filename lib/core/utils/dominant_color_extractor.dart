import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'color_utils.dart';

/// Zero-dependency dominant color extractor for uploaded book covers and
/// rendered PPT cover snapshots. Quantizes sampled pixels into a compact 3D RGB
/// histogram so spine & back covers automatically harmonize with any cover image
/// (e.g. a dark/black illustration yields a matching deep charcoal spine & back).
class DominantColorExtractor {
  /// Extracts a dominant `#RRGGBB` hex color from a local image file.
  /// Returns `null` if the file cannot be read or decoded.
  static Future<String?> extractHexFromFile(String filePath) async {
    try {
      final file = File(filePath);
      if (!await file.exists()) return null;
      final bytes = await file.readAsBytes();
      return await extractHexFromImageBytes(bytes);
    } catch (_) {
      return null;
    }
  }

  /// Decodes PNG/JPEG/WebP bytes via Flutter's engine codec at a tiny thumbnail
  /// resolution (48px wide) for instant, low-memory dominant color extraction.
  static Future<String?> extractHexFromImageBytes(Uint8List encodedBytes) async {
    if (encodedBytes.isEmpty) return null;
    ui.Codec? codec;
    ui.FrameInfo? frame;
    try {
      codec = await ui.instantiateImageCodec(
        encodedBytes,
        targetWidth: 48,
      );
      frame = await codec.getNextFrame();
      final img = frame.image;
      final byteData = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      if (byteData == null) return null;
      final color = extractDominantColorFromRgba(
        byteData.buffer.asUint8List(),
        img.width,
        img.height,
      );
      img.dispose();
      return color != null ? ColorUtils.toHex(color) : null;
    } catch (_) {
      return null;
    } finally {
      codec?.dispose();
    }
  }

  /// Pure-Dart dominant color quantization from raw RGBA8888 pixels.
  /// Uses 4-bit per channel quantization (4096 buckets) weighted slightly toward
  /// left-edge & overall cover area so the spine junction looks seamless.
  static Color? extractDominantColorFromRgba(
    Uint8List rgba,
    int width,
    int height,
  ) {
    if (rgba.length < 4 || width <= 0 || height <= 0) return null;

    final bucketWeight = <int, double>{};
    final bucketR = <int, double>{};
    final bucketG = <int, double>{};
    final bucketB = <int, double>{};

    final totalPixels = width * height;
    final stride = totalPixels > 2500 ? (totalPixels ~/ 2000).clamp(1, 8) : 1;

    for (var px = 0; px < totalPixels; px += stride) {
      final offset = px * 4;
      if (offset + 3 >= rgba.length) break;
      final a = rgba[offset + 3];
      if (a < 128) continue;

      final r = rgba[offset];
      final g = rgba[offset + 1];
      final b = rgba[offset + 2];

      // Quantize to 16 levels per channel (0..15)
      final qr = r >> 4;
      final qg = g >> 4;
      final qb = b >> 4;
      final key = (qr << 8) | (qg << 4) | qb;

      // Weight outer cover border & left spine hinge much higher than central artwork
      // so dark/framed illustrations (e.g. black jacket with pastel center character)
      // seamlessly match the spine & back cover tone.
      final x = px % width;
      final y = px ~/ width;
      final isLeftSpineEdge = x < (width * 0.16);
      final isOuterBorder = y < (height * 0.14) ||
          y >= (height * 0.86) ||
          x >= (width * 0.88);
      final weight = isLeftSpineEdge
          ? 3.6
          : (isOuterBorder ? 2.4 : 0.65);

      bucketWeight[key] = (bucketWeight[key] ?? 0) + weight;
      bucketR[key] = (bucketR[key] ?? 0) + r * weight;
      bucketG[key] = (bucketG[key] ?? 0) + g * weight;
      bucketB[key] = (bucketB[key] ?? 0) + b * weight;
    }

    if (bucketWeight.isEmpty) return null;

    int bestKey = bucketWeight.keys.first;
    double bestScore = -1;
    for (final entry in bucketWeight.entries) {
      if (entry.value > bestScore) {
        bestScore = entry.value;
        bestKey = entry.key;
      }
    }

    final w = bucketWeight[bestKey]!;
    final avgR = (bucketR[bestKey]! / w).round().clamp(0, 255);
    final avgG = (bucketG[bestKey]! / w).round().clamp(0, 255);
    final avgB = (bucketB[bestKey]! / w).round().clamp(0, 255);
    return Color.fromARGB(255, avgR, avgG, avgB);
  }
}
