import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/cjk_word_counter.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/rich_text_models.dart';
import '../../providers/app_providers.dart';

/// Unified minimalist 3-tab right side drawer inside PaperEditorScreen:
/// [ 设定 | 留存 | 版本 ]
class EditorSidePanel extends ConsumerStatefulWidget {
  const EditorSidePanel({
    super.key,
    required this.bookId,
    required this.chapterId,
    required this.initialTab,
    required this.currentVersionId,
    required this.onInsertClipboxItem,
    required this.onSwitchVersion,
    required this.onForkCurrentVersion,
    required this.onCreateBlankVersion,
    required this.onPromoteVersionToMain,
    required this.onRenameVersion,
    required this.onDeleteVersion,
    required this.onOpenCompareVersions,
  });

  final String bookId;
  final String chapterId;
  final int initialTab; // 0: 设定, 1: 留存, 2: 版本
  final String? currentVersionId;

  final void Function(ClipboxItem item) onInsertClipboxItem;
  final Future<void> Function(ChapterVersion version) onSwitchVersion;
  final Future<void> Function() onForkCurrentVersion;
  final Future<void> Function() onCreateBlankVersion;
  final Future<void> Function(ChapterVersion version) onPromoteVersionToMain;
  final Future<void> Function(ChapterVersion version) onRenameVersion;
  final Future<void> Function(ChapterVersion version) onDeleteVersion;
  final Future<void> Function(List<ChapterVersion> versions) onOpenCompareVersions;

  @override
  ConsumerState<EditorSidePanel> createState() => _EditorSidePanelState();
}

class _EditorSidePanelState extends ConsumerState<EditorSidePanel> {
  late int _tabIndex;
  String _codexQuery = '';
  CodexEntry? _expandedCodex;
  bool _clipboxChapterOnly = true; // true: 本章留存, false: 全书留存

  @override
  void initState() {
    super.initState();
    _tabIndex = widget.initialTab.clamp(0, 2);
  }

