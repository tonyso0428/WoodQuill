import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/wood_tokens.dart';
import '../../../core/utils/cjk_word_counter.dart';
import '../../../domain/models/entities.dart';
import 'book_3d_widget.dart';

/// Interactive 3D Stacked-Spine Light-Novel Bookshelf:
/// - Displays books lined up in an oblique 3D stack so every book's vertical
///   spine is clearly visible, while the focused book smoothly lifts up &
///   forward out of the row to showcase both its cover and spine.
/// - Supports horizontal swipe on the shelf, tapping any spine in the stack,
///   and a crisp bottom scrubber slider with `<` / `>` controls and `01 / N` badge.
/// - Toggleable 360-degree free-rotation mode to inspect custom front cover,
///   spine, layered cream pages, and back cover.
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
    with TickerProviderStateMixin {
  late AnimationController _scrollAnimCtrl;
  late AnimationController _inspectSpringCtrl;

  double _scrollPos = 0.0;
  double _animStartScroll = 0.0;
  double _animTargetScroll = 0.0;

  // Interactive 360-degree 3D inspect state
  bool _inspectMode = false;
  double _inspectRotY = 0.42;
  double _inspectRotX = -0.06;
  double _inspectStartY = 0.42;
  double _inspectStartX = -0.06;
  double _inspectTargetY = 0.42;
  double _inspectTargetX = -0.06;

  int get _focusedIndex {
    if (widget.books.isEmpty) return 0;
    return _scrollPos.round().clamp(0, widget.books.length - 1);
  }

  @override
  void initState() {
    super.initState();
    _scrollAnimCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 340),
    )..addListener(() {
        final t = Curves.easeOutCubic.transform(_scrollAnimCtrl.value);
        setState(() {
          _scrollPos =
              _animStartScroll + (_animTargetScroll - _animStartScroll) * t;
        });
      });

    _inspectSpringCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 420),
    )..addListener(() {
        final t = Curves.easeOutBack.transform(_inspectSpringCtrl.value);
        setState(() {
          _inspectRotY =
              _inspectStartY + (_inspectTargetY - _inspectStartY) * t;
          _inspectRotX =
              _inspectStartX + (_inspectTargetX - _inspectStartX) * t;
        });
      });
  }

  @override
  void didUpdateWidget(covariant Bookshelf3DView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.books.isNotEmpty) {
      final maxIdx = (widget.books.length - 1).toDouble();
      if (_scrollPos > maxIdx) {
        _scrollPos = maxIdx;
      }
    } else {
      _scrollPos = 0.0;
    }
  }

  @override
  void dispose() {
    _scrollAnimCtrl.dispose();
    _inspectSpringCtrl.dispose();
    super.dispose();
  }

  void _animateScrollTo(double target) {
    if (widget.books.isEmpty) return;
    final clamped = target.clamp(0.0, (widget.books.length - 1).toDouble());
    _animStartScroll = _scrollPos;
    _animTargetScroll = clamped;
    _scrollAnimCtrl.forward(from: 0);
  }

  void _animateInspectAngle(double targetY, double targetX) {
    _inspectStartY = _inspectRotY;
    _inspectStartX = _inspectRotX;
    _inspectTargetY = targetY;
    _inspectTargetX = targetX;
    _inspectSpringCtrl.forward(from: 0);
  }

  void _toggleInspectMode() {
    setState(() {
      _inspectMode = !_inspectMode;
    });
    if (_inspectMode) {
      _animateScrollTo(_focusedIndex.toDouble());
      _animateInspectAngle(0.42, -0.06);
    } else {
      _animateInspectAngle(0.42, -0.06);
    }
  }

  void _flipFrontBack() {
    final norm = _inspectRotY.abs() % (2 * math.pi);
    final showingBack = norm > math.pi / 2 && norm < 3 * math.pi / 2;
    _animateInspectAngle(showingBack ? 0.42 : math.pi - 0.3, -0.06);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.books.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final focusedIdx = _focusedIndex;
    final focusedBook = widget.books[focusedIdx];
    final total = widget.books.length;

    return Column(
      children: [
        // 3D Stage
        Expanded(
          child: _inspectMode
              ? _buildSingleInspectStage(focusedBook, focusedIdx)
              : _buildStackedSpineStage(total),
        ),

        // Scrubber slider + `<` / `>` + `01 / N` bar (when not in 360 inspect mode)
        if (!_inspectMode && total > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
            child: Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '上一本',
                  icon: const Icon(Icons.chevron_left_rounded, size: 24),
                  onPressed: focusedIdx > 0
                      ? () => _animateScrollTo((focusedIdx - 1).toDouble())
                      : null,
                ),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 4.5,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 7.5,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 15,
                      ),
                    ),
                    child: Slider(
                      value: _scrollPos.clamp(0.0, (total - 1).toDouble()),
                      min: 0,
                      max: (total - 1).toDouble(),
                      activeColor: WoodTokens.accentTerracotta,
                      inactiveColor: WoodTokens.dividerFor(widget.skin),
                      onChanged: (v) {
                        _scrollAnimCtrl.stop();
                        setState(() => _scrollPos = v);
                      },
                      onChangeEnd: (v) =>
                          _animateScrollTo(v.roundToDouble()),
                    ),
                  ),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: '下一本',
                  icon: const Icon(Icons.chevron_right_rounded, size: 24),
                  onPressed: focusedIdx < total - 1
                      ? () => _animateScrollTo((focusedIdx + 1).toDouble())
                      : null,
                ),
                const SizedBox(width: 4),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: WoodTokens.surfaceFor(widget.skin),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    '${(focusedIdx + 1).toString().padLeft(2, '0')} / ${total.toString().padLeft(2, '0')}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            ),
          ),

        // Focused book compact info & actions
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 2, 24, 20),
          child: Column(
            children: [
              Text(
                focusedBook.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.headlineMedium?.copyWith(fontSize: 19),
              ),
              const SizedBox(height: 4),
              Text(
                '${focusedBook.serialStatus.label} · ${CjkWordCounter.formatCompact(focusedBook.totalWordCount)} · ${CjkWordCounter.formatRelativeTime(focusedBook.updatedAt)}',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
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
                      _inspectMode ? '回到书架' : '3D 旋转',
                      style: const TextStyle(fontSize: 13),
                    ),
                  ),
                  const SizedBox(width: 10),
                  if (_inspectMode)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                      ),
                      onPressed: _flipFrontBack,
                      child:
                          const Text('翻转封面/封底', style: TextStyle(fontSize: 13)),
                    )
                  else
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: WoodTokens.accentTerracotta,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 20,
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
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Stacked spine shelf layout: focused book lifts up & forward at left-center
  /// while subsequent books line up tightly behind/to its right showing their spines.
  Widget _buildStackedSpineStage(int total) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final bookW = (w * 0.36).clamp(124.0, 156.0).toDouble();
        final maxH = math.max(168.0, math.min(224.0, h * 0.62));
        final bookH = (bookW * 1.36).clamp(168.0, maxH).toDouble();
        final centerX = w * 0.5;
        final centerY = h * 0.52;

        // Collect visible indices around _scrollPos
        final startIdx = math.max(0, _scrollPos.floor() - 1);
        final endIdx = math.min(total - 1, _scrollPos.ceil() + 7);

        // Draw back-to-front: highest index (furthest right in stack) first,
        // down to the active lifted book on top.
        final renderIndices = <int>[];
        for (var i = endIdx; i >= startIdx; i--) {
          renderIndices.add(i);
        }

        // Single book centers cleanly; multiple books align nicely like the bunko stack
        final baseLeftShift = total == 1 ? 0.0 : -(w * 0.16).clamp(44.0, 74.0);
        final firstNeighborStep = (bookW * 0.54).clamp(68.0, 88.0);
        final spinePackStep = (bookW * 0.25).clamp(32.0, 42.0);

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _scrollAnimCtrl.stop(),
          onHorizontalDragUpdate: (details) {
            if (total <= 1) return;
            setState(() {
              _scrollPos = (_scrollPos - details.delta.dx / 92.0)
                  .clamp(0.0, (total - 1).toDouble());
            });
          },
          onHorizontalDragEnd: (details) {
            if (total <= 1) return;
            final vx = details.primaryVelocity ?? 0;
            var target = _scrollPos.round().toDouble();
            if (vx < -260) {
              target = _scrollPos.ceil().toDouble();
            } else if (vx > 260) {
              target = _scrollPos.floor().toDouble();
            }
            _animateScrollTo(target);
          },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final idx in renderIndices)
                _buildStackedBookItem(
                  index: idx,
                  book: widget.books[idx],
                  bookW: bookW,
                  bookH: bookH,
                  centerX: centerX,
                  centerY: centerY,
                  baseLeftShift: baseLeftShift,
                  firstNeighborStep: firstNeighborStep,
                  spinePackStep: spinePackStep,
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildStackedBookItem({
    required int index,
    required Book book,
    required double bookW,
    required double bookH,
    required double centerX,
    required double centerY,
    required double baseLeftShift,
    required double firstNeighborStep,
    required double spinePackStep,
  }) {
    final diff = index - _scrollPos;
    final isFocused = diff.abs() < 0.38;

    double dx;
    double dy;
    double rotY;
    double rotX;
    double scale;
    double opacity = 1.0;

    if (diff >= 0) {
      // Blend smoothly from pulled-up active book (diff == 0) into stacked row (diff >= 1)
      final liftBlend = diff.clamp(0.0, 1.0);
      final stackExtra = (diff - 1.0).clamp(0.0, 10.0);

      dx = baseLeftShift +
          liftBlend * firstNeighborStep +
          stackExtra * spinePackStep;
      dy = -34.0 + liftBlend * 56.0 + stackExtra * 5.5;
      rotY = 0.60 + liftBlend * 0.24; // 0.60 rad focused -> 0.84 rad showing full spine
      rotX = -0.055;
      scale = (1.03 - liftBlend * 0.05 - stackExtra * 0.008).clamp(0.84, 1.04);
      if (diff > 5.5) {
        opacity = (1.0 - (diff - 5.5) / 2.0).clamp(0.0, 1.0);
      }
    } else {
      // Scrolled past to the left: slide smoothly up-left & fade away
      final backT = (-diff).clamp(0.0, 1.2);
      dx = baseLeftShift - backT * 115.0;
      dy = -34.0 - backT * 24.0;
      rotY = 0.60 - backT * 0.16;
      rotX = -0.055;
      scale = 1.03 + backT * 0.04;
      opacity = (1.0 - backT * 0.95).clamp(0.0, 1.0);
    }

    final widgetW = bookW + 62;
    final widgetH = bookH + 34;

    return Positioned(
      left: centerX + dx - widgetW / 2,
      top: centerY + dy - widgetH / 2,
      child: Opacity(
        opacity: opacity,
        child: GestureDetector(
          onTap: () {
            if (isFocused) {
              widget.onOpenBook(book);
            } else {
              _animateScrollTo(index.toDouble());
            }
          },
          onLongPress: isFocused ? () => widget.onLongPressBook(book) : null,
          child: Transform.scale(
            scale: scale,
            child: Book3DWidget(
              book: book,
              bookNumber: index + 1,
              width: bookW,
              height: bookH,
              rotationY: rotY,
              rotationX: rotX,
              showContactShadow: diff < 2.2,
            ),
          ),
        ),
      ),
    );
  }

  /// Centered 360-degree interactive inspection stage for admiring custom front
  /// cover, spine, layered cream pages, and back cover.
  Widget _buildSingleInspectStage(Book book, int index) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _flipFrontBack,
      onPanUpdate: (details) {
        _inspectSpringCtrl.stop();
        setState(() {
          _inspectRotY -= details.delta.dx * 0.014;
          _inspectRotX =
              (_inspectRotX + details.delta.dy * 0.008).clamp(-0.46, 0.46);
        });
      },
      child: Center(
        child: Book3DWidget(
          book: book,
          bookNumber: index + 1,
          width: 174,
          height: 234,
          rotationY: _inspectRotY,
          rotationX: _inspectRotX,
          showContactShadow: true,
        ),
      ),
    );
  }
}
