import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/paper_background.dart';
import '../../../core/theme/wood_tokens.dart';
import '../../../core/utils/cjk_word_counter.dart';
import '../../../domain/models/entities.dart';
import 'book_3d_widget.dart';

/// Interactive 3D Modern Light-Novel Bunko Bookshelf:
/// - Horizontal 3D Coverflow browsing on a Scandinavian pale birch shelf
/// - Toggleable 360-degree free 3D inspection mode with spring bounce-back
///   to admire custom cover, spine, layered cream pages, and back cover synopsis
class Bookshelf3DView extends StatefulWidget {
  const Bookshelf3DView({
    super.key,
    required this.books,
    required this.skin,
    required this.onOpenBook,
    required this.onLongPressBook,
  });

  final List<Book> books;
  final PaperSkin skin;
  final ValueChanged<Book> onOpenBook;
  final ValueChanged<Book> onLongPressBook;

  @override
  State<Bookshelf3DView> createState() => _Bookshelf3DViewState();
}

class _Bookshelf3DViewState extends State<Bookshelf3DView>
    with SingleTickerProviderStateMixin {
  late PageController _pageController;
  late AnimationController _springCtrl;

  double _currentPage = 0.0;
  int _focusedIndex = 0;

  // Interactive 360-degree 3D inspect state
  bool _inspectMode = false;
  double _inspectRotY = 0.24;
  double _inspectRotX = -0.05;
  double _animStartY = 0.24;
  double _animStartX = -0.05;
  double _animTargetY = 0.24;
  double _animTargetX = -0.05;

  @override
  void initState() {
    super.initState();
    _pageController = PageController(viewportFraction: 0.64);
    _pageController.addListener(() {
      if (!mounted) return;
      final p = _pageController.page ?? 0.0;
      setState(() {
        _currentPage = p;
        _focusedIndex = p.round().clamp(0, widget.books.length - 1);
      });
    });

    _springCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    )..addListener(() {
        final t = Curves.easeOutBack.transform(_springCtrl.value);
        setState(() {
          _inspectRotY = _animStartY + (_animTargetY - _animStartY) * t;
          _inspectRotX = _animStartX + (_animTargetX - _animStartX) * t;
        });
      });
  }

  @override
  void didUpdateWidget(covariant Bookshelf3DView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_focusedIndex >= widget.books.length && widget.books.isNotEmpty) {
      _focusedIndex = widget.books.length - 1;
    }
  }

  @override
  void dispose() {
    _pageController.dispose();
    _springCtrl.dispose();
    super.dispose();
  }

  void _animateToAngle(double targetY, double targetX) {
    _animStartY = _inspectRotY;
    _animStartX = _inspectRotX;
    _animTargetY = targetY;
    _animTargetX = targetX;
    _springCtrl.forward(from: 0);
  }

  void _toggleInspectMode() {
    setState(() {
      _inspectMode = !_inspectMode;
    });
    if (!_inspectMode) {
      _animateToAngle(0.24, -0.05);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.books.isEmpty) return const SizedBox.shrink();
    final isDark = widget.skin == PaperSkin.night;
    final theme = Theme.of(context);
    final focusedBook =
        widget.books[_focusedIndex.clamp(0, widget.books.length - 1)];

    return Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Spacer(flex: 1),
        // 3D Stage + Pale Birch Shelf Plank
        SizedBox(
          height: 310,
          child: Stack(
            alignment: Alignment.bottomCenter,
            children: [
              // Pale Scandinavian birch wood shelf resting cleanly beneath the books
              Positioned(
                left: 18,
                right: 18,
                bottom: 24,
                child: BirchWoodShelfLedge(isDark: isDark),
              ),
              PageView.builder(
                controller: _pageController,
                physics: _inspectMode
                    ? const NeverScrollableScrollPhysics()
                    : const BouncingScrollPhysics(),
                itemCount: widget.books.length,
                itemBuilder: (context, index) {
                  final book = widget.books[index];
                  final diff = index - _currentPage;
                  final isCenter = (diff.abs() < 0.35);

                  // Default coverflow perspective: center angled subtly at 0.24 rad to show spine,
                  // side books angle cleanly into depth showing their spines/pages.
                  final scale = (1.0 - diff.abs() * 0.16).clamp(0.76, 1.0);
                  final yOffset = diff.abs() * 14.0;
                  final coverflowRotY =
                      (0.24 - diff * 0.62).clamp(-0.95, 0.95);
                  final rotY = (isCenter && _inspectMode)
                      ? _inspectRotY
                      : coverflowRotY;
                  final rotX = (isCenter && _inspectMode)
                      ? _inspectRotX
                      : -0.05;

                  return GestureDetector(
                    onTap: () {
                      if (!isCenter) {
                        _pageController.animateToPage(
                          index,
                          duration: const Duration(milliseconds: 300),
                          curve: Curves.easeOutCubic,
                        );
                      } else if (_inspectMode) {
                        // Quick flip between front & back cover when inspecting
                        final showingBack =
                            (_inspectRotY.abs() % (2 * math.pi)) > math.pi / 2 &&
                                (_inspectRotY.abs() % (2 * math.pi)) < 3 * math.pi / 2;
                        _animateToAngle(showingBack ? 0.24 : math.pi - 0.2, -0.05);
                      } else {
                        widget.onOpenBook(book);
                      }
                    },
                    onLongPress: () => widget.onLongPressBook(book),
                    onPanUpdate: (isCenter && _inspectMode)
                        ? (details) {
                            _springCtrl.stop();
                            setState(() {
                              _inspectRotY -= details.delta.dx * 0.013;
                              _inspectRotX = (_inspectRotX + details.delta.dy * 0.008)
                                  .clamp(-0.42, 0.42);
                            });
                          }
                        : null,
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: Padding(
                        padding: EdgeInsets.only(bottom: 24 + yOffset),
                        child: Transform.scale(
                          scale: scale,
                          alignment: Alignment.bottomCenter,
                          child: Book3DWidget(
                            book: book,
                            width: 168,
                            height: 224,
                            rotationY: rotY,
                            rotationX: rotX,
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // Focused book minimal details
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 28),
          child: Column(
            children: [
              Text(
                focusedBook.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineMedium?.copyWith(fontSize: 20),
              ),
              const SizedBox(height: 6),
              Text(
                '${focusedBook.serialStatus.label} · ${CjkWordCounter.formatCompact(focusedBook.totalWordCount)} · ${CjkWordCounter.formatRelativeTime(focusedBook.updatedAt)}',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: _inspectMode
                          ? WoodTokens.accentTerracotta
                          : WoodTokens.inkFor(widget.skin),
                      side: BorderSide(
                        color: _inspectMode
                            ? WoodTokens.accentTerracotta
                            : WoodTokens.dividerFor(widget.skin),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(18),
                      ),
                    ),
                    onPressed: _toggleInspectMode,
                    icon: const Icon(Icons.threesixty_rounded, size: 17),
                    label: Text(
                      _inspectMode ? '退出旋转' : '3D 旋转',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  if (_inspectMode) ...[
                    const SizedBox(width: 10),
                    TextButton(
                      onPressed: () {
                        final showingBack =
                            (_inspectRotY.abs() % (2 * math.pi)) > math.pi / 2 &&
                                (_inspectRotY.abs() % (2 * math.pi)) < 3 * math.pi / 2;
                        _animateToAngle(showingBack ? 0.24 : math.pi - 0.2, -0.05);
                      },
                      child: const Text('翻转封面/封底'),
                    ),
                  ] else ...[
                    const SizedBox(width: 10),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: WoodTokens.accentTerracotta,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 18,
                          vertical: 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      onPressed: () => widget.onOpenBook(focusedBook),
                      child: const Text('翻开', style: TextStyle(fontSize: 13)),
                    ),
                  ],
                ],
              ),
              if (widget.books.length > 1) ...[
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: List.generate(
                    math.min(widget.books.length, 9),
                    (idx) {
                      final active = idx == _focusedIndex;
                      return AnimatedContainer(
                        duration: const Duration(milliseconds: 180),
                        width: active ? 16 : 6,
                        height: 6,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: active
                              ? WoodTokens.accentTerracotta
                              : WoodTokens.dividerFor(widget.skin),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      );
                    },
                  ),
                ),
              ],
            ],
          ),
        ),
        const Spacer(flex: 2),
      ],
    );
  }
}