  Future<void> _addOrEditClipboxItem({ClipboxItem? existing}) async {
    final ctrl = TextEditingController(text: existing?.plainText ?? '');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? '新建留存' : '编辑留存'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          maxLines: 6,
          minLines: 3,
          decoration: const InputDecoration(
            hintText: '写下备用句子或片段…',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: WoodTokens.accentTerracotta,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('保存'),
          ),
        ],
      ),
    );

    final text = ctrl.text.trim();
    ctrl.dispose();
    if (ok != true || text.isEmpty) return;

    final repo = ref.read(repositoryProvider);
    final delta = RichDocument.fromPlainText(text).toDeltaJson();
    if (existing == null) {
      await repo.createClipboxItem(
        bookId: widget.bookId,
        chapterId: _clipboxChapterOnly ? widget.chapterId : null,
        contentDeltaJson: delta,
        plainText: text,
      );
    } else {
      await repo.updateClipboxItem(
        existing.copyWith(
          contentDeltaJson: delta,
          plainText: text,
        ),
      );
    }
    triggerDataRefresh(ref);
  }

  @override
  Widget build(BuildContext context) {
    final skin = ref.watch(appSettingsProvider).paperSkin;
    final theme = Theme.of(context);
    final cardBg = WoodTokens.cardFor(skin);
    final surfaceBg = WoodTokens.surfaceFor(skin);
    final border = WoodTokens.dividerFor(skin);

    return Drawer(
      width: MediaQuery.of(context).size.width * 0.84,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(left: Radius.circular(24)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            // Clean 3-tab header bar
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 8, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(
                        color: surfaceBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          _SideTabButton(
                            label: '设定',
                            selected: _tabIndex == 0,
                            activeBg: cardBg,
                            onTap: () => setState(() => _tabIndex = 0),
                          ),
                          _SideTabButton(
                            label: '留存',
                            selected: _tabIndex == 1,
                            activeBg: cardBg,
                            onTap: () => setState(() => _tabIndex = 1),
                          ),
                          _SideTabButton(
                            label: '版本',
                            selected: _tabIndex == 2,
                            activeBg: cardBg,
                            onTap: () => setState(() => _tabIndex = 2),
                          ),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: border),
            Expanded(
              child: IndexedStack(
                index: _tabIndex,
                children: [
                  _buildCodexTab(skin, theme, cardBg, surfaceBg, border),
                  _buildClipboxTab(skin, theme, cardBg, surfaceBg, border),
                  _buildVersionsTab(skin, theme, cardBg, surfaceBg, border),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 0: Codex (设定)
  // ---------------------------------------------------------------------------

  Widget _buildCodexTab(
    PaperSkin skin,
    ThemeData theme,
    Color cardBg,
    Color surfaceBg,
    Color border,
  ) {
    final codexAsync = ref.watch(codexEntriesProvider(widget.bookId));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
          child: TextField(
            onChanged: (v) => setState(() => _codexQuery = v.trim()),
            decoration: const InputDecoration(
              hintText: '搜索角色、背景…',
              prefixIcon: Icon(Icons.search_rounded, size: 19),
              isDense: true,
            ),
          ),
        ),
        Expanded(
          child: codexAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('加载失败：$e')),
            data: (entries) {
              final filtered = entries.where((e) {
                if (_codexQuery.isEmpty) return true;
                final q = _codexQuery.toLowerCase();
                return e.title.toLowerCase().contains(q) ||
                    e.subtitle.toLowerCase().contains(q) ||
                    e.plainText.toLowerCase().contains(q);
              }).toList();

              if (filtered.isEmpty) {
                return Center(
                  child: Text(
                    entries.isEmpty ? '暂无设定' : '无匹配结果',
                    style: theme.textTheme.bodySmall,
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 20),
                itemCount: filtered.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final entry = filtered[i];
                  final expanded = _expandedCodex?.id == entry.id;
                  return GestureDetector(
                    onTap: () => setState(() {
                      _expandedCodex = expanded ? null : entry;
                    }),
                    child: Container(
                      padding: const EdgeInsets.all(13),
                      decoration: BoxDecoration(
                        color: surfaceBg.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: entry.isPinned
                              ? WoodTokens.woodBirchLight
                              : border,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: WoodTokens.accentTerracottaSoft,
                                  borderRadius: BorderRadius.circular(8),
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
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  entry.title,
                                  style: theme.textTheme.titleMedium,
                                ),
                              ),
                            ],
                          ),
                          if (entry.subtitle.trim().isNotEmpty) ...[
                            const SizedBox(height: 4),
                            Text(entry.subtitle, style: theme.textTheme.bodySmall),
                          ],
                          if (entry.attributes.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 6,
                              runSpacing: 5,
                              children: entry.attributes.map((a) {
                                return Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cardBg,
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text(
                                    a.key.isEmpty ? a.value : '${a.key}：${a.value}',
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 11.5,
                                    ),
                                  ),
                                );
                              }).toList(),
                            ),
                          ],
                          if (entry.plainText.trim().isNotEmpty) ...[
                            const SizedBox(height: 8),
                            Text(
                              entry.plainText.trim(),
                              maxLines: expanded ? null : 3,
                              overflow: expanded
                                  ? TextOverflow.visible
                                  : TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontSize: 13,
                                height: 1.55,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 1: Clipbox (留存匣 / 剪贴簿)
  // ---------------------------------------------------------------------------

  Widget _buildClipboxTab(
    PaperSkin skin,
    ThemeData theme,
    Color cardBg,
    Color surfaceBg,
    Color border,
  ) {
    final itemsAsync = _clipboxChapterOnly
        ? ref.watch(
            clipboxChapterProvider(
              (bookId: widget.bookId, chapterId: widget.chapterId),
            ),
          )
        : ref.watch(clipboxBookProvider(widget.bookId));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 8),
          child: Row(
            children: [
              ChoiceChip(
                label: const Text('本章', style: TextStyle(fontSize: 12.5)),
                selected: _clipboxChapterOnly,
                selectedColor: WoodTokens.accentTerracottaSoft,
                onSelected: (_) => setState(() => _clipboxChapterOnly = true),
              ),
              const SizedBox(width: 8),
              ChoiceChip(
                label: const Text('全书', style: TextStyle(fontSize: 12.5)),
                selected: !_clipboxChapterOnly,
                selectedColor: WoodTokens.accentTerracottaSoft,
                onSelected: (_) => setState(() => _clipboxChapterOnly = false),
              ),
              const Spacer(),
              FilledButton.tonalIcon(
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () => _addOrEditClipboxItem(),
                icon: const Icon(Icons.add_rounded, size: 16),
                label: const Text('新建', style: TextStyle(fontSize: 12.5)),
              ),
            ],
          ),
        ),
        Expanded(
          child: itemsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('加载失败：$e')),
            data: (items) {
              if (items.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      '暂无留存内容\n选中正文句子点「留存」，或点右上角新建',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
                    ),
                  ),
                );
              }

              return ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                itemCount: items.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final item = items[i];
                  return Container(
                    padding: const EdgeInsets.fromLTRB(13, 12, 10, 8),
                    decoration: BoxDecoration(
                      color: surfaceBg.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: item.isPinned ? WoodTokens.woodBirchLight : border,
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        InkWell(
                          onTap: () => _addOrEditClipboxItem(existing: item),
                          child: Text(
                            item.plainText,
                            maxLines: 6,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontSize: 13.5,
                              height: 1.6,
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            TextButton.icon(
                              style: TextButton.styleFrom(
                                foregroundColor: WoodTokens.accentTerracotta,
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                minimumSize: const Size(0, 32),
                              ),
                              onPressed: () {
                                Navigator.pop(context);
                                widget.onInsertClipboxItem(item);
                              },
                              icon: const Icon(Icons.input_rounded, size: 15),
                              label: const Text('插入', style: TextStyle(fontSize: 12.5)),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(horizontal: 8),
                                minimumSize: const Size(0, 32),
                              ),
                              onPressed: () {
                                Clipboard.setData(
                                  ClipboardData(text: item.plainText),
                                );
                                ScaffoldMessenger.of(context).showSnackBar(
                                  const SnackBar(content: Text('已复制')),
                                );
                              },
                              child: const Text('复制', style: TextStyle(fontSize: 12.5)),
                            ),
                            const Spacer(),
                            IconButton(
                              tooltip: item.isPinned ? '取消置顶' : '置顶',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                item.isPinned
                                    ? Icons.push_pin_rounded
                                    : Icons.push_pin_outlined,
                                size: 16,
                                color: item.isPinned
                                    ? WoodTokens.woodOakWarm
                                    : WoodTokens.subtleInkFor(skin),
                              ),
                              onPressed: () async {
                                await ref
                                    .read(repositoryProvider)
                                    .updateClipboxItem(
                                      item.copyWith(isPinned: !item.isPinned),
                                    );
                                triggerDataRefresh(ref);
                              },
                            ),
                            IconButton(
                              tooltip: '删除',
                              visualDensity: VisualDensity.compact,
                              icon: Icon(
                                Icons.delete_outline_rounded,
                                size: 16,
                                color: WoodTokens.subtleInkFor(skin),
                              ),
                              onPressed: () async {
                                await ref
                                    .read(repositoryProvider)
                                    .deleteClipboxItem(item.id);
                                triggerDataRefresh(ref);
                              },
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Tab 2: Parallel Chapter Versions (多版本 / 图层分叉)
  // ---------------------------------------------------------------------------

  Widget _buildVersionsTab(
    PaperSkin skin,
    ThemeData theme,
    Color cardBg,
    Color surfaceBg,
    Color border,
  ) {
    final versionsAsync = ref.watch(chapterVersionsProvider(widget.chapterId));

    return versionsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('加载失败：$e')),
      data: (versions) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: WoodTokens.accentTerracotta,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => widget.onForkCurrentVersion(),
                    icon: const Icon(Icons.copy_all_rounded, size: 16),
                    label: const Text('复制分叉', style: TextStyle(fontSize: 12.5)),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 11,
                        vertical: 8,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    onPressed: () => widget.onCreateBlankVersion(),
                    icon: const Icon(Icons.note_add_outlined, size: 16),
                    label: const Text('空白版本', style: TextStyle(fontSize: 12.5)),
                  ),
                  if (versions.length >= 2)
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 11,
                          vertical: 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                      ),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onOpenCompareVersions(versions);
                      },
                      icon: const Icon(Icons.compare_arrows_rounded, size: 16),
                      label: const Text('对比差异', style: TextStyle(fontSize: 12.5)),
                    ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(14, 2, 14, 24),
                itemCount: versions.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final v = versions[i];
                  final isEditingNow = v.id == widget.currentVersionId;
                  return InkWell(
                    borderRadius: BorderRadius.circular(14),
                    onTap: () async {
                      Navigator.pop(context);
                      if (!isEditingNow) {
                        await widget.onSwitchVersion(v);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.fromLTRB(13, 12, 6, 12),
                      decoration: BoxDecoration(
                        color: surfaceBg.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: isEditingNow
                              ? WoodTokens.accentTerracotta
                              : border,
                          width: isEditingNow ? 1.8 : 1,
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        v.name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.titleMedium,
                                      ),
                                    ),
                                    if (v.isActive) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 6,
                                          vertical: 1.5,
                                        ),
                                        decoration: BoxDecoration(
                                          color: WoodTokens.accentTerracottaSoft,
                                          borderRadius: BorderRadius.circular(6),
                                        ),
                                        child: const Text(
                                          '主稿',
                                          style: TextStyle(
                                            fontSize: 10.5,
                                            color: WoodTokens.accentTerracotta,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                    ],
                                    if (isEditingNow) ...[
                                      const SizedBox(width: 6),
                                      Text(
                                        '当前',
                                        style: TextStyle(
                                          fontSize: 11,
                                          color: WoodTokens.statusMatcha,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ],
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '${v.wordCount} 字 · ${CjkWordCounter.formatRelativeTime(v.updatedAt)}',
                                  style: theme.textTheme.bodySmall,
                                ),
                                if (v.plainText.trim().isNotEmpty) ...[
                                  const SizedBox(height: 5),
                                  Text(
                                    v.plainText.replaceAll('\n', ' ').trim(),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                          PopupMenuButton<String>(
                            icon: const Icon(Icons.more_vert_rounded, size: 18),
                            onSelected: (act) async {
                              if (act == 'promote') {
                                await widget.onPromoteVersionToMain(v);
                              } else if (act == 'rename') {
                                await widget.onRenameVersion(v);
                              } else if (act == 'delete') {
                                await widget.onDeleteVersion(v);
                              }
                            },
                            itemBuilder: (_) => [
                              if (!v.isActive)
                                const PopupMenuItem(
                                  value: 'promote',
                                  child: Text('设为主稿'),
                                ),
                              const PopupMenuItem(
                                value: 'rename',
                                child: Text('重命名'),
                              ),
                              if (versions.length > 1)
                                const PopupMenuItem(
                                  value: 'delete',
                                  child: Text('删除'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        );
      },
    );
  }
}

class _SideTabButton extends StatelessWidget {
  const _SideTabButton({
    required this.label,
    required this.selected,
    required this.activeBg,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final Color activeBg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 7),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: selected ? activeBg : Colors.transparent,
            borderRadius: BorderRadius.circular(9),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              color: selected
                  ? WoodTokens.accentTerracotta
                  : Theme.of(context).textTheme.bodySmall?.color,
            ),
          ),
        ),
      ),
    );
  }
}
