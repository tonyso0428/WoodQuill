import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/cjk_word_counter.dart';
import '../../domain/models/entities.dart';
import '../../providers/app_providers.dart';
import '../../services/app_preferences.dart';
import '../cover/book_cover_view.dart';
import '../cover/cover_canvas_screen.dart';
import '../import/import_split_screen.dart';
import '../search/global_search_screen.dart';
import '../settings/settings_backup_view.dart';
import '../studio/work_studio_screen.dart';
import 'create_book_sheet.dart';
import 'widgets/book_list_tile.dart';
import 'widgets/bookshelf_3d_view.dart';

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

  void _openImportLongFile() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const ImportSplitScreen()),
    );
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
              title: const Text('编辑封面'),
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
              title: const Text('作品信息'),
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
              title: const Text('导出'),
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
              title: const Text('归档'),
              onTap: () async {
                Navigator.pop(ctx);
                await ref
                    .read(repositoryProvider)
                    .setBookArchived(book.id, true);
                triggerDataRefresh(ref);
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('已归档《${book.title}》')),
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
        title: Text(existing == null ? '新便签' : '编辑便签'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: contentCtrl,
              autofocus: true,
              maxLines: 4,
              decoration: const InputDecoration(
                hintText: '写点什么…',
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: tagCtrl,
              decoration: const InputDecoration(
                labelText: '标签',
                hintText: '台词 / 场景',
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
        const SnackBar(content: Text('请先创建一部作品')),
      );
      return;
    }
    final chosenBook = await showDialog<Book>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('转入设定'),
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
          title: note.tag.isNotEmpty ? note.tag : '随手摘录',
          plainText: note.content,
        );
    triggerDataRefresh(ref);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已转入《${chosenBook.title}》')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final skin = settings.paperSkin;
    final isDark = skin == PaperSkin.night;
    final theme = Theme.of(context);

    final titles = ['WoodQuill', '灵感', '设置'];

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
                tooltip: '导入长文分章',
                icon: const Icon(Icons.file_upload_outlined),
                onPressed: _openImportLongFile,
              ),
              IconButton(
                tooltip: '搜索',
                icon: const Icon(Icons.search_rounded),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const GlobalSearchScreen()),
                  );
                },
              ),
            ],
          ],
        ),
        body: IndexedStack(
          index: _navIndex,
          children: [
            _buildBookshelfTab(skin, isDark, theme),
            _buildQuickNotesTab(skin, theme),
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
                    icon: const Icon(Icons.add_rounded),
                    label: const Text(
                      '新便签',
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
            height: 62,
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
    final settings = ref.watch(appSettingsProvider);
    final viewMode = settings.bookshelfViewMode;

    void setViewMode(BookshelfViewMode mode) {
      ref.read(appSettingsProvider.notifier).update(
            settings.copyWith(bookshelfViewMode: mode),
          );
    }

    void openBook(Book book) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => WorkStudioScreen(bookId: book.id),
        ),
      );
    }

    return Column(
      children: [
        Divider(height: 1, color: WoodTokens.dividerFor(skin)),
        // Filter pills on left + clean 3-mode view switcher on right
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 14, 8),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _FilterPill(
                        label: '全部',
                        selected: activeFilter == null,
                        skin: skin,
                        onTap: () => ref
                            .read(bookshelfFilterProvider.notifier)
                            .state = null,
                      ),
                      const SizedBox(width: 6),
                      ...SerialStatus.values.map((s) {
                        return Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: _FilterPill(
                            label: s.label,
                            selected: activeFilter == s,
                            skin: skin,
                            onTap: () => ref
                                .read(bookshelfFilterProvider.notifier)
                                .state = s,
                          ),
                        );
                      }),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(
                  color: WoodTokens.surfaceFor(skin),
                  borderRadius: BorderRadius.circular(11),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _ViewModeIcon(
                      icon: Icons.view_list_rounded,
                      tooltip: '列表',
                      selected: viewMode == BookshelfViewMode.list,
                      skin: skin,
                      onTap: () => setViewMode(BookshelfViewMode.list),
                    ),
                    _ViewModeIcon(
                      icon: Icons.grid_view_rounded,
                      tooltip: '网格',
                      selected: viewMode == BookshelfViewMode.grid,
                      skin: skin,
                      onTap: () => setViewMode(BookshelfViewMode.grid),
                    ),
                    _ViewModeIcon(
                      icon: Icons.view_in_ar_rounded,
                      tooltip: '3D 书架',
                      selected: viewMode == BookshelfViewMode.shelf3d,
                      skin: skin,
                      onTap: () => setViewMode(BookshelfViewMode.shelf3d),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: booksAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('加载失败：$e')),
            data: (allBooks) {
              final books = activeFilter == null
                  ? allBooks
                  : allBooks.where((b) => b.serialStatus == activeFilter).toList();

              if (books.isEmpty) {
                return _buildEmptyBookshelf(skin, theme, allBooks.isEmpty);
              }

              switch (viewMode) {
                case BookshelfViewMode.list:
                  return ListView.builder(
                    padding: const EdgeInsets.only(bottom: 100),
                    itemCount: books.length,
                    itemBuilder: (_, i) => BookListTile(
                      book: books[i],
                      skin: skin,
                      onTap: () => openBook(books[i]),
                      onLongPress: () => _showBookLongPressMenu(books[i]),
                    ),
                  );

                case BookshelfViewMode.shelf3d:
                  return Bookshelf3DView(
                    books: books,
                    skin: skin,
                    onOpenBook: openBook,
                    onLongPressBook: _showBookLongPressMenu,
                  );

                case BookshelfViewMode.grid:
                  return LayoutBuilder(
                    builder: (context, constraints) {
                      final cols = constraints.maxWidth >= 720
                          ? 5
                          : (constraints.maxWidth >= 520 ? 4 : 3);
                      final rows = <List<Book>>[];
                      for (var i = 0; i < books.length; i += cols) {
                        rows.add(
                          books.sublist(i, math.min(i + cols, books.length)),
                        );
                      }

                      return ListView.builder(
                        padding: const EdgeInsets.fromLTRB(16, 12, 16, 100),
                        itemCount: rows.length,
                        itemBuilder: (_, rowIdx) {
                          final rowBooks = rows[rowIdx];
                          return Padding(
                            padding: const EdgeInsets.only(bottom: 22),
                            child: Column(
                              children: [
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6),
                                  child: Row(
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      for (var c = 0; c < cols; c++) ...[
                                        if (c > 0) const SizedBox(width: 14),
                                        Expanded(
                                          child: c < rowBooks.length
                                              ? GestureDetector(
                                                  onTap: () =>
                                                      openBook(rowBooks[c]),
                                                  onLongPress: () =>
                                                      _showBookLongPressMenu(
                                                          rowBooks[c]),
                                                  child: BookCoverView(
                                                    book: rowBooks[c],
                                                    borderRadius: 9,
                                                    elevation: 4,
                                                  ),
                                                )
                                              : const SizedBox.shrink(),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                                BirchWoodShelfLedge(isDark: isDark),
                                const SizedBox(height: 8),
                                Padding(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 4),
                                  child: Row(
                                    children: [
                                      for (var c = 0; c < cols; c++) ...[
                                        if (c > 0) const SizedBox(width: 12),
                                        Expanded(
                                          child: c < rowBooks.length
                                              ? Text(
                                                  CjkWordCounter.formatCompact(
                                                      rowBooks[c].totalWordCount),
                                                  textAlign: TextAlign.center,
                                                  maxLines: 1,
                                                  overflow: TextOverflow.ellipsis,
                                                  style: theme.textTheme.bodySmall
                                                      ?.copyWith(fontSize: 11),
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
              }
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
              width: 66,
              height: 66,
              decoration: BoxDecoration(
                color: WoodTokens.surfaceFor(skin),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Icon(
                Icons.menu_book_outlined,
                size: 30,
                color: WoodTokens.woodOakWarm,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              totallyEmpty ? '书架空着' : '暂无作品',
              style: theme.textTheme.titleLarge,
            ),
            const SizedBox(height: 6),
            Text(
              totallyEmpty ? '新建故事，或导入文档自动分章' : '当前分类下没有作品',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            if (totallyEmpty) ...[
              const SizedBox(height: 20),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: [
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _openImportLongFile,
                    icon: const Icon(Icons.file_upload_outlined, size: 18),
                    label: const Text('导入文档分章'),
                  ),
                  TextButton(
                    onPressed: () async {
                      await ref.read(repositoryProvider).seedSampleModernStory();
                      triggerDataRefresh(ref);
                    },
                    child: const Text('导入示例'),
                  ),
                ],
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
            child: Text('记下随时闪过的念头', style: theme.textTheme.bodySmall),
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
                      TextButton(
                        onPressed: () => _promoteQuickNoteToCodex(note, books),
                        child: const Text('转入设定'),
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
    final bg = selected ? WoodTokens.surfaceFor(skin) : Colors.transparent;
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

class _ViewModeIcon extends StatelessWidget {
  const _ViewModeIcon({
    required this.icon,
    required this.tooltip,
    required this.selected,
    required this.skin,
    required this.onTap,
  });

  final IconData icon;
  final String tooltip;
  final bool selected;
  final PaperSkin skin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? WoodTokens.cardFor(skin) : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Icon(
            icon,
            size: 18,
            color: selected
                ? WoodTokens.accentTerracotta
                : WoodTokens.subtleInkFor(skin),
          ),
        ),
      ),
    );
  }
}
