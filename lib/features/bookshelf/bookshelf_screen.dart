import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/cjk_word_counter.dart';
import '../../domain/models/entities.dart';
import '../../providers/app_providers.dart';
import '../cover/book_cover_view.dart';
import '../cover/cover_canvas_screen.dart';
import '../search/global_search_screen.dart';
import '../settings/settings_backup_view.dart';
import '../studio/work_studio_screen.dart';
import 'create_book_sheet.dart';

class BookshelfHomeScreen extends ConsumerStatefulWidget {
  const BookshelfHomeScreen({super.key});

  @override
  ConsumerState<BookshelfHomeScreen> createState() => _BookshelfHomeScreenState();
}

class _BookshelfHomeScreenState extends ConsumerState<BookshelfHomeScreen> {
  int _navIndex = 0;

  Future<void> _handleCreateBook() async {
    final res = await showCreateOrEditBookSheet(context);
    if (res == null) return;

    final created = await ref.read(repositoryProvider).createBook(
          title: res.title,
          authorName: res.authorName,
          synopsis: res.synopsis,
          serialStatus: res.serialStatus,
          coverColorHex: res.coverColorHex,
          coverTitleColorHex: res.coverTitleColorHex,
        );
    triggerDataRefresh(ref);

    if (!mounted) return;
    if (res.openCoverCanvasAfter) {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => CoverCanvasScreen(book: created)),
      );
    }
    if (mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => WorkStudioScreen(bookId: created.id),
        ),
      );
    }
  }

  Future<void> _showBookLongPressMenu(Book book) async {
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(height: 8),
            ListTile(
              leading: const Icon(Icons.palette_outlined,
                  color: WoodTokens.accentTerracotta),
              title: const Text('自定义封面画布（取色 / 上传封面 / PPT 拼贴）'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CoverCanvasScreen(book: book),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.edit_outlined),
              title: const Text('编辑书名、简介与状态'),
              onTap: () async {
                Navigator.pop(ctx);
                final res = await showCreateOrEditBookSheet(
                  context,
                  existingBook: book,
                );
                if (res == null) return;
                await ref.read(repositoryProvider).updateBook(
                      book.copyWith(
                        title: res.title,
                        authorName: res.authorName,
                        synopsis: res.synopsis,
                        serialStatus: res.serialStatus,
                        coverColorHex: res.coverColorHex,
                        coverTitleColorHex: res.coverTitleColorHex,
                        clearCoverSnapshot: true,
                      ),
                    );
                triggerDataRefresh(ref);
              },
            ),
            ListTile(
              leading: const Icon(Icons.file_download_outlined),
              title: const Text('汇出 DOCX / PDF / TXT'),
              onTap: () {
                Navigator.pop(ctx);
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => WorkStudioScreen(
                      bookId: book.id,
                      initialTabIndex: 2,
                    ),
                  ),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.inventory_2_outlined),
              title: const Text('移入归档 / 废纸篓'),
              onTap: () async {
                Navigator.pop(ctx);
                await ref
                    .read(repositoryProvider)
                    .setBookArchived(book.id, true);
                triggerDataRefresh(ref);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('已将《${book.title}》移入归档箱')),
                  );
                }
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _addQuickNoteDialog({QuickNote? existing}) async {
    final contentCtrl = TextEditingController(text: existing?.content ?? '');
    final tagCtrl = TextEditingController(text: existing?.tag ?? '');

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(existing == null ? '记下一条灵感碎片' : '编辑灵感便签'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: contentCtrl,
              autofocus: true,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: '突然想到的一句台词、一个画面或角色小癖好…',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: tagCtrl,
              decoration: const InputDecoration(
                labelText: '标签（可选）',
                hintText: '例如：台词 / 场景 / 脑洞',
              ),
            ),
          ],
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

    final text = contentCtrl.text.trim();
    final tag = tagCtrl.text.trim();
    contentCtrl.dispose();
    tagCtrl.dispose();

    if (ok != true || text.isEmpty) return;
    final repo = ref.read(repositoryProvider);
    if (existing == null) {
      await repo.createQuickNote(content: text, tag: tag);
    } else {
      await repo.updateQuickNote(
        QuickNote(
          id: existing.id,
          content: text,
          tag: tag,
          createdAt: existing.createdAt,
          updatedAt: DateTime.now(),
        ),
      );
    }
    triggerDataRefresh(ref);
  }

  Future<void> _promoteQuickNoteToCodex(QuickNote note, List<Book> books) async {
    if (books.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在书架创建一部作品，再将灵感转入其设定本')),
      );
      return;
    }
    final chosenBook = await showDialog<Book>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('将这条灵感转入哪部作品的设定本？'),
        children: books
            .map(
              (b) => SimpleDialogOption(
                onPressed: () => Navigator.pop(ctx, b),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text('《${b.title}》'),
                ),
              ),
            )
            .toList(),
      ),
    );
    if (chosenBook == null) return;

    await ref.read(repositoryProvider).createCodexEntry(
          bookId: chosenBook.id,
          category: CodexCategory.note,
          title: note.tag.isNotEmpty ? '${note.tag}灵感' : '随手灵感摘录',
          plainText: note.content,
        );
    triggerDataRefresh(ref);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已收入《${chosenBook.title}》的故事设定本')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final skin = settings.paperSkin;
    final isDark = skin == PaperSkin.night;
    final theme = Theme.of(context);

    final titles = ['WoodQuill', '灵感便签', '写作足迹', '设置与备份'];

    return PaperBackground(
      skin: skin,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Row(
            children: [
              if (_navIndex == 0) ...[
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: WoodTokens.surfaceFor(skin),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: WoodTokens.woodBirchLight),
                  ),
                  child: const Icon(
                    Icons.edit_rounded,
                    size: 17,
                    color: WoodTokens.woodOakWarm,
                  ),
                ),
                const SizedBox(width: 10),
              ],
              Text(titles[_navIndex]),
            ],
          ),
          actions: [
            if (_navIndex == 0) ...[
              IconButton(
                tooltip: '跨全书搜索',
                icon: const Icon(Icons.search_rounded),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const GlobalSearchScreen()),
                  );
                },
              ),
              IconButton(
                tooltip: '备份与外观',
                icon: const Icon(Icons.cloud_done_outlined),
                onPressed: () => setState(() => _navIndex = 3),
              ),
            ],
          ],
        ),
        body: IndexedStack(
          index: _navIndex,
          children: [
            _buildBookshelfTab(skin, isDark, theme),
            _buildQuickNotesTab(skin, theme),
            _buildStatsTab(skin, theme),
            const SettingsBackupView(),
          ],
        ),
        floatingActionButton: _navIndex == 0
            ? FloatingActionButton.extended(
                onPressed: _handleCreateBook,
                icon: const Icon(Icons.add_rounded),
                label: const Text(
                  '新建故事',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
              )
            : (_navIndex == 1
                ? FloatingActionButton.extended(
                    onPressed: () => _addQuickNoteDialog(),
                    icon: const Icon(Icons.lightbulb_outline_rounded),
                    label: const Text(
                      '记一条灵感',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                  )
                : null),
        bottomNavigationBar: Container(
          decoration: BoxDecoration(
            color: WoodTokens.cardFor(skin),
            border: Border(top: BorderSide(color: WoodTokens.dividerFor(skin))),
          ),
          child: NavigationBar(
            height: 64,
            backgroundColor: Colors.transparent,
            elevation: 0,
            indicatorColor: isDark
                ? WoodTokens.accentTerracotta.withValues(alpha: 0.25)
                : WoodTokens.accentTerracottaSoft,
            selectedIndex: _navIndex,
            onDestinationSelected: (idx) => setState(() => _navIndex = idx),
            destinations: const [
              NavigationDestination(
                icon: Icon(Icons.menu_book_outlined),
                selectedIcon:
                    Icon(Icons.menu_book_rounded, color: WoodTokens.accentTerracotta),
                label: '书架',
              ),
              NavigationDestination(
                icon: Icon(Icons.lightbulb_outline_rounded),
                selectedIcon:
                    Icon(Icons.lightbulb_rounded, color: WoodTokens.accentTerracotta),
                label: '灵感',
              ),
              NavigationDestination(
                icon: Icon(Icons.bar_chart_rounded),
                selectedIcon:
                    Icon(Icons.bar_chart_rounded, color: WoodTokens.accentTerracotta),
                label: '统计',
              ),
              NavigationDestination(
                icon: Icon(Icons.tune_rounded),
                selectedIcon:
                    Icon(Icons.tune_rounded, color: WoodTokens.accentTerracotta),
                label: '设置',
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBookshelfTab(PaperSkin skin, bool isDark, ThemeData theme) {
    final booksAsync = ref.watch(booksProvider);
    final activeFilter = ref.watch(bookshelfFilterProvider);

    return Column(
      children: [
        Divider(height: 1, color: WoodTokens.dividerFor(skin)),
        // Modern Minimalist Status Filter Pills
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 8),
          child: Row(
            children: [
              _FilterPill(
                label: '全部故事',
                selected: activeFilter == null,
                skin: skin,
                onTap: () =>
                    ref.read(bookshelfFilterProvider.notifier).state = null,
              ),
              const SizedBox(width: 8),
              ...SerialStatus.values.map((s) {
                return Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: _FilterPill(
                    label: s.label,
                    selected: activeFilter == s,
                    skin: skin,
                    onTap: () =>
                        ref.read(bookshelfFilterProvider.notifier).state = s,
                  ),
                );
              }),
            ],
          ),
        ),
        Expanded(
          child: booksAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('书架加载失败：$e')),
            data: (allBooks) {
              final books = activeFilter == null
                  ? allBooks
                  : allBooks.where((b) => b.serialStatus == activeFilter).toList();

              if (books.isEmpty) {
                return _buildEmptyBookshelf(skin, theme, allBooks.isEmpty);
              }

              return LayoutBuilder(
                builder: (context, constraints) {
                  final cols = constraints.maxWidth >= 720
                      ? 4
                      : (constraints.maxWidth >= 520 ? 3 : 2);
                  final rows = <List<Book>>[];
                  for (var i = 0; i < books.length; i += cols) {
                    rows.add(
                      books.sublist(i, math.min(i + cols, books.length)),
                    );
                  }

                  return ListView.builder(
                    padding: const EdgeInsets.fromLTRB(18, 14, 18, 100),
                    itemCount: rows.length,
                    itemBuilder: (_, rowIdx) {
                      final rowBooks = rows[rowIdx];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 26),
                        child: Column(
                          children: [
                            // Row of modern rounded books sitting directly on the light birch ledge
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 10),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  for (var c = 0; c < cols; c++) ...[
                                    if (c > 0) const SizedBox(width: 24),
                                    Expanded(
                                      child: c < rowBooks.length
                                          ? GestureDetector(
                                              onTap: () {
                                                Navigator.push(
                                                  context,
                                                  MaterialPageRoute(
                                                    builder: (_) =>
                                                        WorkStudioScreen(
                                                      bookId: rowBooks[c].id,
                                                    ),
                                                  ),
                                                );
                                              },
                                              onLongPress: () =>
                                                  _showBookLongPressMenu(
                                                      rowBooks[c]),
                                              child: BookCoverView(
                                                book: rowBooks[c],
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            // Clean Scandinavian Pale Birch Wood Shelf Plank
                            BirchWoodShelfLedge(isDark: isDark),
                            const SizedBox(height: 10),
                            // Subtle word-count & relative time pills underneath the shelf
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              child: Row(
                                children: [
                                  for (var c = 0; c < cols; c++) ...[
                                    if (c > 0) const SizedBox(width: 20),
                                    Expanded(
                                      child: c < rowBooks.length
                                          ? Center(
                                              child: Container(
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 10,
                                                  vertical: 4,
                                                ),
                                                decoration: BoxDecoration(
                                                  color: WoodTokens.surfaceFor(skin)
                                                      .withValues(alpha: 0.72),
                                                  borderRadius:
                                                      BorderRadius.circular(12),
                                                  border: Border.all(
                                                    color: WoodTokens.dividerFor(
                                                        skin),
                                                    width: 0.8,
                                                  ),
                                                ),
                                                child: Text(
                                                  '${CjkWordCounter.formatCompact(rowBooks[c].totalWordCount)} · ${CjkWordCounter.formatRelativeTime(rowBooks[c].updatedAt)}',
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: theme.textTheme.bodySmall
                                                      ?.copyWith(
                                                    fontSize: 11.5,
                                                    fontWeight: FontWeight.w500,
                                                  ),
                                                ),
                                              ),
                                            )
                                          : const SizedBox.shrink(),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildEmptyBookshelf(PaperSkin skin, ThemeData theme, bool totallyEmpty) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: WoodTokens.surfaceFor(skin),
                borderRadius: BorderRadius.circular(22),
              ),
              child: const Icon(
                Icons.auto_stories_outlined,
                size: 34,
                color: WoodTokens.woodOakWarm,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              totallyEmpty ? '你的浅木书架还是空的' : '该分类下还没有故事',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 8),
            Text(
              totallyEmpty
                  ? '点击右下角「新建故事」放上第一本纯色手账，\n长按封面随时可上传封面图或像 PPT 一样自由拼贴！'
                  : '试试切换上方筛选分类，或直接创作一部新作品。',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
            ),
            if (totallyEmpty) ...[
              const SizedBox(height: 20),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(14),
                  ),
                ),
                onPressed: () async {
                  await ref.read(repositoryProvider).seedSampleModernStory();
                  triggerDataRefresh(ref);
                },
                icon: const Icon(Icons.auto_awesome_outlined, size: 18),
                label: const Text('载入一篇现代治愈示例故事体验'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildQuickNotesTab(PaperSkin skin, ThemeData theme) {
    final notesAsync = ref.watch(quickNotesProvider);
    final books = ref.watch(booksProvider).valueOrNull ?? const <Book>[];

    return notesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => Center(child: Text('加载失败：$e')),
      data: (notes) {
        if (notes.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Text(
                '随时记下一句对话、生活观察或零碎脑洞。\n觉得合适时，可一键收入任意作品的「故事设定本」！',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(height: 1.6),
              ),
            ),
          );
        }
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 90),
          itemCount: notes.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (_, i) {
            final note = notes[i];
            return Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: WoodTokens.cardFor(skin),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: WoodTokens.dividerFor(skin)),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (note.tag.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: WoodTokens.accentTerracottaSoft,
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            '# ${note.tag}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: WoodTokens.accentTerracotta,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      const Spacer(),
                      Text(
                        CjkWordCounter.formatRelativeTime(note.updatedAt),
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(note.content, style: theme.textTheme.bodyLarge),
                  const SizedBox(height: 10),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      TextButton.icon(
                        onPressed: () => _promoteQuickNoteToCodex(note, books),
                        icon: const Icon(Icons.drive_file_move_outlined, size: 17),
                        label: const Text('收入设定本'),
                      ),
                      TextButton(
                        onPressed: () => _addQuickNoteDialog(existing: note),
                        child: const Text('编辑'),
                      ),
                      TextButton(
                        style: TextButton.styleFrom(
                          foregroundColor: const Color(0xFFB84A39),
                        ),
                        onPressed: () async {
                          await ref
                              .read(repositoryProvider)
                              .deleteQuickNote(note.id);
                          triggerDataRefresh(ref);
                        },
                        child: const Text('删除'),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _buildStatsTab(PaperSkin skin, ThemeData theme) {
    final books = ref.watch(booksProvider).valueOrNull ?? const <Book>[];
    final statsAsync = ref.watch(dailyStatsProvider);
    final totalWords = books.fold<int>(0, (sum, b) => sum + b.totalWordCount);
    final cardBg = WoodTokens.cardFor(skin);
    final border = WoodTokens.dividerFor(skin);

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 36),
      children: [
        Row(
          children: [
            Expanded(
              child: _StatCard(
                label: '书架作品',
                value: '${books.length} 部',
                bg: cardBg,
                border: border,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: _StatCard(
                label: '累计创作字数',
                value: CjkWordCounter.formatCompact(totalWords),
                bg: cardBg,
                border: border,
                highlight: true,
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text('近期写作足迹（轻松记录，无打卡压力）', style: theme.textTheme.titleMedium),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: border),
          ),
          child: statsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Text('统计加载失败：$e'),
            data: (stats) {
              if (stats.isEmpty) {
                return Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text(
                      '开始写下第一段文字后，这里会温柔地记录你每天的字数成长',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                );
              }
              final ordered = stats.reversed.toList();
              final maxVal = ordered
                  .map((e) => e.netWords)
                  .fold<int>(100, math.max)
                  .toDouble();

              return SizedBox(
                height: 170,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: ordered.map((d) {
                    final ratio = (d.netWords / maxVal).clamp(0.08, 1.0);
                    final shortDate = d.dateStr.length >= 10
                        ? d.dateStr.substring(5)
                        : d.dateStr;
                    return Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              '${d.netWords}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 10,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Container(
                              height: 105 * ratio,
                              decoration: BoxDecoration(
                                color: WoodTokens.accentTerracotta
                                    .withValues(alpha: 0.82),
                                borderRadius: BorderRadius.circular(8),
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              shortDate,
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontSize: 10,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _FilterPill extends StatelessWidget {
  const _FilterPill({
    required this.label,
    required this.selected,
    required this.skin,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final PaperSkin skin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = selected
        ? WoodTokens.surfaceFor(skin)
        : Colors.transparent;
    final fg = selected
        ? WoodTokens.accentTerracotta
        : WoodTokens.subtleInkFor(skin);

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(18),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: fg,
            fontSize: 13.5,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.bg,
    required this.border,
    this.highlight = false,
  });

  final String label;
  final String value;
  final Color bg;
  final Color border;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: 6),
          Text(
            value,
            style: theme.textTheme.headlineMedium?.copyWith(
              color: highlight ? WoodTokens.accentTerracotta : null,
            ),
          ),
        ],
      ),
    );
  }
}
