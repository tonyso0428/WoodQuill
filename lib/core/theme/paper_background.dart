import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'wood_tokens.dart';

/// Renders a warm tactile oat-cream or lamp-charcoal paper background
/// with ultra-subtle deterministic procedural paper grain (no jarring tiling).
class PaperBackground extends StatelessWidget {
  const PaperBackground({
    super.key,
    required this.skin,
    required this.child,
  });

  final PaperSkin skin;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final baseColor = WoodTokens.backgroundFor(skin);
    final isDark = skin == PaperSkin.night;

    return ColoredBox(
      color: baseColor,
      child: Stack(
        fit: StackFit.expand,
        children: [
          IgnorePointer(
            child: CustomPaint(
              painter: _PaperFiberPainter(isDark: isDark),
            ),
          ),
          child,
        ],
      ),
    );
  }
}

class _PaperFiberPainter extends CustomPainter {
  _PaperFiberPainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final rng = math.Random(20260428);
    final dotPaint = Paint()
      ..color = isDark
          ? const Color(0xFFFFFFFF).withValues(alpha: 0.022)
          : const Color(0xFF8B6F52).withValues(alpha: 0.032)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.fill;

    // Gentle organic paper speckles
    final areaCount = ((size.width * size.height) / 1800).clamp(120, 420).toInt();
    for (var i = 0; i < areaCount; i++) {
      final dx = rng.nextDouble() * size.width;
      final dy = rng.nextDouble() * size.height;
      final r = 0.55 + rng.nextDouble() * 0.85;
      canvas.drawCircle(Offset(dx, dy), r, dotPaint);
    }

    // Ultra-light warm organic paper fibers
    final fiberPaint = Paint()
      ..color = isDark
          ? const Color(0xFFD8C9B6).withValues(alpha: 0.018)
          : const Color(0xFF9C7A5B).withValues(alpha: 0.024)
      ..strokeWidth = 0.7
      ..style = PaintingStyle.stroke;

    for (var i = 0; i < 36; i++) {
      final x = rng.nextDouble() * size.width;
      final y = rng.nextDouble() * size.height;
      final len = 8.0 + rng.nextDouble() * 18.0;
      final angle = rng.nextDouble() * math.pi;
      canvas.drawLine(
        Offset(x, y),
        Offset(x + math.cos(angle) * len, y + math.sin(angle) * len),
        fiberPaint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _PaperFiberPainter oldDelegate) {
    return oldDelegate.isDark != isDark;
  }
}

/// Clean modern Scandinavian pale birch wood bookshelf plank.
class BirchWoodShelfLedge extends StatelessWidget {
  const BirchWoodShelfLedge({
    super.key,
    required this.isDark,
  });

  final bool isDark;

  @override
  Widget build(BuildContext context) {
    final topColor = isDark ? const Color(0xFF6B5646) : const Color(0xFFE5CEB0);
    final midColor = isDark ? WoodTokens.cozyNightShelf : WoodTokens.woodBirchLight;
    final frontEdge = isDark ? WoodTokens.cozyNightShelfEdge : WoodTokens.woodBirchEdge;

    return Container(
      height: 15,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          stops: const [0.0, 0.45, 0.72, 1.0],
          colors: [
            topColor,
            midColor,
            frontEdge,
            frontEdge.withValues(alpha: 0.92),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: (isDark ? Colors.black : const Color(0xFF6E543B))
                .withValues(alpha: isDark ? 0.35 : 0.16),
            blurRadius: 10,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: CustomPaint(
          painter: _BirchGrainLinePainter(isDark: isDark),
          size: const Size(double.infinity, 15),
        ),
      ),
    );
  }
}

class _BirchGrainLinePainter extends CustomPainter {
  _BirchGrainLinePainter({required this.isDark});

  final bool isDark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (isDark ? Colors.black : const Color(0xFF8C6A48))
          .withValues(alpha: 0.08)
      ..strokeWidth = 0.8;

    for (final yRatio in [0.28, 0.55, 0.82]) {
      final y = size.height * yRatio;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BirchGrainLinePainter oldDelegate) =>
      oldDelegate.isDark != isDark;
}
