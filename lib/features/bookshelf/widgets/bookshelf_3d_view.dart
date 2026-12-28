import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../core/theme/wood_tokens.dart';
import '../../../core/utils/cjk_word_counter.dart';
import '../../../domain/models/entities.dart';
import 'book_3d_widget.dart';

/// Interactive 3D Library-Spine Light-Novel Bookshelf:
/// - Books stand tightly packed in an oblique 3D library row (`rotationY < 0`,
///   `rotationX > 0`) so EVERY book faces its numbered upright vertical spine
///   toward the reader while hiding right-hand white paper edges behind its neighbor.
/// - The currently focused book gently lifts up and angles forward (`rotationY ≈ -0.68`)
///   so both its left spine title AND angled front cover are showcased simultaneously.
/// - Entering "3D 旋转" mode opens at the crisp spine-forward 3D showcase angle
///   (`rotationY = -1.36`) with full 360-degree drag rotation and front/back flip.
class Bookshelf3DView extends StatefulWidget {
  const Bookshelf3DView({
    super.key,
    required this.books,
    required this.skin,
    required this.onOpenBook,
    required this.onLongPressBook,
    this.onEditCover,
  });

  final List<Book> books;
  final PaperSkin skin;
  final ValueChanged<Book> onOpenBook;
  final ValueChanged<Book> onLongPressBook;
  final ValueChanged<Book>? onEditCover;

  @override
  State<Bookshelf3DView> createState() => _Bookshelf3DViewState();
}

