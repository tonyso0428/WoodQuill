import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/color_utils.dart';
import '../../domain/models/entities.dart';
import '../../providers/app_providers.dart';
import 'color_picker_sheet.dart';

/// Progressive Freeform Cover Canvas:
/// - Starts minimalist (pure solid color + title) with full custom color picker
/// - Supports uploading a full cover image to replace the background
/// - Supports PPT-style multi-image layers: freely drag, pinch-zoom, rotate,
///   corner-handle scale/rotate, reorder z-index, and delete.
class CoverCanvasScreen extends ConsumerStatefulWidget {
  const CoverCanvasScreen({
    super.key,
    required this.book,
  });

  final Book book;

  @override
  ConsumerState<CoverCanvasScreen> createState() => _CoverCanvasScreenState();
}

class _CoverCanvasScreenState extends ConsumerState<CoverCanvasScreen> {
  final GlobalKey _canvasBoundaryKey = GlobalKey();
  final ImagePicker _imagePicker = ImagePicker();
  final Uuid _uuid = const Uuid();

  late String _coverColorHex;
  late String _titleColorHex;
  late bool _showTitle;
  String? _fullCoverPath;
  late List<CoverLayer> _layers;
  String? _selectedLayerId;
  bool _saving = false;

  // Gesture baseline state for smooth two-finger pinch/rotate/drag
  double _gestureStartScale = 1.0;
  double _gestureStartRotation = 0.0;
  Offset _gestureStartNorm = Offset.zero;
  Offset _gestureStartFocal = Offset.zero;

  // Corner handle baseline state (single-finger PPT scale & rotate)
  double _handleStartDist = 1.0;
  double _handleStartScale = 1.0;
  double _handleStartRot = 0.0;

  @override
  void initState() {
    super.initState();
    _coverColorHex = widget.book.coverColorHex;
    _titleColorHex = widget.book.coverTitleColorHex;
    _showTitle = widget.book.showTitleOnCover;
    _fullCoverPath = widget.book.fullCoverImagePath;
    _layers = List<CoverLayer>.from(widget.book.coverLayers)
      ..sort((a, b) => a.zIndex.compareTo(b.zIndex));
  }

  CoverLayer? get _selectedLayer {
    if (_selectedLayerId == null) return null;
    for (final l in _layers) {
      if (l.id == _selectedLayerId) return l;
    }
    return null;
  }

