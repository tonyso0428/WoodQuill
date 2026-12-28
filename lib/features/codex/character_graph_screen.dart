import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../domain/models/entities.dart';
import '../../providers/app_providers.dart';
import 'codex_editor_screen.dart';

/// Palette of calm warm Morandi edge colors for character relations.
const List<String> kRelationColorPalette = [
  '#9C7A5B', // 暖胡桃
  '#C96F53', // 暖陶红
  '#7D967E', // 抹茶绿
  '#7C95A8', // 雾霾蓝
  '#A5879E', // 烟紫灰
  '#B8955A', // 琥珀金
];

const List<String> kRelationPresetLabels = [
  '朋友',
  '恋人',
  '家人',
  '师徒',
  '搭档',
  '对手',
  '上下级',
];

/// Interactive editable Character Relationship Graph canvas.
/// Users can pan/zoom the board, drag character nodes to rearrange them
/// (persisted to SQLite), tap any relation pill to edit/delete it, or add
/// new relationships directly on the canvas.
class CharacterGraphScreen extends ConsumerStatefulWidget {
  const CharacterGraphScreen({
    super.key,
    required this.bookId,
    required this.bookTitle,
  });

  final String bookId;
  final String bookTitle;

  @override
  ConsumerState<CharacterGraphScreen> createState() =>
      _CharacterGraphScreenState();
}

class _CharacterGraphScreenState extends ConsumerState<CharacterGraphScreen> {
  static const double _boardSize = 1400.0;
  static const Offset _boardCenter = Offset(_boardSize / 2, _boardSize / 2);
  static const double _nodeRadius = 34.0;

  final TransformationController _transformCtrl = TransformationController();
  final Map<String, Offset> _positions = {};
  bool _hasCenteredViewport = false;

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _syncPositions(List<CodexEntry> characters) {
    final activeIds = characters.map((c) => c.id).toSet();
    _positions.removeWhere((id, _) => !activeIds.contains(id));

    final unpositioned = <CodexEntry>[];
    for (final c in characters) {
      if (_positions.containsKey(c.id)) continue;
      if (c.graphX != null && c.graphY != null) {
        _positions[c.id] = Offset(
          c.graphX!.clamp(80.0, _boardSize - 80.0),
          c.graphY!.clamp(80.0, _boardSize - 80.0),
        );
      } else {
        unpositioned.add(c);
      }
    }

    if (unpositioned.isNotEmpty) {
      final total = characters.length;
      final radius = (150.0 + total * 16.0).clamp(150.0, 320.0);
      for (var i = 0; i < characters.length; i++) {
        final c = characters[i];
        if (_positions.containsKey(c.id)) continue;
        final angle = -math.pi / 2 + (2 * math.pi * i / math.max(1, total));
        _positions[c.id] = Offset(
          _boardCenter.dx + math.cos(angle) * radius,
          _boardCenter.dy + math.sin(angle) * radius,
        );
      }
    }
  }

  void _centerViewportIfNeeded(Size viewportSize) {
    if (_hasCenteredViewport || viewportSize.isEmpty) return;
    _hasCenteredViewport = true;
    final dx = viewportSize.width / 2 - _boardCenter.dx;
    final dy = viewportSize.height / 2 - _boardCenter.dy;
    _transformCtrl.value = Matrix4.identity()..translateByDouble(dx, dy, 0, 1);
  }

