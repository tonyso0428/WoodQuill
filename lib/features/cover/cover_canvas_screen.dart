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
import '../../core/utils/cjk_word_counter.dart';
import '../../core/utils/color_utils.dart';
import '../../core/utils/dominant_color_extractor.dart';
import '../../domain/models/entities.dart';
import '../../providers/app_providers.dart';
import '../bookshelf/widgets/book_3d_widget.dart';
import 'color_picker_sheet.dart';

/// Progressive Freeform Book Exterior Studio:
/// - Front Cover: pure solid color, full cover image, or PPT-style multi-image collage
/// - Auto-Dominant Tone: extracts the dominant color of uploaded/rendered covers so
///   the 3D spine & back cover automatically harmonize (e.g. dark cover -> dark spine & back)
/// - Custom Spine & Back Cover: override with custom color or uploaded image anytime,
///   or reset back to auto-follow cover tone, with instant 3D preview.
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

  int _activeFaceIndex = 0; // 0: 封面, 1: 书脊, 2: 封底

  late String _coverColorHex;
  late String _titleColorHex;
  late bool _showTitle;
  String? _fullCoverPath;
  String? _coverDominantColorHex;
  String? _spineColorHex;
  String? _spineImagePath;
  String? _backCoverColorHex;
  String? _backCoverImagePath;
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
    _coverDominantColorHex = widget.book.coverDominantColorHex;
    _spineColorHex = widget.book.spineColorHex;
    _spineImagePath = widget.book.spineImagePath;
    _backCoverColorHex = widget.book.backCoverColorHex;
    _backCoverImagePath = widget.book.backCoverImagePath;
    _layers = List<CoverLayer>.from(widget.book.coverLayers)
      ..sort((a, b) => a.zIndex.compareTo(b.zIndex));

    // Backfill dominant color automatically if book already had an uploaded cover
    if (_coverDominantColorHex == null &&
        _fullCoverPath != null &&
        _fullCoverPath!.isNotEmpty) {
      _extractDominantFromPath(_fullCoverPath!);
    }
  }

  String get _effectiveAutoColorHex =>
      _coverDominantColorHex ?? _coverColorHex;

  String get _effectiveSpineHex =>
      _spineColorHex ?? _effectiveAutoColorHex;

  String get _effectiveBackHex =>
      _backCoverColorHex ?? _effectiveAutoColorHex;

  CoverLayer? get _selectedLayer {
    if (_selectedLayerId == null) return null;
    for (final l in _layers) {
      if (l.id == _selectedLayerId) return l;
    }
    return null;
  }

  Book _buildPreviewBook() {
    return widget.book.copyWith(
      coverColorHex: _coverColorHex,
      coverTitleColorHex: _titleColorHex,
      showTitleOnCover: _showTitle,
      fullCoverImagePath: _fullCoverPath,
      clearFullCoverImage: _fullCoverPath == null,
      coverLayers: _layers,
      clearCoverSnapshot: true,
      coverDominantColorHex: _coverDominantColorHex,
      clearCoverDominantColor: _coverDominantColorHex == null,
      spineColorHex: _spineColorHex,
      clearSpineColor: _spineColorHex == null,
      spineImagePath: _spineImagePath,
      clearSpineImage: _spineImagePath == null,
      backCoverColorHex: _backCoverColorHex,
      clearBackCoverColor: _backCoverColorHex == null,
      backCoverImagePath: _backCoverImagePath,
      clearBackCoverImage: _backCoverImagePath == null,
    );
  }

  Future<void> _extractDominantFromPath(String path) async {
    final hex = await DominantColorExtractor.extractHexFromFile(path);
    if (hex != null && mounted) {
      setState(() => _coverDominantColorHex = hex);
    }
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
      _fullCoverPath = null;
      _coverDominantColorHex = null;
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
    final dominant = await DominantColorExtractor.extractHexFromFile(path);
    if (!mounted) return;
    setState(() {
      _fullCoverPath = path;
      _coverDominantColorHex = dominant;
      _selectedLayerId = null;
    });
  }

  Future<void> _pickSpineColor() async {
    final picked = await showCozyColorPicker(
      context,
      initialColor: ColorUtils.fromHex(_effectiveSpineHex),
      title: '自定义书脊颜色',
    );
    if (picked == null) return;
    setState(() {
      _spineColorHex = ColorUtils.toHex(picked);
      _spineImagePath = null;
    });
  }

  Future<void> _uploadSpineImage() async {
    final path = await _pickAndPersistImage('spine_${widget.book.id}');
    if (path == null || !mounted) return;
    setState(() => _spineImagePath = path);
  }

  Future<void> _pickBackColor() async {
    final picked = await showCozyColorPicker(
      context,
      initialColor: ColorUtils.fromHex(_effectiveBackHex),
      title: '自定义封底颜色',
    );
    if (picked == null) return;
    setState(() {
      _backCoverColorHex = ColorUtils.toHex(picked);
      _backCoverImagePath = null;
    });
  }

  Future<void> _uploadBackImage() async {
    final path = await _pickAndPersistImage('back_${widget.book.id}');
    if (path == null || !mounted) return;
    setState(() => _backCoverImagePath = path);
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

  void _openLive3DPreview() {
    final previewBook = _buildPreviewBook();
    double rotY = 0.52;
    double rotX = -0.06;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final theme = Theme.of(ctx);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Text('3D 效果预览', style: theme.textTheme.titleLarge),
                    const Spacer(),
                    TextButton(
                      onPressed: () {
                        final norm = rotY.abs() % (2 * math.pi);
                        final showingBack =
                            norm > math.pi / 2 && norm < 3 * math.pi / 2;
                        setSheetState(() {
                          rotY = showingBack ? 0.52 : math.pi - 0.3;
                          rotX = -0.06;
                        });
                      },
                      child: const Text('翻转封面/封底'),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Text('滑动旋转查看封面、书脊与封底', style: theme.textTheme.bodySmall),
                const SizedBox(height: 10),
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanUpdate: (d) {
                    setSheetState(() {
                      rotY -= d.delta.dx * 0.015;
                      rotX = (rotX + d.delta.dy * 0.008).clamp(-0.45, 0.45);
                    });
                  },
                  child: SizedBox(
                    height: 280,
                    child: Center(
                      child: Book3DWidget(
                        book: previewBook,
                        bookNumber: 1,
                        width: 162,
                        height: 218,
                        rotationY: rotY,
                        rotationX: rotX,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _saveCover() async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _selectedLayerId = null;
    });

    await Future.delayed(const Duration(milliseconds: 60));

    String? snapshotPath;
    String? dominantHex = _coverDominantColorHex;
    try {
      final boundary = _canvasBoundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary != null) {
        final image = await boundary.toImage(pixelRatio: 2.5);
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        if (byteData != null) {
          final pngBytes = byteData.buffer.asUint8List();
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
          await snapFile.writeAsBytes(pngBytes);
          snapshotPath = snapFile.path;

          // Extract dominant color whenever cover uses an uploaded image or PPT layers
          if (_fullCoverPath != null || _layers.isNotEmpty) {
            dominantHex =
                await DominantColorExtractor.extractHexFromImageBytes(pngBytes) ??
                    dominantHex;
          } else {
            dominantHex = null;
          }
        }
      }
    } catch (_) {
      // Live layers & JSON are still preserved even if snapshot fails
    }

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
      coverDominantColorHex: dominantHex,
      clearCoverDominantColor: dominantHex == null,
      spineColorHex: _spineColorHex,
      clearSpineColor: _spineColorHex == null,
      spineImagePath: _spineImagePath,
      clearSpineImage: _spineImagePath == null,
      backCoverColorHex: _backCoverColorHex,
      clearBackCoverColor: _backCoverColorHex == null,
      backCoverImagePath: _backCoverImagePath,
      clearBackCoverImage: _backCoverImagePath == null,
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
          title: const Text('装帧与封面'),
          actions: [
            IconButton(
              tooltip: '3D 预览',
              icon: const Icon(Icons.view_in_ar_rounded, size: 21),
              onPressed: _openLive3DPreview,
            ),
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
                    : const Text('保存'),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            // Face Switcher: 封面 | 书脊 | 封底
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 4, 24, 8),
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: WoodTokens.surfaceFor(skin),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: WoodTokens.dividerFor(skin)),
                ),
                child: Row(
                  children: [
                    _buildFaceTab(0, '封面', skin),
                    _buildFaceTab(1, '书脊', skin),
                    _buildFaceTab(2, '封底', skin),
                  ],
                ),
              ),
            ),

            // Stage (IndexedStack keeps front cover boundary mounted for clean snapshot on save)
            Expanded(
              child: IndexedStack(
                index: _activeFaceIndex,
                children: [
                  // 0: Front Cover PPT Canvas
                  GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onTap: () => setState(() => _selectedLayerId = null),
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 36,
                          vertical: 10,
                        ),
                        child: _buildInteractiveCanvas(),
                      ),
                    ),
                  ),
                  // 1: Spine Preview
                  _buildSpinePreviewStage(skin, theme),
                  // 2: Back Cover Preview
                  _buildBackCoverPreviewStage(skin, theme),
                ],
              ),
            ),

            // Selected layer PPT fine-tune inspector (Front Cover only)
            if (_activeFaceIndex == 0 && selected != null)
              _buildSelectedLayerBar(selected, theme, skin),

            // Contextual bottom dock per face
            Container(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              decoration: BoxDecoration(
                color: WoodTokens.cardFor(skin),
                border: Border(
                  top: BorderSide(color: WoodTokens.dividerFor(skin)),
                ),
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(22)),
              ),
              child: SafeArea(
                top: false,
                child: _activeFaceIndex == 0
                    ? _buildFrontCoverDock(theme)
                    : (_activeFaceIndex == 1
                        ? _buildSpineDock(theme)
                        : _buildBackCoverDock(theme)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFaceTab(int idx, String label, PaperSkin skin) {
    final selected = _activeFaceIndex == idx;
    return Expanded(
      child: GestureDetector(
        onTap: () => setState(() {
          _activeFaceIndex = idx;
          _selectedLayerId = null;
        }),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 160),
          padding: const EdgeInsets.symmetric(vertical: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? WoodTokens.cardFor(skin) : Colors.transparent,
            borderRadius: BorderRadius.circular(11),
            boxShadow: selected
                ? [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.06),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    ),
                  ]
                : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected
                  ? WoodTokens.accentTerracotta
                  : WoodTokens.subtleInkFor(skin),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFrontCoverDock(ThemeData theme) {
    return Column(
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
                onPressed: () => setState(() {
                  _fullCoverPath = null;
                  _coverDominantColorHex = null;
                }),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('恢复纯色底'),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildSpinePreviewStage(PaperSkin skin, ThemeData theme) {
    final baseColor = ColorUtils.fromHex(_effectiveSpineHex);
    final spineColor = _spineColorHex != null
        ? baseColor
        : Color.lerp(baseColor, Colors.black, 0.08)!;
    final textColor = ColorUtils.autoReadableTextColor(spineColor);
    final hasCustomImg = _spineImagePath != null &&
        _spineImagePath!.isNotEmpty &&
        File(_spineImagePath!).existsSync();
    final isAuto = _spineColorHex == null && !hasCustomImg;
    final chars = widget.book.title.trim().runes.map(String.fromCharCode).toList();
    final displayChars =
        chars.length > 11 ? [...chars.take(10), '…'] : chars;

    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 72,
            height: 288,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              boxShadow: [
                BoxShadow(
                  color: const Color(0xFF4A3828).withValues(alpha: 0.24),
                  blurRadius: 18,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: hasCustomImg
                  ? Image.file(File(_spineImagePath!), fit: BoxFit.cover)
                  : Container(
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
                      ),
                      padding: const EdgeInsets.symmetric(
                        vertical: 16,
                        horizontal: 6,
                      ),
                      child: Column(
                        children: [
                          Text(
                            '01',
                            style: TextStyle(
                              color: textColor.withValues(alpha: 0.78),
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            width: 34,
                            height: 1,
                            color: textColor.withValues(alpha: 0.2),
                          ),
                          const SizedBox(height: 12),
                          Expanded(
                            child: Center(
                              child: Text(
                                displayChars.join('\n'),
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: textColor.withValues(alpha: 0.94),
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w600,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ),
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: textColor.withValues(alpha: 0.55),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
            decoration: BoxDecoration(
              color: WoodTokens.surfaceFor(skin),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (!hasCustomImg) ...[
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      color: spineColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: WoodTokens.dividerFor(skin)),
                    ),
                  ),
                  const SizedBox(width: 7),
                ],
                Text(
                  hasCustomImg
                      ? '自定义书脊图片'
                      : (isAuto ? '自动跟随封面主色调' : '自定义书脊颜色'),
                  style: theme.textTheme.bodySmall,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSpineDock(ThemeData theme) {
    final isCustomized = _spineColorHex != null || _spineImagePath != null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _CoverToolButton(
          icon: Icons.palette_outlined,
          label: '书脊颜色',
          onTap: _pickSpineColor,
        ),
        _CoverToolButton(
          icon: Icons.image_outlined,
          label: _spineImagePath == null ? '上传书脊图' : '更换书脊图',
          highlight: true,
          onTap: _uploadSpineImage,
        ),
        _CoverToolButton(
          icon: Icons.auto_awesome_outlined,
          label: isCustomized ? '恢复跟随封面' : '已跟随封面',
          onTap: () => setState(() {
            _spineColorHex = null;
            _spineImagePath = null;
          }),
        ),
      ],
    );
  }

  Widget _buildBackCoverPreviewStage(PaperSkin skin, ThemeData theme) {
    final backBase = ColorUtils.fromHex(_effectiveBackHex);
    final backColor = _backCoverColorHex != null
        ? backBase
        : Color.lerp(backBase, Colors.black, 0.03)!;
    final textColor = ColorUtils.autoReadableTextColor(backColor);
    final hasCustomImg = _backCoverImagePath != null &&
        _backCoverImagePath!.isNotEmpty &&
        File(_backCoverImagePath!).existsSync();
    final isAuto = _backCoverColorHex == null && !hasCustomImg;

    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 42, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: AspectRatio(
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
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(14),
                    child: hasCustomImg
                        ? Image.file(
                            File(_backCoverImagePath!),
                            fit: BoxFit.cover,
                          )
                        : Container(
                            padding: const EdgeInsets.all(24),
                            color: backColor,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  widget.book.title,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: textColor,
                                    fontSize: 18,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  widget.book.synopsis.trim().isNotEmpty
                                      ? widget.book.synopsis.trim()
                                      : (widget.book.authorName.trim().isEmpty
                                          ? 'WoodQuill'
                                          : widget.book.authorName.trim()),
                                  textAlign: TextAlign.center,
                                  maxLines: 6,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: textColor.withValues(alpha: 0.78),
                                    fontSize: 13,
                                    height: 1.6,
                                  ),
                                ),
                                const Spacer(),
                                Text(
                                  CjkWordCounter.formatCompact(
                                    widget.book.totalWordCount,
                                  ),
                                  style: TextStyle(
                                    color: textColor.withValues(alpha: 0.65),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
              decoration: BoxDecoration(
                color: WoodTokens.surfaceFor(skin),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (!hasCustomImg) ...[
                    Container(
                      width: 12,
                      height: 12,
                      decoration: BoxDecoration(
                        color: backColor,
                        shape: BoxShape.circle,
                        border: Border.all(color: WoodTokens.dividerFor(skin)),
                      ),
                    ),
                    const SizedBox(width: 7),
                  ],
                  Text(
                    hasCustomImg
                        ? '自定义封底图片'
                        : (isAuto ? '自动跟随封面主色调' : '自定义封底颜色'),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBackCoverDock(ThemeData theme) {
    final isCustomized =
        _backCoverColorHex != null || _backCoverImagePath != null;
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceAround,
      children: [
        _CoverToolButton(
          icon: Icons.palette_outlined,
          label: '封底颜色',
          onTap: _pickBackColor,
        ),
        _CoverToolButton(
          icon: Icons.image_outlined,
          label: _backCoverImagePath == null ? '上传封底图' : '更换封底图',
          highlight: true,
          onTap: _uploadBackImage,
        ),
        _CoverToolButton(
          icon: Icons.auto_awesome_outlined,
          label: isCustomized ? '恢复跟随封面' : '已跟随封面',
          onTap: () => setState(() {
            _backCoverColorHex = null;
            _backCoverImagePath = null;
          }),
        ),
      ],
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
              Text('图片图层', style: theme.textTheme.bodySmall),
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
