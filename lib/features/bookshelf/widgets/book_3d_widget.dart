import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/utils/cjk_word_counter.dart';
import '../../../core/utils/color_utils.dart';
import '../../../domain/models/entities.dart';
import '../../cover/book_cover_view.dart';

/// Pure Flutter hardware-accelerated 3D physical modern hardcover/paperback book.
/// Renders 5 true 3D faces with mathematically exact back-face culling and Painter's Z-sorting:
/// - Front Cover (preserving user's solid / uploaded / PPT freeform cover)
/// - Left 3D Spine (auto-darkened tone, vertical title, thickness scaled by word count)
/// - Right Layered Cream Paper Pages
/// - Top Layered Cream Paper Pages
/// - Matte Back Cover (with centered synopsis & word count)
class Book3DWidget extends StatelessWidget {
  const Book3DWidget({
    super.key,
    required this.book,
    this.width = 176,
    this.height = 236,
    this.rotationY = 0.24,
    this.rotationX = -0.05,
    this.showContactShadow = true,
  });

  final Book book;
  final double width;
  final double height;
  final double rotationY;
  final double rotationX;
  final bool showContactShadow;

  /// Dynamically computes realistic book spine thickness from word count (18..34 dp).
  static double spineDepthForWordCount(int wordCount) {
    if (wordCount <= 5000) return 18.0;
    if (wordCount >= 250000) return 34.0;
    final ratio = (wordCount - 5000) / 245000.0;
    return 18.0 + ratio * 16.0;
  }

