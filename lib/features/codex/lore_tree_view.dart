import 'package:flutter/material.dart';
import '../../core/theme/wood_tokens.dart';
import '../../domain/models/entities.dart';

/// Hierarchical tree view for Codex / Story Bible entries (e.g., organization
/// charts, faction ranks, world -> country -> city -> district).
class LoreTreeView extends StatefulWidget {
  const LoreTreeView({
    super.key,
    required this.entries,
    required this.skin,
    required this.onTapEntry,
    required this.onAddChildEntry,
  });

  final List<CodexEntry> entries;
  final PaperSkin skin;
  final ValueChanged<CodexEntry> onTapEntry;
  final ValueChanged<CodexEntry> onAddChildEntry;

  @override
  State<LoreTreeView> createState() => _LoreTreeViewState();
}

class _LoreTreeViewState extends State<LoreTreeView> {
  final Set<String> _collapsedIds = {};

  List<_FlattenedTreeNode> _buildFlattenedNodes() {
    final idSet = widget.entries.map((e) => e.id).toSet();
    final childrenMap = <String, List<CodexEntry>>{};
    final roots = <CodexEntry>[];

    for (final entry in widget.entries) {
      final pid = entry.parentId;
      if (pid == null || !idSet.contains(pid) || pid == entry.id) {
        roots.add(entry);
      } else {
        childrenMap.putIfAbsent(pid, () => []).add(entry);
      }
    }

    final result = <_FlattenedTreeNode>[];
    final visited = <String>{};

    void dfs(CodexEntry node, int depth, bool isLast, List<bool> ancestorHasMore) {
      if (visited.contains(node.id)) return;
      visited.add(node.id);
      final children = childrenMap[node.id] ?? const <CodexEntry>[];
      final collapsed = _collapsedIds.contains(node.id);

      result.add(
        _FlattenedTreeNode(
          entry: node,
          depth: depth,
          childCount: children.length,
          isCollapsed: collapsed,
          isLastSibling: isLast,
          ancestorHasMore: ancestorHasMore,
        ),
      );

      if (!collapsed && children.isNotEmpty) {
        for (var i = 0; i < children.length; i++) {
          dfs(
            children[i],
            depth + 1,
            i == children.length - 1,
            [...ancestorHasMore, !isLast],
          );
        }
      }
    }

    for (var i = 0; i < roots.length; i++) {
      dfs(roots[i], 0, i == roots.length - 1, const []);
    }

    // Safety fallback for any disconnected cyclic entries
    for (final e in widget.entries) {
      if (!visited.contains(e.id)) {
        dfs(e, 0, true, const []);
      }
    }

    return result;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final nodes = _buildFlattenedNodes();
    if (nodes.isEmpty) {
      return Center(
        child: Text('暂无设定', style: theme.textTheme.bodySmall),
      );
    }

    final lineColor = widget.skin == PaperSkin.night
        ? const Color(0xFF5A5148)
        : WoodTokens.woodBirch;

    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
      itemCount: nodes.length,
      itemBuilder: (ctx, i) {
        final node = nodes[i];
        final entry = node.entry;
        final indentWidth = node.depth * 22.0;

        return IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (node.depth > 0)
                SizedBox(
                  width: indentWidth,
                  child: CustomPaint(
                    painter: _TreeLinePainter(
                      depth: node.depth,
                      isLastSibling: node.isLastSibling,
                      ancestorHasMore: node.ancestorHasMore,
                      color: lineColor,
                    ),
                  ),
                ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () => widget.onTapEntry(entry),
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
                      decoration: BoxDecoration(
                        color: WoodTokens.cardFor(widget.skin),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: WoodTokens.dividerFor(widget.skin),
                        ),
                      ),
                      child: Row(
                        children: [
                          if (node.childCount > 0)
                            GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTap: () {
                                setState(() {
                                  if (node.isCollapsed) {
                                    _collapsedIds.remove(entry.id);
                                  } else {
                                    _collapsedIds.add(entry.id);
                                  }
                                });
                              },
                              child: Padding(
                                padding: const EdgeInsets.only(right: 6),
                                child: Icon(
                                  node.isCollapsed
                                      ? Icons.chevron_right_rounded
                                      : Icons.keyboard_arrow_down_rounded,
                                  size: 20,
                                  color: WoodTokens.subtleInkFor(widget.skin),
                                ),
                              ),
                            )
                          else
                            Padding(
                              padding: const EdgeInsets.only(left: 4, right: 10),
                              child: Container(
                                width: 6,
                                height: 6,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: WoodTokens.woodBirch,
                                ),
                              ),
                            ),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 1.5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: WoodTokens.accentTerracottaSoft,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        entry.category.label,
                                        style: const TextStyle(
                                          fontSize: 10.5,
                                          color: WoodTokens.accentTerracotta,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 7),
                                    Expanded(
                                      child: Text(
                                        entry.title,
                                        style: theme.textTheme.titleMedium
                                            ?.copyWith(fontSize: 14.5),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                    ),
                                    if (node.childCount > 0)
                                      Padding(
                                        padding: const EdgeInsets.only(left: 4),
                                        child: Text(
                                          '${node.childCount}',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(fontSize: 11),
                                        ),
                                      ),
                                  ],
                                ),
                                if (entry.subtitle.trim().isNotEmpty) ...[
                                  const SizedBox(height: 3),
                                  Text(
                                    entry.subtitle.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: '添加下级设定',
                            visualDensity: VisualDensity.compact,
                            icon: Icon(
                              Icons.add_circle_outline_rounded,
                              size: 19,
                              color: WoodTokens.subtleInkFor(widget.skin),
                            ),
                            onPressed: () => widget.onAddChildEntry(entry),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _FlattenedTreeNode {
  const _FlattenedTreeNode({
    required this.entry,
    required this.depth,
    required this.childCount,
    required this.isCollapsed,
    required this.isLastSibling,
    required this.ancestorHasMore,
  });

  final CodexEntry entry;
  final int depth;
  final int childCount;
  final bool isCollapsed;
  final bool isLastSibling;
  final List<bool> ancestorHasMore;
}

class _TreeLinePainter extends CustomPainter {
  const _TreeLinePainter({
    required this.depth,
    required this.isLastSibling,
    required this.ancestorHasMore,
    required this.color,
  });

  final int depth;
  final bool isLastSibling;
  final List<bool> ancestorHasMore;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    const colWidth = 22.0;
    final paint = Paint()
      ..color = color.withValues(alpha: 0.7)
      ..strokeWidth = 1.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;

    // Ancestor continuation lines
    for (var level = 1; level < depth; level++) {
      if (level < ancestorHasMore.length && ancestorHasMore[level]) {
        final x = (level - 1) * colWidth + colWidth * 0.5;
        canvas.drawLine(Offset(x, 0), Offset(x, size.height), paint);
      }
    }

    // Current node L / T connector
    final x = (depth - 1) * colWidth + colWidth * 0.5;
    final midY = (size.height - 8) / 2;
    canvas.drawLine(
      Offset(x, 0),
      Offset(x, isLastSibling ? midY : size.height),
      paint,
    );
    canvas.drawLine(
      Offset(x, midY),
      Offset(depth * colWidth - 3, midY),
      paint,
    );
  }

  @override
  bool shouldRepaint(covariant _TreeLinePainter oldDelegate) =>
      depth != oldDelegate.depth ||
      isLastSibling != oldDelegate.isLastSibling ||
      color != oldDelegate.color;
}