  Future<String?> _pickAndPersistImage(String prefix) async {
    final picked = await _imagePicker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 92,
    );
    if (picked == null) return null;
    final appDir = await getApplicationDocumentsDirectory();
    final coversDir = Directory(p.join(appDir.path, 'woodquill_covers'));
    if (!await coversDir.exists()) {
      await coversDir.create(recursive: true);
    }
    final ext = p.extension(picked.path).isEmpty ? '.png' : p.extension(picked.path);
    final destPath = p.join(coversDir.path, '${prefix}_${_uuid.v4()}$ext');
    await File(picked.path).copy(destPath);
    return destPath;
  }

  Future<void> _pickSolidColor() async {
    final picked = await showCozyColorPicker(
      context,
      initialColor: ColorUtils.fromHex(_coverColorHex),
      title: '自定义封面底色',
    );
    if (picked == null) return;
    setState(() {
      _coverColorHex = ColorUtils.toHex(picked);
      _fullCoverPath = null; // Switching to solid color mode
      _titleColorHex = ColorUtils.toHex(ColorUtils.autoReadableTextColor(picked));
    });
  }

  Future<void> _pickTitleColor() async {
    final picked = await showCozyColorPicker(
      context,
      initialColor: ColorUtils.fromHex(_titleColorHex),
      title: '自定义标题文字颜色',
    );
    if (picked == null) return;
    setState(() {
      _titleColorHex = ColorUtils.toHex(picked);
    });
  }

  Future<void> _uploadFullCover() async {
    final path = await _pickAndPersistImage('full_${widget.book.id}');
    if (path == null) return;
    setState(() {
      _fullCoverPath = path;
      _selectedLayerId = null;
    });
  }

  Future<void> _addStickerLayer() async {
    final path = await _pickAndPersistImage('layer_${widget.book.id}');
    if (path == null) return;
    final nextZ = _layers.isEmpty
        ? 0
        : _layers.map((e) => e.zIndex).reduce(math.max) + 1;
    final newLayer = CoverLayer(
      id: _uuid.v4(),
      imagePath: path,
      normX: 0.5,
      normY: 0.58,
      scale: 1.0,
      rotationRad: 0.0,
      zIndex: nextZ,
    );
    setState(() {
      _layers.add(newLayer);
      _selectedLayerId = newLayer.id;
    });
  }

  void _updateLayer(CoverLayer updated) {
    setState(() {
      final idx = _layers.indexWhere((l) => l.id == updated.id);
      if (idx >= 0) {
        _layers[idx] = updated;
      }
    });
  }

  void _deleteSelectedLayer() {
    if (_selectedLayerId == null) return;
    setState(() {
      _layers.removeWhere((l) => l.id == _selectedLayerId);
      _selectedLayerId = null;
    });
  }

  void _bringLayerToFront() {
    final sel = _selectedLayer;
    if (sel == null || _layers.length <= 1) return;
    final maxZ = _layers.map((e) => e.zIndex).reduce(math.max);
    _updateLayer(sel.copyWith(zIndex: maxZ + 1));
    _layers.sort((a, b) => a.zIndex.compareTo(b.zIndex));
  }

  void _sendLayerToBack() {
    final sel = _selectedLayer;
    if (sel == null || _layers.length <= 1) return;
    final minZ = _layers.map((e) => e.zIndex).reduce(math.min);
    _updateLayer(sel.copyWith(zIndex: minZ - 1));
    _layers.sort((a, b) => a.zIndex.compareTo(b.zIndex));
  }

  Future<void> _saveCover() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _selectedLayerId = null; // Hide selection dashed frame before capturing snapshot
    });

    // Wait one frame so selection handles disappear cleanly before PNG snapshot capture
    await Future.delayed(const Duration(milliseconds: 60));

    String? snapshotPath;
    try {
      final boundary = _canvasBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary != null) {
        final image = await boundary.toImage(pixelRatio: 2.5);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null) {
          final appDir = await getApplicationDocumentsDirectory();
          final coversDir = Directory(p.join(appDir.path, 'woodquill_covers'));
          if (!await coversDir.exists()) {
            await coversDir.create(recursive: true);
          }
          final snapFile = File(
            p.join(
              coversDir.path,
              'snap_${widget.book.id}_${DateTime.now().millisecondsSinceEpoch}.png',
            ),
          );
          await snapFile.writeAsBytes(byteData.buffer.asUint8List());
          snapshotPath = snapFile.path;
        }
      }
    } catch (_) {
      // Even if snapshot capture fails, live layers & JSON are still preserved
    }

    // Normalize zIndex sequentially
    final normalizedLayers = <CoverLayer>[];
    for (var i = 0; i < _layers.length; i++) {
      normalizedLayers.add(_layers[i].copyWith(zIndex: i));
    }

    final updatedBook = widget.book.copyWith(
      coverColorHex: _coverColorHex,
      coverTitleColorHex: _titleColorHex,
      showTitleOnCover: _showTitle,
      fullCoverImagePath: _fullCoverPath,
      clearFullCoverImage: _fullCoverPath == null,
      coverLayers: normalizedLayers,
      coverSnapshotPath: snapshotPath,
      clearCoverSnapshot: snapshotPath == null,
    );

    await ref.read(repositoryProvider).updateBook(updatedBook);
    triggerDataRefresh(ref);

    if (mounted) {
      setState(() => _saving = false);
      Navigator.pop(context, updatedBook);
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final skin = settings.paperSkin;
    final theme = Theme.of(context);
    final selected = _selectedLayer;

    return PaperBackground(
      skin: skin,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('封面自由画布'),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: WoodTokens.accentTerracotta,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                  ),
                ),
                onPressed: _saving ? null : _saveCover,
                child: _saving
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Text('保存封面'),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            // Interactive 3:4 PPT-style Canvas Area
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.translucent,
                onTap: () => setState(() => _selectedLayerId = null),
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 36, vertical: 12),
                    child: _buildInteractiveCanvas(),
                  ),
                ),
              ),
            ),

            // Selected layer PPT fine-tune inspector (Scale / Rotate / Z-order / Delete)
            if (selected != null) _buildSelectedLayerBar(selected, theme, skin),

            // Bottom primary cover tool dock
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
              decoration: BoxDecoration(
                color: WoodTokens.cardFor(skin),
                border: Border(
                  top: BorderSide(color: WoodTokens.dividerFor(skin)),
                ),
                borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
              ),
              child: SafeArea(
                top: false,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _CoverToolButton(
                          icon: Icons.palette_outlined,
                          label: '纯色底色',
                          onTap: _pickSolidColor,
                        ),
                        _CoverToolButton(
                          icon: Icons.image_outlined,
                          label: _fullCoverPath == null ? '整张封面' : '换整张封面',
                          onTap: _uploadFullCover,
                        ),
                        _CoverToolButton(
                          icon: Icons.add_photo_alternate_outlined,
                          label: '添加图片',
                          highlight: true,
                          onTap: _addStickerLayer,
                        ),
                        _CoverToolButton(
                          icon: Icons.title_rounded,
                          label: _showTitle ? '标题字色' : '标题已隐藏',
                          onTap: _pickTitleColor,
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: SwitchListTile.adaptive(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              '在封面上显示书名',
                              style: theme.textTheme.bodyMedium,
                            ),
                            value: _showTitle,
                            activeTrackColor: WoodTokens.accentTerracotta,
                            onChanged: (v) => setState(() => _showTitle = v),
                          ),
                        ),
                        if (_fullCoverPath != null)
                          TextButton.icon(
                            onPressed: () => setState(() => _fullCoverPath = null),
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('恢复纯色底'),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInteractiveCanvas() {
    final bgColor = ColorUtils.fromHex(_coverColorHex);
    final titleColor = ColorUtils.fromHex(
      _titleColorHex,
      fallback: ColorUtils.autoReadableTextColor(bgColor),
    );
    final hasFullCover = _fullCoverPath != null &&
        _fullCoverPath!.isNotEmpty &&
        File(_fullCoverPath!).existsSync();

    return AspectRatio(
      aspectRatio: 3 / 4,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(14),
          boxShadow: [
            BoxShadow(
              color: const Color(0xFF4A3828).withValues(alpha: 0.22),
              blurRadius: 20,
              offset: const Offset(0, 10),
            ),
          ],
        ),
        child: RepaintBoundary(
          key: _canvasBoundaryKey,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(14),
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final h = constraints.maxHeight;
                final baseLayerSize = w * 0.44;

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    // 1. Background (Solid or Full Image)
                    if (hasFullCover)
                      Image.file(File(_fullCoverPath!), fit: BoxFit.cover)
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

                    // Subtle spine crease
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

                    // 2. Clean title typography (placed beneath interactive handles so layers can also sit nicely)
                    if (_showTitle)
                      IgnorePointer(
                        child: Padding(
                          padding: EdgeInsets.fromLTRB(
                            w * 0.12,
                            h * 0.12,
                            w * 0.09,
                            h * 0.10,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                widget.book.title,
                                maxLines: 3,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: titleColor,
                                  fontSize: (w * 0.125).clamp(16.0, 28.0),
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
                              if (widget.book.authorName.trim().isNotEmpty)
                                Text(
                                  widget.book.authorName.trim(),
                                  style: TextStyle(
                                    color: titleColor.withValues(alpha: 0.78),
                                    fontSize: (w * 0.068).clamp(10.0, 15.0),
                                    fontWeight: FontWeight.w500,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),

                    // 3. Interactive PPT-style Multi-Image Layers
                    for (final layer in _layers)
                      if (File(layer.imagePath).existsSync())
                        _buildEditableLayer(layer, w, h, baseLayerSize),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildEditableLayer(
    CoverLayer layer,
    double canvasW,
    double canvasH,
    double baseSize,
  ) {
    final isSelected = layer.id == _selectedLayerId;
    final boxSize = (baseSize * layer.scale).clamp(44.0, canvasW * 1.4);
    final left = layer.normX * canvasW - boxSize / 2;
    final top = layer.normY * canvasH - boxSize / 2;

    return Positioned(
      left: left,
      top: top,
      width: boxSize,
      height: boxSize,
      child: GestureDetector(
        onTap: () => setState(() => _selectedLayerId = layer.id),
        onScaleStart: (details) {
          setState(() => _selectedLayerId = layer.id);
          _gestureStartScale = layer.scale;
          _gestureStartRotation = layer.rotationRad;
          _gestureStartNorm = Offset(layer.normX, layer.normY);
          _gestureStartFocal = details.focalPoint;
        },
        onScaleUpdate: (details) {
          final delta = details.focalPoint - _gestureStartFocal;
          final nextNormX =
              (_gestureStartNorm.dx + delta.dx / canvasW).clamp(0.05, 0.95);
          final nextNormY =
              (_gestureStartNorm.dy + delta.dy / canvasH).clamp(0.05, 0.95);
          final nextScale = (_gestureStartScale * details.scale).clamp(0.3, 2.8);
          final nextRot = _gestureStartRotation + details.rotation;
          _updateLayer(
            layer.copyWith(
              normX: nextNormX,
              normY: nextNormY,
              scale: nextScale,
              rotationRad: nextRot,
            ),
          );
        },
        child: Transform.rotate(
          angle: layer.rotationRad,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: Container(
                  decoration: isSelected
                      ? BoxDecoration(
                          border: Border.all(
                            color: WoodTokens.accentTerracotta,
                            width: 1.8,
                          ),
                          borderRadius: BorderRadius.circular(6),
                        )
                      : null,
                  child: Image.file(
                    File(layer.imagePath),
                    fit: BoxFit.contain,
                  ),
                ),
              ),
              // Top-right quick delete badge
              if (isSelected)
                Positioned(
                  right: -11,
                  top: -11,
                  child: GestureDetector(
                    onTap: _deleteSelectedLayer,
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: const BoxDecoration(
                        color: WoodTokens.accentTerracotta,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.close, size: 14, color: Colors.white),
                    ),
                  ),
                ),
              // Bottom-right single-finger PPT scale & rotate drag handle
              if (isSelected)
                Positioned(
                  right: -11,
                  bottom: -11,
                  child: GestureDetector(
                    onPanStart: (details) {
                      _handleStartFocalForCorner = details.globalPosition;
                      _handleStartScale = layer.scale;
                      _handleStartRot = layer.rotationRad;
                      _handleStartDist = (boxSize / 2) * math.sqrt2;
                    },
                    onPanUpdate: (details) {
                      // Simple intuitive single-finger drag: horizontal/vertical delta adjusts scale & angle
                      final delta = details.globalPosition - _handleStartFocalForCorner;
                      final projected = (delta.dx + delta.dy) / (_handleStartDist * 1.6);
                      final nextScale =
                          (_handleStartScale * (1.0 + projected)).clamp(0.3, 2.8);
                      final rotDelta = (delta.dx - delta.dy) / 140.0;
                      _updateLayer(
                        layer.copyWith(
                          scale: nextScale,
                          rotationRad: _handleStartRot + rotDelta,
                        ),
                      );
                    },
                    child: Container(
                      width: 24,
                      height: 24,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: WoodTokens.accentTerracotta,
                          width: 1.8,
                        ),
                      ),
                      child: const Icon(
                        Icons.open_with_rounded,
                        size: 13,
                        color: WoodTokens.accentTerracotta,
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Offset _handleStartFocalForCorner = Offset.zero;

  Widget _buildSelectedLayerBar(
    CoverLayer selected,
    ThemeData theme,
    PaperSkin skin,
  ) {
    final degrees = ((selected.rotationRad * 180 / math.pi) % 360).round();

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: WoodTokens.surfaceFor(skin),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: WoodTokens.dividerFor(skin)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Text('已选中图片图层（支持双指缩放旋转）', style: theme.textTheme.bodySmall),
              const Spacer(),
              IconButton(
                tooltip: '置顶图层',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.flip_to_front_rounded, size: 18),
                onPressed: _bringLayerToFront,
              ),
              IconButton(
                tooltip: '置底图层',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.flip_to_back_rounded, size: 18),
                onPressed: _sendLayerToBack,
              ),
              IconButton(
                tooltip: '旋转归零',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.rotate_left_rounded, size: 18),
                onPressed: () => _updateLayer(selected.copyWith(rotationRad: 0)),
              ),
              IconButton(
                tooltip: '删除图层',
                visualDensity: VisualDensity.compact,
                icon: const Icon(
                  Icons.delete_outline_rounded,
                  size: 18,
                  color: WoodTokens.accentTerracotta,
                ),
                onPressed: _deleteSelectedLayer,
              ),
            ],
          ),
          Row(
            children: [
              Text('大小', style: theme.textTheme.bodySmall),
              Expanded(
                child: Slider(
                  value: selected.scale.clamp(0.3, 2.8),
                  min: 0.3,
                  max: 2.8,
                  activeColor: WoodTokens.accentTerracotta,
                  onChanged: (v) => _updateLayer(selected.copyWith(scale: v)),
                ),
              ),
              Text('旋转 $degrees°', style: theme.textTheme.bodySmall),
              Expanded(
                child: Slider(
                  value: selected.rotationRad.clamp(-math.pi, math.pi),
                  min: -math.pi,
                  max: math.pi,
                  activeColor: WoodTokens.woodOakWarm,
                  onChanged: (v) => _updateLayer(selected.copyWith(rotationRad: v)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CoverToolButton extends StatelessWidget {
  const _CoverToolButton({
    required this.icon,
    required this.label,
    required this.onTap,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final fg = highlight
        ? WoodTokens.accentTerracotta
        : Theme.of(context).colorScheme.onSurface;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22, color: fg),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: highlight ? FontWeight.w600 : FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