  Future<void> _autoLayout(List<CodexEntry> characters) async {
    if (characters.isEmpty) return;
    final radius = (155.0 + characters.length * 18.0).clamp(155.0, 340.0);
    final repo = ref.read(repositoryProvider);
    setState(() {
      for (var i = 0; i < characters.length; i++) {
        final angle =
            -math.pi / 2 + (2 * math.pi * i / math.max(1, characters.length));
        _positions[characters[i].id] = Offset(
          _boardCenter.dx + math.cos(angle) * radius,
          _boardCenter.dy + math.sin(angle) * radius,
        );
      }
    });
    for (final c in characters) {
      final pos = _positions[c.id]!;
      await repo.updateCodexGraphPosition(c.id, pos.dx, pos.dy);
    }
    triggerDataRefresh(ref);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已重新排布人物位置')),
      );
    }
  }

  Future<void> _showRelationDialog(
    List<CodexEntry> characters, {
    CharacterRelation? existing,
    String? preselectedSourceId,
  }) async {
    if (characters.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('至少需要两位人物才能建立关系')),
      );
      return;
    }

    String sourceId = existing?.sourceEntryId ??
        preselectedSourceId ??
        characters.first.id;
    String targetId = existing?.targetEntryId ??
        characters
            .firstWhere((c) => c.id != sourceId, orElse: () => characters.last)
            .id;
    if (sourceId == targetId) {
      targetId = characters.firstWhere((c) => c.id != sourceId).id;
    }

    final labelCtrl = TextEditingController(text: existing?.label ?? '');
    String colorHex = existing?.colorHex ?? kRelationColorPalette.first;
    bool isBidirectional = existing?.isBidirectional ?? false;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          return AlertDialog(
            title: Text(existing == null ? '添加人物关系' : '编辑人物关系'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: sourceId,
                    decoration: const InputDecoration(labelText: '人物 A'),
                    items: characters
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(c.title, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v == null) return;
                      setDialogState(() {
                        sourceId = v;
                        if (targetId == sourceId) {
                          targetId = characters
                              .firstWhere((c) => c.id != sourceId)
                              .id;
                        }
                      });
                    },
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<String>(
                    initialValue: targetId,
                    decoration: const InputDecoration(labelText: '人物 B'),
                    items: characters
                        .where((c) => c.id != sourceId)
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(c.title, overflow: TextOverflow.ellipsis),
                          ),
                        )
                        .toList(),
                    onChanged: (v) {
                      if (v != null) setDialogState(() => targetId = v);
                    },
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: labelCtrl,
                    decoration: const InputDecoration(
                      labelText: '关系名称',
                      hintText: '如：青梅竹马 / 师徒 / 搭档',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: kRelationPresetLabels.map((preset) {
                      return ActionChip(
                        label: Text(preset, style: const TextStyle(fontSize: 12)),
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          labelCtrl.text = preset;
                        },
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeTrackColor: WoodTokens.accentTerracotta,
                    title: const Text('双向关系'),
                    value: isBidirectional,
                    onChanged: (v) =>
                        setDialogState(() => isBidirectional = v),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: kRelationColorPalette.map((hex) {
                      final selected = colorHex == hex;
                      return Padding(
                        padding: const EdgeInsets.only(right: 10),
                        child: GestureDetector(
                          onTap: () => setDialogState(() => colorHex = hex),
                          child: Container(
                            width: 26,
                            height: 26,
                            decoration: BoxDecoration(
                              color: WoodTokens.fromHex(hex),
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: selected
                                    ? WoodTokens.inkEspresso
                                    : Colors.transparent,
                                width: 2.2,
                              ),
                            ),
                            child: selected
                                ? const Icon(
                                    Icons.check,
                                    size: 14,
                                    color: Colors.white,
                                  )
                                : null,
                          ),
                        ),
                      );
                    }).toList(),
                  ),
                ],
              ),
            ),
            actions: [
              if (existing != null)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: const Color(0xFFB84A39),
                  ),
                  onPressed: () => Navigator.pop(ctx, 'delete'),
                  child: const Text('删除'),
                ),
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('取消'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: WoodTokens.accentTerracotta,
                ),
                onPressed: () => Navigator.pop(ctx, 'save'),
                child: const Text('保存'),
              ),
            ],
          );
        },
      ),
    );

    final label = labelCtrl.text.trim();
    labelCtrl.dispose();

    if (action == null) return;
    final repo = ref.read(repositoryProvider);

    if (action == 'delete' && existing != null) {
      await repo.deleteCharacterRelation(existing.id);
      triggerDataRefresh(ref);
      return;
    }

    if (action == 'save') {
      if (existing == null) {
        await repo.createCharacterRelation(
          bookId: widget.bookId,
          sourceEntryId: sourceId,
          targetEntryId: targetId,
          label: label.isEmpty ? '相关' : label,
          colorHex: colorHex,
          isBidirectional: isBidirectional,
        );
      } else {
        await repo.updateCharacterRelation(
          existing.copyWith(
            sourceEntryId: sourceId,
            targetEntryId: targetId,
            label: label.isEmpty ? '相关' : label,
            colorHex: colorHex,
            isBidirectional: isBidirectional,
          ),
        );
      }
      triggerDataRefresh(ref);
    }
  }

  void _openNodeSheet(
    CodexEntry character,
    List<CodexEntry> allCharacters,
    List<CharacterRelation> allRelations,
  ) {
    final related = allRelations
        .where(
          (r) =>
              r.sourceEntryId == character.id ||
              r.targetEntryId == character.id,
        )
        .toList();
    final charMap = {for (final c in allCharacters) c.id: c};

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(character.title, style: theme.textTheme.titleLarge),
                        if (character.subtitle.trim().isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            character.subtitle.trim(),
                            style: theme.textTheme.bodySmall,
                          ),
                        ],
                      ],
                    ),
                  ),
                  FilledButton.tonal(
                    onPressed: () {
                      Navigator.pop(ctx);
                      Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => CodexEditorScreen(
                            bookId: widget.bookId,
                            existingEntry: character,
                          ),
                        ),
                      );
                    },
                    child: const Text('编辑角色'),
                  ),
                ],
              ),
              if (related.isNotEmpty) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: related.map((rel) {
                    final isSource = rel.sourceEntryId == character.id;
                    final other = charMap[
                        isSource ? rel.targetEntryId : rel.sourceEntryId];
                    final arrow = rel.isBidirectional
                        ? '↔'
                        : (isSource ? '→' : '←');
                    return ActionChip(
                      avatar: CircleAvatar(
                        backgroundColor: WoodTokens.fromHex(rel.colorHex),
                        radius: 5,
                      ),
                      label: Text(
                        '${rel.label} $arrow ${other?.title ?? '未知'}',
                        style: const TextStyle(fontSize: 12.5),
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _showRelationDialog(allCharacters, existing: rel);
                      },
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: WoodTokens.accentTerracotta,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  onPressed: () {
                    Navigator.pop(ctx);
                    _showRelationDialog(
                      allCharacters,
                      preselectedSourceId: character.id,
                    );
                  },
                  icon: const Icon(Icons.add_link_rounded, size: 18),
                  label: const Text('为该角色添加关系'),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  /// Computes edge control points so multiple edges between the same pair of
  /// characters curve cleanly apart instead of overlapping.
  List<_RenderedEdge> _buildEdges(List<CharacterRelation> relations) {
    final pairGroups = <String, List<CharacterRelation>>{};
    for (final r in relations) {
      if (!_positions.containsKey(r.sourceEntryId) ||
          !_positions.containsKey(r.targetEntryId)) {
        continue;
      }
      final ids = [r.sourceEntryId, r.targetEntryId]..sort();
      final key = '${ids[0]}|${ids[1]}';
      pairGroups.putIfAbsent(key, () => []).add(r);
    }

    final result = <_RenderedEdge>[];
    for (final group in pairGroups.values) {
      for (var i = 0; i < group.length; i++) {
        final r = group[i];
        final p1 = _positions[r.sourceEntryId]!;
        final p2 = _positions[r.targetEntryId]!;
        final mid = (p1 + p2) / 2;
        final delta = p2 - p1;
        final dist = delta.distance;
        final normal = dist > 0.001
            ? Offset(-delta.dy / dist, delta.dx / dist)
            : const Offset(0, -1);

        final curveIndex = i - (group.length - 1) / 2.0;
        final curveOffset = curveIndex * 54.0;
        final control = mid + normal * curveOffset;
        // Midpoint of quadratic Bezier at t = 0.5: 0.25*p1 + 0.5*control + 0.25*p2
        final labelPoint = p1 * 0.25 + control * 0.5 + p2 * 0.25;

        result.add(
          _RenderedEdge(
            relation: r,
            start: p1,
            end: p2,
            control: control,
            labelPoint: labelPoint,
          ),
        );
      }
    }
    return result;
  }

  @override
  Widget build(BuildContext context) {
    final skin = ref.watch(appSettingsProvider).paperSkin;
    final codexAsync = ref.watch(codexEntriesProvider(widget.bookId));
    final relationsAsync = ref.watch(characterRelationsProvider(widget.bookId));
    final theme = Theme.of(context);

    final characters = (codexAsync.valueOrNull ?? const <CodexEntry>[])
        .where((e) => e.category == CodexCategory.character)
        .toList();
    final relations =
        relationsAsync.valueOrNull ?? const <CharacterRelation>[];

    _syncPositions(characters);
    final renderedEdges = _buildEdges(relations);

    return PaperBackground(
      skin: skin,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('人物关系图'),
          actions: [
            if (characters.length >= 2)
              IconButton(
                tooltip: '添加关系',
                icon: const Icon(Icons.add_link_rounded),
                onPressed: () => _showRelationDialog(characters),
              ),
            if (characters.isNotEmpty)
              IconButton(
                tooltip: '整理排布',
                icon: const Icon(Icons.auto_fix_high_rounded, size: 20),
                onPressed: () => _autoLayout(characters),
              ),
            IconButton(
              tooltip: '新建人物',
              icon: const Icon(Icons.person_add_outlined, size: 20),
              onPressed: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CodexEditorScreen(
                      bookId: widget.bookId,
                      initialCategory: CodexCategory.character,
                    ),
                  ),
                );
              },
            ),
          ],
        ),
        body: characters.isEmpty
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('还没有人物设定', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 12),
                    FilledButton.icon(
                      style: FilledButton.styleFrom(
                        backgroundColor: WoodTokens.accentTerracotta,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CodexEditorScreen(
                              bookId: widget.bookId,
                              initialCategory: CodexCategory.character,
                            ),
                          ),
                        );
                      },
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('新建人物'),
                    ),
                  ],
                ),
              )
            : LayoutBuilder(
                builder: (ctx, constraints) {
                  _centerViewportIfNeeded(constraints.biggest);
                  return Stack(
                    children: [
                      InteractiveViewer(
                        transformationController: _transformCtrl,
                        constrained: false,
                        boundaryMargin: const EdgeInsets.all(240),
                        minScale: 0.45,
                        maxScale: 2.0,
                        child: SizedBox(
                          width: _boardSize,
                          height: _boardSize,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _RelationGraphPainter(
                                    edges: renderedEdges,
                                    nodeRadius: _nodeRadius,
                                    dotColor: skin == PaperSkin.night
                                        ? const Color(0xFF3A3530)
                                        : const Color(0xFFD9CBB8),
                                  ),
                                ),
                              ),
                              // Clickable edge label pills
                              for (final edge in renderedEdges)
                                Positioned(
                                  left: edge.labelPoint.dx - 60,
                                  top: edge.labelPoint.dy - 14,
                                  width: 120,
                                  child: Center(
                                    child: GestureDetector(
                                      onTap: () => _showRelationDialog(
                                        characters,
                                        existing: edge.relation,
                                      ),
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 9,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: WoodTokens.cardFor(skin),
                                          borderRadius:
                                              BorderRadius.circular(12),
                                          border: Border.all(
                                            color: WoodTokens.fromHex(
                                              edge.relation.colorHex,
                                            ),
                                            width: 1.2,
                                          ),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black
                                                  .withValues(alpha: 0.08),
                                              blurRadius: 4,
                                              offset: const Offset(0, 2),
                                            ),
                                          ],
                                        ),
                                        child: Text(
                                          edge.relation.label,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                            color: WoodTokens.fromHex(
                                              edge.relation.colorHex,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              // Draggable character nodes
                              for (final ch in characters)
                                _buildCharacterNode(
                                  ch,
                                  characters,
                                  relations,
                                  skin,
                                ),
                            ],
                          ),
                        ),
                      ),
                      Positioned(
                        left: 16,
                        bottom: 16,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: WoodTokens.cardFor(skin)
                                .withValues(alpha: 0.92),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: WoodTokens.dividerFor(skin),
                            ),
                          ),
                          child: Text(
                            '拖动人物调整位置 · 点击连线标签编辑关系',
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
      ),
    );
  }

  Widget _buildCharacterNode(
    CodexEntry character,
    List<CodexEntry> allCharacters,
    List<CharacterRelation> allRelations,
    PaperSkin skin,
  ) {
    final pos = _positions[character.id] ?? _boardCenter;
    final initial = character.title.trim().isNotEmpty
        ? character.title.trim().substring(0, 1)
        : '?';
    final nodeWidth = 104.0;
    final nodeHeight = 96.0;

    return Positioned(
      left: pos.dx - nodeWidth / 2,
      top: pos.dy - _nodeRadius,
      width: nodeWidth,
      height: nodeHeight,
      child: GestureDetector(
        onTap: () => _openNodeSheet(character, allCharacters, allRelations),
        onPanUpdate: (details) {
          final scale = _transformCtrl.value.getMaxScaleOnAxis();
          final next = pos + details.delta / (scale <= 0 ? 1.0 : scale);
          setState(() {
            _positions[character.id] = Offset(
              next.dx.clamp(70.0, _boardSize - 70.0),
              next.dy.clamp(70.0, _boardSize - 70.0),
            );
          });
        },
        onPanEnd: (_) async {
          final finalPos = _positions[character.id];
          if (finalPos == null) return;
          await ref
              .read(repositoryProvider)
              .updateCodexGraphPosition(character.id, finalPos.dx, finalPos.dy);
        },
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: _nodeRadius * 2,
              height: _nodeRadius * 2,
              decoration: BoxDecoration(
                color: WoodTokens.cardFor(skin),
                shape: BoxShape.circle,
                border: Border.all(
                  color: character.isPinned
                      ? WoodTokens.accentTerracotta
                      : WoodTokens.woodBirch,
                  width: character.isPinned ? 2.4 : 1.8,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(
                      alpha: skin == PaperSkin.night ? 0.35 : 0.12,
                    ),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              alignment: Alignment.center,
              child: Text(
                initial,
                style: TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w700,
                  color: WoodTokens.inkFor(skin),
                ),
              ),
            ),
            const SizedBox(height: 5),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: WoodTokens.surfaceFor(skin).withValues(alpha: 0.94),
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: WoodTokens.dividerFor(skin)),
              ),
              child: Text(
                character.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: WoodTokens.inkFor(skin),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RenderedEdge {
  const _RenderedEdge({
    required this.relation,
    required this.start,
    required this.end,
    required this.control,
    required this.labelPoint,
  });

  final CharacterRelation relation;
  final Offset start;
  final Offset end;
  final Offset control;
  final Offset labelPoint;
}

class _RelationGraphPainter extends CustomPainter {
  const _RelationGraphPainter({
    required this.edges,
    required this.nodeRadius,
    required this.dotColor,
  });

  final List<_RenderedEdge> edges;
  final double nodeRadius;
  final Color dotColor;

  @override
  void paint(Canvas canvas, Size size) {
    // Subtle dot grid
    final dotPaint = Paint()..color = dotColor;
    const step = 36.0;
    for (var x = step; x < size.width; x += step) {
      for (var y = step; y < size.height; y += step) {
        canvas.drawCircle(Offset(x, y), 1.1, dotPaint);
      }
    }

    for (final edge in edges) {
      final color = WoodTokens.fromHex(edge.relation.colorHex);
      final linePaint = Paint()
        ..color = color.withValues(alpha: 0.85)
        ..strokeWidth = 2.0
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round;

      final startTan = edge.control - edge.start;
      final endTan = edge.end - edge.control;
      final startDir = startTan.distance > 0.001
          ? startTan / startTan.distance
          : (edge.end - edge.start) /
              math.max(1.0, (edge.end - edge.start).distance);
      final endDir = endTan.distance > 0.001
          ? endTan / endTan.distance
          : (edge.end - edge.start) /
              math.max(1.0, (edge.end - edge.start).distance);

      final clippedStart = edge.start + startDir * (nodeRadius + 4);
      final clippedEnd = edge.end - endDir * (nodeRadius + 6);

      final path = Path()
        ..moveTo(clippedStart.dx, clippedStart.dy)
        ..quadraticBezierTo(
          edge.control.dx,
          edge.control.dy,
          clippedEnd.dx,
          clippedEnd.dy,
        );
      canvas.drawPath(path, linePaint);

      _drawArrowhead(canvas, clippedEnd, endDir, color);
      if (edge.relation.isBidirectional) {
        _drawArrowhead(canvas, clippedStart, -startDir, color);
      }
    }
  }

  void _drawArrowhead(Canvas canvas, Offset tip, Offset dir, Color color) {
    final angle = math.atan2(dir.dy, dir.dx);
    const arrowLen = 9.0;
    const arrowSpread = 0.45;
    final p1 = Offset(
      tip.dx - arrowLen * math.cos(angle - arrowSpread),
      tip.dy - arrowLen * math.sin(angle - arrowSpread),
    );
    final p2 = Offset(
      tip.dx - arrowLen * math.cos(angle + arrowSpread),
      tip.dy - arrowLen * math.sin(angle + arrowSpread),
    );
    final arrowPath = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..close();
    canvas.drawPath(arrowPath, Paint()..color = color);
  }

  @override
  bool shouldRepaint(covariant _RelationGraphPainter oldDelegate) => true;
}