class _Bookshelf3DViewState extends State<Bookshelf3DView>
    with TickerProviderStateMixin {
  static const double _focusedRotY = -0.68;
  static const double _rowSpineRotY = -1.16;
  static const double _shelfTiltX = 0.13;
  static const double _inspectDefaultRotY = -1.36;
  static const double _inspectDefaultRotX = 0.08;

  late AnimationController _scrollAnimCtrl;
  late AnimationController _inspectSpringCtrl;

  double _scrollPos = 0.0;
  double _animStartScroll = 0.0;
  double _animTargetScroll = 0.0;

  // Interactive 360-degree 3D inspect state
  bool _inspectMode = false;
  double _inspectRotY = _inspectDefaultRotY;
  double _inspectRotX = _inspectDefaultRotX;
  double _inspectStartY = _inspectDefaultRotY;
  double _inspectStartX = _inspectDefaultRotX;
  double _inspectTargetY = _inspectDefaultRotY;
  double _inspectTargetX = _inspectDefaultRotX;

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
      _animateInspectAngle(_inspectDefaultRotY, _inspectDefaultRotX);
    } else {
      _animateInspectAngle(_inspectDefaultRotY, _inspectDefaultRotX);
    }
  }

  void _cycleInspectFace() {
    // Smoothly cycles: Spine (-1.36) -> Front Cover (-0.42) -> Back Cover (-2.68)
    final norm = _inspectRotY % (2 * math.pi);
    final signed = norm > math.pi ? norm - 2 * math.pi : (norm < -math.pi ? norm + 2 * math.pi : norm);
    if ((signed - _inspectDefaultRotY).abs() < 0.45) {
      _animateInspectAngle(-0.42, 0.08);
    } else if (signed > -0.95 && signed < 0.95) {
      _animateInspectAngle(-2.68, 0.08);
    } else {
      _animateInspectAngle(_inspectDefaultRotY, _inspectDefaultRotX);
    }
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
              : _buildLibrarySpineStage(total),
        ),

        // Bottom scrubber bar (`<` + Slider + `>` + `01 / N`)
        if (!_inspectMode && total > 1)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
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
                      onChangeEnd: (v) => _animateScrollTo(v.roundToDouble()),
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

        // Focused book clean info & centered unobstructed action buttons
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
                      onPressed: _cycleInspectFace,
                      child: const Text(
                        '切换书脊/封面/封底',
                        style: TextStyle(fontSize: 13),
                      ),
                    )
                  else ...[
                    if (widget.onEditCover != null) ...[
                      OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(18),
                          ),
                        ),
                        onPressed: () => widget.onEditCover!(focusedBook),
                        icon: const Icon(Icons.palette_outlined, size: 16),
                        label: const Text('装帧', style: TextStyle(fontSize: 13)),
                      ),
                      const SizedBox(width: 10),
                    ],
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
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// Oblique 3D library spine shelf matching Bunko reference:
  /// Drawn in ascending index order (`startIdx -> endIdx`) because under negative
  /// `rotationY`, each book to the right sits closer to the camera along the shelf
  /// so its crisp left spine naturally masks the previous book's right-hand cover edge!
  Widget _buildLibrarySpineStage(int total) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight;
        final bookW = (w * 0.37).clamp(126.0, 156.0).toDouble();
        final maxH = math.max(176.0, math.min(234.0, h * 0.64));
        final bookH = (bookW * 1.38).clamp(176.0, maxH).toDouble();
        final centerX = w * 0.5;
        final centerY = h * 0.50;

        final startIdx = math.max(0, _scrollPos.floor() - 1);
        final endIdx = math.min(total - 1, _scrollPos.ceil() + 7);

        // Ascending order: Book i+1's spine sits cleanly in front of Book i's right cover edge
        final renderIndices = <int>[
          for (var i = startIdx; i <= endIdx; i++) i,
        ];

        final baseLeftShift =
            total == 1 ? 0.0 : -(w * 0.18).clamp(52.0, 84.0).toDouble();
        final firstNeighborStep = (bookW * 0.56).clamp(72.0, 92.0).toDouble();
        final spinePackStep = (bookW * 0.245).clamp(32.0, 40.0).toDouble();

        return GestureDetector(
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: (_) => _scrollAnimCtrl.stop(),
          onHorizontalDragUpdate: (details) {
            if (total <= 1) return;
            setState(() {
              _scrollPos = (_scrollPos - details.delta.dx / 88.0)
                  .clamp(0.0, (total - 1).toDouble());
            });
          },
          onHorizontalDragEnd: (details) {
            if (total <= 1) return;
            final vx = details.primaryVelocity ?? 0;
            var target = _scrollPos.round().toDouble();
            if (vx < -240) {
              target = _scrollPos.ceil().toDouble();
            } else if (vx > 240) {
              target = _scrollPos.floor().toDouble();
            }
            _animateScrollTo(target);
          },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final idx in renderIndices)
                _buildLibraryBookItem(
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

  Widget _buildLibraryBookItem({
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
      // Smoothly transition from lifted active book (diff == 0) into tightly packed
      // upright spine library row (diff >= 1)
      final liftBlend = diff.clamp(0.0, 1.0);
      final stackExtra = (diff - 1.0).clamp(0.0, 10.0);

      dx = baseLeftShift +
          liftBlend * firstNeighborStep +
          stackExtra * spinePackStep;
      dy = -44.0 + liftBlend * 66.0 + stackExtra * 5.0;
      // Negative rotationY exposes the LEFT SPINE + TOP PAGES cleanly and hides right paper edge
      rotY = _focusedRotY + liftBlend * (_rowSpineRotY - _focusedRotY);
      rotX = _shelfTiltX;
      scale = (1.03 - liftBlend * 0.04 - stackExtra * 0.006).clamp(0.88, 1.04);
      if (diff > 5.5) {
        opacity = (1.0 - (diff - 5.5) / 2.0).clamp(0.0, 1.0);
      }
    } else {
      // Scrolled past to the left: smoothly glide up-left & fade out
      final backT = (-diff).clamp(0.0, 1.2);
      dx = baseLeftShift - backT * 115.0;
      dy = -44.0 - backT * 24.0;
      rotY = _focusedRotY + backT * 0.14;
      rotX = _shelfTiltX;
      scale = 1.03 + backT * 0.03;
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
              showContactShadow: diff < 1.6,
            ),
          ),
        ),
      ),
    );
  }

  /// Centered 360-degree interactive inspection stage starting at the clean
  /// spine-forward showcase angle (Figure 2).
  Widget _buildSingleInspectStage(Book book, int index) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: _cycleInspectFace,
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
