import 'dart:io';
import 'package:flutter/material.dart';
import '../../core/utils/color_utils.dart';
import '../../domain/models/entities.dart';

/// Renders a 3:4 modern rounded book cover.
/// Supports:
/// 1) Fast cached PNG snapshot on the bookshelf when available.
/// 2) Live 3-layer stack: Solid Color / Full Cover Image -> PPT Multi-Image Layers -> Clean Title.
class BookCoverView extends StatelessWidget {
  const BookCoverView({
    super.key,
    required this.book,
    this.forceLiveRender = false,
    this.borderRadius = 11,
    this.elevation = 6,
  });

  final Book book;
  final bool forceLiveRender;
  final double borderRadius;
  final double elevation;

  @override
  Widget build(BuildContext context) {
    final snapshotPath = book.coverSnapshotPath;
    final hasSnapshot = !forceLiveRender &&
        snapshotPath != null &&
        snapshotPath.isNotEmpty &&
        File(snapshotPath).existsSync();

    return AspectRatio(
      aspectRatio: 3 / 4,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(borderRadius),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF4A3828).withValues(alpha: 0.16),
              blurRadius: elevation * 1.8,
              offset: Offset(0, elevation * 0.7),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(borderRadius),
          child: hasSnapshot
              ? Image.file(
                  File(snapshotPath),
                  fit: BoxFit.cover,
                  key: ValueKey('${book.id}_${book.updatedAt.millisecondsSinceEpoch}'),
                )
              : _LiveBookCoverStack(book: book),
        ),
      ),
    );
  }
}

class _LiveBookCoverStack extends StatelessWidget {
  const _LiveBookCoverStack({required this.book});

  final Book book;

  @override
  Widget build(BuildContext context) {
    final bgColor = ColorUtils.fromHex(book.coverColorHex);
    final titleColor = ColorUtils.fromHex(
      book.coverTitleColorHex,
      fallback: ColorUtils.autoReadableTextColor(bgColor),
    );
    final fullCoverPath = book.fullCoverImagePath;
    final hasFullCover = fullCoverPath != null &&
        fullCoverPath.isNotEmpty &&
        File(fullCoverPath).existsSync();

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final baseLayerSize = w * 0.44;
        final sortedLayers = List<CoverLayer>.from(book.coverLayers)
          ..sort((a, b) => a.zIndex.compareTo(b.zIndex));

        return Stack(
          fit: StackFit.expand,
          children: [
            // Layer 1: Pure solid color OR full uploaded cover image
            if (hasFullCover)
              Image.file(File(fullCoverPath), fit: BoxFit.cover)
            else
              Container(
                decoration: BoxDecoration(
                  color: bgColor,
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      Color.lerp(bgColor, Colors.white, 0.06)!,
                      bgColor,
                      Color.lerp(bgColor, Colors.black, 0.05)!,
                    ],
                  ),
                ),
              ),

            // Layer 2: PPT-style freeform sticker/image layers
            for (final layer in sortedLayers)
              if (File(layer.imagePath).existsSync())
                Positioned(
                  left: layer.normX * w - (baseLayerSize * layer.scale) / 2,
                  top: layer.normY * h - (baseLayerSize * layer.scale) / 2,
                  width: baseLayerSize * layer.scale,
                  height: baseLayerSize * layer.scale,
                  child: Transform.rotate(
                    angle: layer.rotationRad,
                    child: Image.file(
                      File(layer.imagePath),
                      fit: BoxFit.contain,
                    ),
                  ),
                ),

            // Subtle tactile notebook spine crease on the left edge
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: w * 0.065,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.black.withValues(alpha: 0.14),
                        Colors.white.withValues(alpha: 0.10),
                        Colors.black.withValues(alpha: 0.06),
                        Colors.transparent,
                      ],
                      stops: const [0.0, 0.45, 0.72, 1.0],
                    ),
                  ),
                ),
              ),
            ),

            // Layer 3: Clean minimalist horizontal title & optional pen name
            if (book.showTitleOnCover)
              Padding(
                padding: EdgeInsets.fromLTRB(w * 0.12, h * 0.12, w * 0.09, h * 0.10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: titleColor,
                        fontSize: (w * 0.125).clamp(11.0, 26.0),
                        fontWeight: FontWeight.w700,
                        height: 1.32,
                        letterSpacing: 0.4,
                        shadows: hasFullCover
                            ? [
                                Shadow(
                                  color: Colors.black.withValues(alpha: 0.35),
                                  blurRadius: 6,
                                  offset: const Offset(0, 1),
                                ),
                              ]
                            : null,
                      ),
                    ),
                    const Spacer(),
                    if (book.authorName.trim().isNotEmpty)
                      Text(
                        book.authorName.trim(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: titleColor.withValues(alpha: 0.78),
                          fontSize: (w * 0.068).clamp(8.5, 14.0),
                          fontWeight: FontWeight.w500,
                          letterSpacing: 0.5,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        );
      },
    );
  }
}