  @override
  Widget build(BuildContext context) {
    final depth = spineDepthForWordCount(book.totalWordCount);
    final hw = width / 2;
    final hh = height / 2;
    final hd = depth / 2;

    final coverColor = ColorUtils.fromHex(book.coverColorHex);
    final spineColor = Color.lerp(coverColor, Colors.black, 0.14)!;
    final backColor = Color.lerp(coverColor, Colors.black, 0.04)!;
    final spineTextColor = ColorUtils.autoReadableTextColor(spineColor);
    final backTextColor = ColorUtils.autoReadableTextColor(backColor);

    // Precompute rotation trig for exact normal & center-Z evaluation
    final cy = math.cos(rotationY);
    final sy = math.sin(rotationY);
    final cx = math.cos(rotationX);
    final sx = math.sin(rotationX);

    // Transforms a point/normal (x, y, z) by Rx(rotationX) * Ry(rotationY)
    // In Flutter screen space (x right, y down, z INTO screen), viewer is at -z.
    double transformedZ(double x, double y, double z) {
      // First Ry(rotationY): x1 = x*cy + z*sy, y1 = y, z1 = -x*sy + z*cy
      final z1 = -x * sy + z * cy;
      // Then Rx(rotationX): z2 = y1*sx + z1*cx
      return y * sx + z1 * cx;
    }

    Matrix4 buildFaceMatrix(Matrix4 localTransform) {
      final m = Matrix4.identity()
        ..setEntry(3, 2, 0.00145)
        ..rotateX(rotationX)
        ..rotateY(rotationY);
      m.multiply(localTransform);
      return m;
    }

    // Helper to build a visible face descriptor with exact back-face culling (nz < 0)
    final faces = <({double centerZ, Widget widget})>[];

    void addFaceIfVisible({
      required double nx,
      required double ny,
      required double nz,
      required double cxPos,
      required double cyPos,
      required double czPos,
      required double faceW,
      required double faceH,
      required Matrix4 localTransform,
      required Widget child,
    }) {
      final rotNz = transformedZ(nx, ny, nz);
      if (rotNz >= -0.02) return; // Back-face culled

      // Subtle Lambert shading: faces angled away from viewer gently darken
      final shadeAlpha = ((1.0 - (-rotNz).clamp(0.0, 1.0)) * 0.24).clamp(0.0, 0.24);
      final centerZ = transformedZ(cxPos, cyPos, czPos);

      faces.add((
        centerZ: centerZ,
        widget: Positioned.fill(
          child: Center(
            child: Transform(
              alignment: Alignment.center,
              transform: buildFaceMatrix(localTransform),
              child: SizedBox(
                width: faceW,
                height: faceH,
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    child,
                    if (shadeAlpha > 0.01)
                      IgnorePointer(
                        child: ColoredBox(
                          color: Colors.black.withValues(alpha: shadeAlpha),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ));
    }

    // 1. Front Cover (z = -hd, normal = (0, 0, -1))
    addFaceIfVisible(
      nx: 0,
      ny: 0,
      nz: -1,
      cxPos: 0,
      cyPos: 0,
      czPos: -hd,
      faceW: width,
      faceH: height,
      localTransform: Matrix4.translationValues(0, 0, -hd),
      child: BookCoverView(
        book: book,
        borderRadius: 6,
        elevation: 0,
      ),
    );

    // 2. Back Cover (z = +hd, normal = (0, 0, +1))
    addFaceIfVisible(
      nx: 0,
      ny: 0,
      nz: 1,
      cxPos: 0,
      cyPos: 0,
      czPos: hd,
      faceW: width,
      faceH: height,
      localTransform: Matrix4.translationValues(0, 0, hd)..rotateY(math.pi),
      child: Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: backColor,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              book.title,
              textAlign: TextAlign.center,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: backTextColor,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            if (book.synopsis.trim().isNotEmpty)
              Text(
                book.synopsis.trim(),
                textAlign: TextAlign.center,
                maxLines: 6,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: backTextColor.withValues(alpha: 0.8),
                  fontSize: 11.5,
                  height: 1.55,
                ),
              )
            else
              Text(
                book.authorName.trim().isEmpty
                    ? 'WoodQuill'
                    : book.authorName.trim(),
                style: TextStyle(
                  color: backTextColor.withValues(alpha: 0.65),
                  fontSize: 11.5,
                ),
              ),
            const Spacer(),
            Text(
              CjkWordCounter.formatCompact(book.totalWordCount),
              style: TextStyle(
                color: backTextColor.withValues(alpha: 0.68),
                fontSize: 10.5,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
      ),
    );

    // 3. Left Spine (x = -hw, normal = (-1, 0, 0))
    addFaceIfVisible(
      nx: -1,
      ny: 0,
      nz: 0,
      cxPos: -hw,
      cyPos: 0,
      czPos: 0,
      faceW: depth,
      faceH: height,
      localTransform: Matrix4.translationValues(-hw, 0, 0)..rotateY(math.pi / 2),
      child: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              Color.lerp(spineColor, Colors.black, 0.12)!,
              spineColor,
              Color.lerp(spineColor, Colors.white, 0.08)!,
              spineColor,
            ],
            stops: const [0.0, 0.25, 0.55, 1.0],
          ),
          borderRadius: const BorderRadius.horizontal(
            left: Radius.circular(3),
            right: Radius.circular(3),
          ),
        ),
        padding: const EdgeInsets.symmetric(vertical: 16, horizontal: 2),
        child: Center(
          child: RotatedBox(
            quarterTurns: 1,
            child: Text(
              book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: spineTextColor.withValues(alpha: 0.9),
                fontSize: (depth * 0.44).clamp(9.0, 12.5),
                fontWeight: FontWeight.w600,
                letterSpacing: 1.2,
              ),
            ),
          ),
        ),
      ),
    );

    // 4. Right Layered Paper Page Block (x = +hw, normal = (+1, 0, 0))
    addFaceIfVisible(
      nx: 1,
      ny: 0,
      nz: 0,
      cxPos: hw,
      cyPos: 0,
      czPos: 0,
      faceW: depth - 2,
      faceH: height - 6,
      localTransform: Matrix4.translationValues(hw - 1, 0, 0)
        ..rotateY(-math.pi / 2),
      child: CustomPaint(
        painter: _PaperPagesEdgePainter(verticalLines: true),
      ),
    );

    // 5. Top Layered Paper Page Block (y = -hh, normal = (0, -1, 0))
    addFaceIfVisible(
      nx: 0,
      ny: -1,
      nz: 0,
      cxPos: 0,
      cyPos: -hh,
      czPos: 0,
      faceW: width - 4,
      faceH: depth - 2,
      localTransform: Matrix4.translationValues(0, -hh + 1, 0)
        ..rotateX(-math.pi / 2),
      child: CustomPaint(
        painter: _PaperPagesEdgePainter(verticalLines: false),
      ),
    );

    // Painter's Algorithm: draw farthest (largest centerZ) faces first, closest last
    faces.sort((a, b) => b.centerZ.compareTo(a.centerZ));

    final shadowShiftX = math.sin(rotationY) * 14;

    return SizedBox(
      width: width + depth + 24,
      height: height + 34,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          if (showContactShadow)
            Positioned(
              bottom: 6,
              child: Transform.translate(
                offset: Offset(shadowShiftX, 0),
                child: Container(
                  width: width * 0.92,
                  height: 18,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(40),
                    boxShadow: [
                      BoxShadow(
                        color: const Color(0xFF4A3828).withValues(alpha: 0.28),
                        blurRadius: 16,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ...faces.map((f) => f.widget),
        ],
      ),
    );
  }
}

class _PaperPagesEdgePainter extends CustomPainter {
  _PaperPagesEdgePainter({required this.verticalLines});

  final bool verticalLines;

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = const Color(0xFFF3EBDC);
    canvas.drawRect(Offset.zero & size, bg);

    // Subtle recessed inner page shadow
    final borderShadow = Paint()
      ..color = const Color(0xFFCBBBA2).withValues(alpha: 0.55)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    canvas.drawRect(Offset.zero & size, borderShadow);

    // Fine layered paper leaf lines
    final linePaint = Paint()
      ..color = const Color(0xFFB5A287).withValues(alpha: 0.35)
      ..strokeWidth = 0.65;

    if (verticalLines) {
      const step = 2.4;
      for (double x = 2.0; x < size.width - 1.5; x += step) {
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), linePaint);
      }
    } else {
      const step = 2.4;
      for (double y = 2.0; y < size.height - 1.5; y += step) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), linePaint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _PaperPagesEdgePainter oldDelegate) =>
      oldDelegate.verticalLines != verticalLines;
}
