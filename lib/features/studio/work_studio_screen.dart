import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/cjk_word_counter.dart';
import '../../domain/export/export_models.dart';
import '../../domain/models/entities.dart';
import '../../providers/app_providers.dart';
import '../../services/export_orchestrator.dart';
import '../bookshelf/create_book_sheet.dart';
import '../codex/character_graph_screen.dart';
import '../codex/codex_editor_screen.dart';
import '../codex/lore_tree_view.dart';
import '../cover/book_cover_view.dart';
import '../cover/cover_canvas_screen.dart';
import '../editor/paper_editor_screen.dart';
import '../import/import_split_screen.dart';
import '../search/global_search_screen.dart';

class WorkStudioScreen extends ConsumerStatefulWidget {
  const WorkStudioScreen({
    super.key,
    required this.bookId,
    this.initialTabIndex = 0,
  });

  final String bookId;
  final int initialTabIndex;

  @override
  ConsumerState<WorkStudioScreen> createState() => _WorkStudioScreenState();
}

class _WorkStudioScreenState extends ConsumerState<WorkStudioScreen>
    with SingleTickerProviderStateMixin {
  late TabController _tabController;
  CodexCategory? _selectedCodexFilter;
  bool _isCodexTreeMode = false;

  // Multi-chapter merge state (preserves click order)
  bool _isMergeMode = false;
  final List<String> _mergeChapterIds = [];
  List<Chapter>? _optimisticChapters;

  ExportFormat _exportFormat = ExportFormat.docx;
  bool _includeCover = true;
  bool _includeCodex = true;
  final Set<CodexCategory> _exportCodexCategories =
      Set<CodexCategory>.from(CodexCategory.values);
  bool _exportAllChapters = true;
  final Set<String> _selectedChapterIds = {};
  bool _preserveRichStyles = true;
  bool _pdfWarmPaper = false;
  EditorFontFamily _exportFont = EditorFontFamily.serif;
  double _exportFontSize = 12.0;
  bool _isExporting = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 3,
      vsync: this,
      initialIndex: widget.initialTabIndex.clamp(0, 2),
    );
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  Future<void> _editBookInfo(Book book) async {
    final res = await showCreateOrEditBookSheet(context, existingBook: book);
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
  }

  Future<void> _openCoverCanvas(Book book) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => CoverCanvasScreen(book: book)),
    );
  }

  Future<void> _createChapterDialog(
    Book book,
    List<Volume> volumes,
    int existingCount, {
    String? preselectedVolumeId,
  }) async {
    final titleCtrl = TextEditingController(text: '第${existingCount + 1}章');
    String? chosenVolumeId = preselectedVolumeId;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: const Text('新建章节'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: titleCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  labelText: '章节名',
                ),
              ),
              if (volumes.isNotEmpty) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: chosenVolumeId,
                  decoration: const InputDecoration(labelText: '分卷'),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('无分卷'),
                    ),
                    ...volumes.map(
                      (v) => DropdownMenuItem<String?>(
                        value: v.id,
                        child: Text(v.title),
                      ),
                    ),
                  ],
                  onChanged: (v) => setDialogState(() => chosenVolumeId = v),
                ),
              ],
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
              child: const Text('创建'),
            ),
          ],
        ),
      ),
    );

    final titleText = titleCtrl.text.trim();
    titleCtrl.dispose();

    if (confirmed != true) return;
    final chapter = await ref.read(repositoryProvider).createChapter(
          bookId: book.id,
          volumeId: chosenVolumeId,
          title: titleText,
        );
    triggerDataRefresh(ref);

    if (mounted) {
      Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => PaperEditorScreen(book: book, chapter: chapter),
        ),
      );
    }
  }

  Future<void> _createVolumeDialog(Book book, int existingCount) async {
    final titleCtrl = TextEditingController(text: '第${existingCount + 1}卷');
    final summaryCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建分卷'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: titleCtrl,
              autofocus: true,
              decoration: const InputDecoration(labelText: '卷名'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: summaryCtrl,
              maxLines: 2,
              decoration: const InputDecoration(labelText: '简介'),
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
            child: const Text('创建'),
          ),
        ],
      ),
    );

    final t = titleCtrl.text.trim();
    final s = summaryCtrl.text.trim();
    titleCtrl.dispose();
    summaryCtrl.dispose();

    if (ok != true) return;
    await ref.read(repositoryProvider).createVolume(
          bookId: book.id,
          title: t,
          summary: s,
        );
    triggerDataRefresh(ref);
  }

  Future<void> _openTrashSheet(Book book) async {
    final deletedChapters =
        await ref.read(repositoryProvider).getChapters(book.id, deleted: true);
    if (!mounted) return;

    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('回收站', style: theme.textTheme.titleLarge),
              const SizedBox(height: 12),
              if (deletedChapters.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 28),
                  child: Center(
                    child: Text('暂无已删章节', style: theme.textTheme.bodySmall),
                  ),
                )
              else
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 340),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: deletedChapters.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final ch = deletedChapters[i];
                      return ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text(ch.title),
                        subtitle: Text('${ch.wordCount} 字'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextButton(
                              onPressed: () async {
                                await ref
                                    .read(repositoryProvider)
                                    .restoreChapter(ch.id, book.id);
                                triggerDataRefresh(ref);
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                              child: const Text('恢复'),
                            ),
                            TextButton(
                              style: TextButton.styleFrom(
                                foregroundColor: const Color(0xFFB84A39),
                              ),
                              onPressed: () async {
                                await ref
                                    .read(repositoryProvider)
                                    .deleteChapterPermanently(ch.id, book.id);
                                triggerDataRefresh(ref);
                                if (ctx.mounted) Navigator.pop(ctx);
                              },
                              child: const Text('删除'),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _runExport(
    Book book,
    List<Volume> volumes,
    List<Chapter> chapters,
    List<CodexEntry> codexEntries,
  ) async {
    if (_isExporting) return;
    if (!_exportAllChapters && _selectedChapterIds.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先选择至少一个章节')),
      );
      return;
    }
    setState(() => _isExporting = true);
    try {
      final options = ExportOptions(
        format: _exportFormat,
        includeCoverAndSynopsis: _includeCover,
        includeCodex: _includeCodex,
        selectedCodexCategories: _exportCodexCategories,
        selectedChapterIds: _exportAllChapters ? const {} : _selectedChapterIds,
        preserveRichStyles: _preserveRichStyles,
        pdfWarmPaperBg: _pdfWarmPaper,
        fontFamily: _exportFont,
        baseFontSizePt: _exportFontSize,
      );

      final payload = BookExportPayload(
        book: book,
        volumes: volumes,
        chapters: chapters,
        codexEntries: codexEntries,
        options: options,
      );

      final result = await ExportOrchestrator.generate(payload);
      if (!mounted) return;

      await showModalBottomSheet<void>(
        context: context,
        builder: (ctx) {
          final theme = Theme.of(ctx);
          final sizeKb = (result.bytes.length / 1024).toStringAsFixed(1);
          return Padding(
            padding: const EdgeInsets.fromLTRB(22, 18, 22, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('导出完成', style: theme.textTheme.titleLarge),
                const SizedBox(height: 10),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        result.suggestedFileName,
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '$sizeKb KB',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          final savedPath =
                              await ExportOrchestrator.saveToDevice(result);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted && savedPath != null) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              const SnackBar(content: Text('已保存')),
                            );
                          }
                        },
                        icon: const Icon(Icons.save_alt_rounded, size: 19),
                        label: const Text('保存到本地'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: WoodTokens.accentTerracotta,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () async {
                          Navigator.pop(ctx);
                          await ExportOrchestrator.shareExportedFile(result);
                        },
                        icon: const Icon(Icons.share_rounded, size: 19),
                        label: const Text('分享'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导出失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = ref.watch(appSettingsProvider).paperSkin;
    final bookAsync = ref.watch(bookDetailProvider(widget.bookId));
    final volumesAsync = ref.watch(volumesProvider(widget.bookId));
    final chaptersAsync = ref.watch(chaptersProvider(widget.bookId));
    final codexAsync = ref.watch(codexEntriesProvider(widget.bookId));
    final theme = Theme.of(context);

    final book = bookAsync.valueOrNull;
    if (book == null) {
      if (bookAsync.isLoading) {
        return PaperBackground(
          skin: skin,
          child: const Scaffold(
            backgroundColor: Colors.transparent,
            body: Center(child: CircularProgressIndicator()),
          ),
        );
      }
      if (bookAsync.hasError) {
        return PaperBackground(
          skin: skin,
          child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(),
            body: Center(child: Text('加载失败：${bookAsync.error}')),
          ),
        );
      }
      return PaperBackground(
        skin: skin,
        child: Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(),
          body: const Center(child: Text('未找到该作品')),
        ),
      );
    }

    final volumes = volumesAsync.valueOrNull ?? const <Volume>[];
    final loadedChapters = chaptersAsync.valueOrNull ?? const <Chapter>[];
    final chapters = (_optimisticChapters != null &&
            _optimisticChapters!.length == loadedChapters.length)
        ? _optimisticChapters!
        : loadedChapters;
    final codex = codexAsync.valueOrNull ?? const <CodexEntry>[];

    return PaperBackground(
      skin: skin,
      child: Scaffold(
            backgroundColor: Colors.transparent,
            appBar: AppBar(
              title: Text(book.title),
              actions: [
                IconButton(
                  tooltip: '搜索本书',
                  icon: const Icon(Icons.search_rounded),
                  onPressed: () {
                    Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => GlobalSearchScreen(
                          bookId: book.id,
                          bookTitle: book.title,
                        ),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: '编辑封面',
                  icon: const Icon(Icons.palette_outlined),
                  onPressed: () => _openCoverCanvas(book),
                ),
                IconButton(
                  tooltip: '作品信息',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => _editBookInfo(book),
                ),
              ],
            ),
            body: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 4, 18, 12),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: WoodTokens.cardFor(skin),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: WoodTokens.dividerFor(skin)),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        GestureDetector(
                          onTap: () => _openCoverCanvas(book),
                          child: SizedBox(
                            width: 68,
                            child: BookCoverView(
                              book: book,
                              borderRadius: 8,
                              elevation: 3,
                            ),
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      book.title,
                                      style: theme.textTheme.titleLarge,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 8,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: WoodTokens.surfaceFor(skin),
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text(
                                      book.serialStatus.label,
                                      style: theme.textTheme.bodySmall?.copyWith(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                '${CjkWordCounter.formatCompact(book.totalWordCount)} · ${chapters.length} 章 · ${codex.length} 条设定',
                                style: theme.textTheme.bodySmall,
                              ),
                              if (book.synopsis.trim().isNotEmpty) ...[
                                const SizedBox(height: 6),
                                Text(
                                  book.synopsis.trim(),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    height: 1.45,
                                  ),
                                ),
                              ],
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),

                Container(
                  margin: const EdgeInsets.symmetric(horizontal: 18),
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: WoodTokens.surfaceFor(skin),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: TabBar(
                    controller: _tabController,
                    indicator: BoxDecoration(
                      color: WoodTokens.cardFor(skin),
                      borderRadius: BorderRadius.circular(11),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.05),
                          blurRadius: 4,
                          offset: const Offset(0, 1),
                        ),
                      ],
                    ),
                    indicatorSize: TabBarIndicatorSize.tab,
                    dividerColor: Colors.transparent,
                    labelColor: WoodTokens.accentTerracotta,
                    unselectedLabelColor: WoodTokens.subtleInkFor(skin),
                    labelStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                    tabs: const [
                      Tab(height: 36, text: '章节'),
                      Tab(height: 36, text: '设定'),
                      Tab(height: 36, text: '导出'),
                    ],
                  ),
                ),
                const SizedBox(height: 10),

                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildChaptersTab(book, volumes, chapters, skin, theme),
                      _buildCodexTab(book, codex, skin, theme),
                      _buildExportTab(book, volumes, chapters, codex, skin, theme),
                    ],
                  ),
                ),
              ],
            ),
          ),
    );
  }

  Future<void> _confirmMergeChapters(Book book, List<Chapter> allChapters) async {
    final chapterMap = {for (final c in allChapters) c.id: c};
    final ordered = _mergeChapterIds
        .map((id) => chapterMap[id])
        .whereType<Chapter>()
        .toList();
    if (ordered.length < 2) return;

    final titleCtrl = TextEditingController(text: ordered.first.title);
    bool includeSubHeadings = true;
    bool moveOriginalsToTrash = true;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text('合并 ${ordered.length} 个章节'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleCtrl,
                  autofocus: true,
                  decoration: const InputDecoration(labelText: '合并后章节名'),
                ),
                const SizedBox(height: 12),
                Text(
                  '合并顺序：${ordered.map((c) => c.title).join(' → ')}',
                  style: Theme.of(ctx).textTheme.bodySmall,
                ),
                const SizedBox(height: 8),
                SwitchListTile.adaptive(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeTrackColor: WoodTokens.accentTerracotta,
                  title: const Text('保留原章节标题作分隔'),
                  value: includeSubHeadings,
                  onChanged: (v) =>
                      setDialogState(() => includeSubHeadings = v),
                ),
                SwitchListTile.adaptive(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeTrackColor: WoodTokens.accentTerracotta,
                  title: const Text('原章节移入回收站'),
                  value: moveOriginalsToTrash,
                  onChanged: (v) =>
                      setDialogState(() => moveOriginalsToTrash = v),
                ),
              ],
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
              child: const Text('合并'),
            ),
          ],
        ),
      ),
    );

    final mergedTitle = titleCtrl.text.trim();
    titleCtrl.dispose();
    if (ok != true) return;

    await ref.read(repositoryProvider).mergeChapters(
          bookId: book.id,
          orderedChapters: ordered,
          mergedTitle: mergedTitle.isEmpty ? ordered.first.title : mergedTitle,
          includeSubHeadings: includeSubHeadings,
          moveOriginalsToTrash: moveOriginalsToTrash,
        );
    triggerDataRefresh(ref);

    if (mounted) {
      setState(() {
        _isMergeMode = false;
        _mergeChapterIds.clear();
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            moveOriginalsToTrash
                ? '已合并 ${ordered.length} 章，原章节已移入回收站'
                : '已合并生成新章节',
          ),
        ),
      );
    }
  }

  Widget _buildChaptersTab(
    Book book,
    List<Volume> volumes,
    List<Chapter> chapters,
    PaperSkin skin,
    ThemeData theme,
  ) {
    final volumeMap = {for (final v in volumes) v.id: v};
    final validChapterIds = chapters.map((c) => c.id).toSet();
    _mergeChapterIds.removeWhere((id) => !validChapterIds.contains(id));

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 2),
          child: Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: WoodTokens.accentTerracotta,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 13,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () =>
                            _createChapterDialog(book, volumes, chapters.length),
                        icon: const Icon(Icons.add_rounded, size: 17),
                        label: const Text('新章节'),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () {
                          Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  ImportSplitScreen(targetBook: book),
                            ),
                          );
                        },
                        child: const Text('导入分章'),
                      ),
                      const SizedBox(width: 6),
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 11,
                            vertical: 8,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () =>
                            _createVolumeDialog(book, volumes.length),
                        child: const Text('分卷'),
                      ),
                      if (chapters.length >= 2) ...[
                        const SizedBox(width: 6),
                        OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            backgroundColor: _isMergeMode
                                ? WoodTokens.accentTerracottaSoft
                                : null,
                            foregroundColor: _isMergeMode
                                ? WoodTokens.accentTerracotta
                                : null,
                            side: _isMergeMode
                                ? const BorderSide(
                                    color: WoodTokens.accentTerracotta,
                                  )
                                : null,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 11,
                              vertical: 8,
                            ),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () {
                            setState(() {
                              _isMergeMode = !_isMergeMode;
                              _mergeChapterIds.clear();
                            });
                          },
                          child: Text(_isMergeMode ? '取消合并' : '合并'),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              IconButton(
                tooltip: '回收站',
                icon: const Icon(Icons.delete_sweep_outlined, size: 20),
                onPressed: () => _openTrashSheet(book),
              ),
            ],
          ),
        ),
        const SizedBox(height: 6),
        Expanded(
          child: chapters.isEmpty
              ? Center(
                  child: Text('暂无章节', style: theme.textTheme.bodySmall),
                )
              : _isMergeMode
                  ? ListView.builder(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 20),
                      itemCount: chapters.length,
                      itemBuilder: (_, i) {
                        final ch = chapters[i];
                        final vol =
                            ch.volumeId != null ? volumeMap[ch.volumeId] : null;
                        final orderIndex = _mergeChapterIds.indexOf(ch.id);
                        final selected = orderIndex >= 0;

                        return Container(
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: selected
                                ? WoodTokens.accentTerracottaSoft
                                    .withValues(alpha: 0.45)
                                : WoodTokens.cardFor(skin),
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(
                              color: selected
                                  ? WoodTokens.accentTerracotta
                                  : WoodTokens.dividerFor(skin),
                              width: selected ? 1.5 : 1,
                            ),
                          ),
                          child: ListTile(
                            contentPadding:
                                const EdgeInsets.fromLTRB(14, 4, 14, 4),
                            onTap: () {
                              setState(() {
                                if (selected) {
                                  _mergeChapterIds.remove(ch.id);
                                } else {
                                  _mergeChapterIds.add(ch.id);
                                }
                              });
                            },
                            leading: Container(
                              width: 26,
                              height: 26,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: selected
                                    ? WoodTokens.accentTerracotta
                                    : Colors.transparent,
                                border: Border.all(
                                  color: selected
                                      ? WoodTokens.accentTerracotta
                                      : WoodTokens.woodBirch,
                                  width: 1.6,
                                ),
                              ),
                              child: selected
                                  ? Text(
                                      '${orderIndex + 1}',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    )
                                  : null,
                            ),
                            title: Text(
                              ch.title,
                              style: theme.textTheme.titleMedium,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              [
                                if (vol != null) vol.title,
                                '${ch.wordCount} 字',
                              ].join(' · '),
                              style: theme.textTheme.bodySmall,
                            ),
                          ),
                        );
                      },
                    )
                  : ReorderableListView.builder(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 30),
                      itemCount: chapters.length,
                      proxyDecorator: (child, index, animation) {
                        return Material(
                          color: Colors.transparent,
                          elevation: 6,
                          shadowColor: Colors.black.withValues(alpha: 0.22),
                          borderRadius: BorderRadius.circular(15),
                          child: child,
                        );
                      },
                      onReorder: (oldIndex, newIndex) async {
                        if (newIndex > oldIndex) newIndex--;
                        if (oldIndex == newIndex) return;
                        final reordered = List<Chapter>.from(chapters);
                        final item = reordered.removeAt(oldIndex);
                        reordered.insert(newIndex, item);
                        setState(() => _optimisticChapters = reordered);
                        await ref
                            .read(repositoryProvider)
                            .reorderChapters(book.id, reordered);
                        final _ =
                            await ref.refresh(chaptersProvider(book.id).future);
                        if (mounted) {
                          setState(() => _optimisticChapters = null);
                        }
                      },
                      itemBuilder: (_, i) {
                        final ch = chapters[i];
                        final vol =
                            ch.volumeId != null ? volumeMap[ch.volumeId] : null;
                        return Container(
                          key: ValueKey(ch.id),
                          margin: const EdgeInsets.only(bottom: 10),
                          decoration: BoxDecoration(
                            color: WoodTokens.cardFor(skin),
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: WoodTokens.dividerFor(skin)),
                          ),
                          child: ListTile(
                            contentPadding:
                                const EdgeInsets.fromLTRB(16, 4, 8, 4),
                            onTap: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => PaperEditorScreen(
                                    book: book,
                                    chapter: ch,
                                  ),
                                ),
                              );
                            },
                            title: Row(
                              children: [
                                Container(
                                  width: 7,
                                  height: 7,
                                  margin: const EdgeInsets.only(right: 8),
                                  decoration: BoxDecoration(
                                    shape: BoxShape.circle,
                                    color: ch.isCompleted
                                        ? WoodTokens.statusMatcha
                                        : WoodTokens.woodBirchLight,
                                  ),
                                ),
                                Expanded(
                                  child: Text(
                                    ch.title,
                                    style: theme.textTheme.titleMedium,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            subtitle: Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: Text(
                                [
                                  if (vol != null) vol.title,
                                  '${ch.wordCount} 字',
                                  CjkWordCounter.formatRelativeTime(ch.updatedAt),
                                ].join(' · '),
                                style: theme.textTheme.bodySmall,
                              ),
                            ),
                            trailing: PopupMenuButton<String>(
                              icon:
                                  const Icon(Icons.more_vert_rounded, size: 19),
                              onSelected: (act) async {
                                if (act == 'trash') {
                                  await ref
                                      .read(repositoryProvider)
                                      .softDeleteChapter(ch.id, book.id);
                                  triggerDataRefresh(ref);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(content: Text('已移入回收站')),
                                    );
                                  }
                                } else if (act == 'toggle_done') {
                                  await ref
                                      .read(repositoryProvider)
                                      .updateChapterMeta(
                                        ch.copyWith(
                                          isCompleted: !ch.isCompleted,
                                        ),
                                      );
                                  triggerDataRefresh(ref);
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: 'toggle_done',
                                  child:
                                      Text(ch.isCompleted ? '改回草稿' : '标记完稿'),
                                ),
                                const PopupMenuItem(
                                  value: 'trash',
                                  child: Text('删除'),
                                ),
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
        if (_isMergeMode)
          SafeArea(
            top: false,
            child: Container(
              padding: const EdgeInsets.fromLTRB(18, 10, 18, 12),
              decoration: BoxDecoration(
                color: WoodTokens.surfaceFor(skin),
                border: Border(
                  top: BorderSide(color: WoodTokens.dividerFor(skin)),
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _mergeChapterIds.length < 2
                          ? '请按顺序选择至少 2 个章节'
                          : '已选 ${_mergeChapterIds.length} 章',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ),
                  TextButton(
                    onPressed: () {
                      setState(() {
                        _isMergeMode = false;
                        _mergeChapterIds.clear();
                      });
                    },
                    child: const Text('取消'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: WoodTokens.accentTerracotta,
                      foregroundColor: Colors.white,
                    ),
                    onPressed: _mergeChapterIds.length >= 2
                        ? () => _confirmMergeChapters(book, chapters)
                        : null,
                    child: const Text('合并章节'),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildCodexTab(
    Book book,
    List<CodexEntry> entries,
    PaperSkin skin,
    ThemeData theme,
  ) {
    final filtered = _selectedCodexFilter == null
        ? entries
        : entries.where((e) => e.category == _selectedCodexFilter).toList();
    final entryMap = {for (final e in entries) e.id: e};

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 2, 18, 6),
          child: Row(
            children: [
              // Card / Tree view switcher
              Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: WoodTokens.surfaceFor(skin),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: WoodTokens.dividerFor(skin)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _CodexModeButton(
                      label: '卡片',
                      icon: Icons.view_agenda_outlined,
                      selected: !_isCodexTreeMode,
                      skin: skin,
                      onTap: () => setState(() => _isCodexTreeMode = false),
                    ),
                    _CodexModeButton(
                      label: '设定树',
                      icon: Icons.account_tree_outlined,
                      selected: _isCodexTreeMode,
                      skin: skin,
                      onTap: () => setState(() => _isCodexTreeMode = true),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CharacterGraphScreen(
                        bookId: book.id,
                        bookTitle: book.title,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.hub_outlined, size: 16),
                label: const Text('关系图', style: TextStyle(fontSize: 12.5)),
              ),
              const Spacer(),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: WoodTokens.accentTerracotta,
                  foregroundColor: Colors.white,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                onPressed: () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CodexEditorScreen(
                        bookId: book.id,
                        initialCategory:
                            _selectedCodexFilter ?? CodexCategory.character,
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.add_rounded, size: 17),
                label: const Text('新建'),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Padding(
                  padding: const EdgeInsets.only(right: 6),
                  child: ChoiceChip(
                    label: const Text('全部'),
                    selected: _selectedCodexFilter == null,
                    selectedColor: WoodTokens.accentTerracottaSoft,
                    onSelected: (_) =>
                        setState(() => _selectedCodexFilter = null),
                  ),
                ),
                ...CodexCategory.values.map((cat) {
                  final selected = _selectedCodexFilter == cat;
                  return Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: Text(cat.label),
                      selected: selected,
                      selectedColor: WoodTokens.accentTerracottaSoft,
                      onSelected: (_) =>
                          setState(() => _selectedCodexFilter = cat),
                    ),
                  );
                }),
              ],
            ),
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? Center(
                  child: Text('暂无设定', style: theme.textTheme.bodySmall),
                )
              : _isCodexTreeMode
                  ? LoreTreeView(
                      entries: filtered,
                      skin: skin,
                      onTapEntry: (entry) {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CodexEditorScreen(
                              bookId: book.id,
                              existingEntry: entry,
                            ),
                          ),
                        );
                      },
                      onAddChildEntry: (parent) {
                        Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => CodexEditorScreen(
                              bookId: book.id,
                              initialCategory: parent.category,
                              initialParentId: parent.id,
                            ),
                          ),
                        );
                      },
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(18, 4, 18, 30),
                      itemCount: filtered.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 10),
                      itemBuilder: (_, i) {
                        final entry = filtered[i];
                        final parent = entry.parentId != null
                            ? entryMap[entry.parentId]
                            : null;
                        return InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => CodexEditorScreen(
                                  bookId: book.id,
                                  existingEntry: entry,
                                ),
                              ),
                            );
                          },
                          child: Container(
                            padding: const EdgeInsets.all(15),
                            decoration: BoxDecoration(
                              color: WoodTokens.cardFor(skin),
                              borderRadius: BorderRadius.circular(16),
                              border:
                                  Border.all(color: WoodTokens.dividerFor(skin)),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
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
                                        entry.category.label,
                                        style: const TextStyle(
                                          fontSize: 11,
                                          color: WoodTokens.accentTerracotta,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    if (parent != null) ...[
                                      const SizedBox(width: 6),
                                      Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 7,
                                          vertical: 2,
                                        ),
                                        decoration: BoxDecoration(
                                          color: WoodTokens.surfaceFor(skin),
                                          borderRadius:
                                              BorderRadius.circular(8),
                                        ),
                                        child: Text(
                                          '↳ ${parent.title}',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(fontSize: 11),
                                        ),
                                      ),
                                    ],
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        entry.title,
                                        style: theme.textTheme.titleMedium,
                                      ),
                                    ),
                                    if (entry.isPinned)
                                      const Icon(
                                        Icons.push_pin_rounded,
                                        size: 16,
                                        color: WoodTokens.woodOakWarm,
                                      ),
                                  ],
                                ),
                                if (entry.subtitle.trim().isNotEmpty) ...[
                                  const SizedBox(height: 5),
                                  Text(entry.subtitle,
                                      style: theme.textTheme.bodySmall),
                                ],
                                if (entry.attributes.isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: entry.attributes.take(5).map((a) {
                                      return Container(
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 8,
                                          vertical: 3,
                                        ),
                                        decoration: BoxDecoration(
                                          color: WoodTokens.surfaceFor(skin),
                                          borderRadius:
                                              BorderRadius.circular(10),
                                        ),
                                        child: Text(
                                          a.key.isEmpty
                                              ? a.value
                                              : '${a.key}：${a.value}',
                                          style: theme.textTheme.bodySmall
                                              ?.copyWith(fontSize: 11.5),
                                        ),
                                      );
                                    }).toList(),
                                  ),
                                ],
                                if (entry.plainText.trim().isNotEmpty) ...[
                                  const SizedBox(height: 8),
                                  Text(
                                    entry.plainText.trim(),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      height: 1.5,
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }

  Widget _buildExportTab(
    Book book,
    List<Volume> volumes,
    List<Chapter> chapters,
    List<CodexEntry> codex,
    PaperSkin skin,
    ThemeData theme,
  ) {
    final cardColor = WoodTokens.cardFor(skin);
    final borderColor = WoodTokens.dividerFor(skin);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 4, 18, 36),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('格式', style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          Row(
            children: ExportFormat.values.map((fmt) {
              final selected = _exportFormat == fmt;
              return Expanded(
                child: Padding(
                  padding: EdgeInsets.only(
                    right: fmt == ExportFormat.txt ? 0 : 8,
                  ),
                  child: GestureDetector(
                    onTap: () => setState(() => _exportFormat = fmt),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: cardColor,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: selected
                              ? WoodTokens.accentTerracotta
                              : borderColor,
                          width: selected ? 1.8 : 1,
                        ),
                      ),
                      child: Text(
                        '.${fmt.extension.toUpperCase()}',
                        style: TextStyle(
                          fontWeight:
                              selected ? FontWeight.w700 : FontWeight.w500,
                          color: selected ? WoodTokens.accentTerracotta : null,
                        ),
                      ),
                    ),
                  ),
                ),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          Text('范围', style: theme.textTheme.bodySmall),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: cardColor,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: borderColor),
            ),
            child: Column(
              children: [
                CheckboxListTile(
                  dense: true,
                  activeColor: WoodTokens.accentTerracotta,
                  value: _includeCover,
                  title: const Text('封面与简介'),
                  onChanged: (v) => setState(() => _includeCover = v ?? true),
                ),
                CheckboxListTile(
                  dense: true,
                  activeColor: WoodTokens.accentTerracotta,
                  value: _includeCodex,
                  title: Text('设定 · ${codex.length} 条'),
                  onChanged: (v) => setState(() => _includeCodex = v ?? true),
                ),
                if (_includeCodex && codex.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: CodexCategory.values.map((cat) {
                        final selected = _exportCodexCategories.contains(cat);
                        return FilterChip(
                          label: Text(cat.label, style: const TextStyle(fontSize: 12)),
                          selected: selected,
                          selectedColor: WoodTokens.accentTerracottaSoft,
                          onSelected: (on) {
                            setState(() {
                              if (on) {
                                _exportCodexCategories.add(cat);
                              } else {
                                _exportCodexCategories.remove(cat);
                              }
                            });
                          },
                        );
                      }).toList(),
                    ),
                  ),
                Divider(height: 1, color: borderColor),
                CheckboxListTile(
                  dense: true,
                  activeColor: WoodTokens.accentTerracotta,
                  value: _exportAllChapters,
                  title: Text('全部章节 · ${chapters.length} 章'),
                  onChanged: (v) {
                    setState(() {
                      _exportAllChapters = v ?? true;
                      if (!_exportAllChapters) {
                        _selectedChapterIds.clear();
                      }
                    });
                  },
                ),
                if (!_exportAllChapters && chapters.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Text(
                              '已选 ${_selectedChapterIds.length} / ${chapters.length} 章',
                              style: theme.textTheme.bodySmall,
                            ),
                            const Spacer(),
                            TextButton(
                              style: TextButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 8,
                                  vertical: 2,
                                ),
                                minimumSize: Size.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              ),
                              onPressed: () {
                                setState(() {
                                  if (_selectedChapterIds.length ==
                                      chapters.length) {
                                    _selectedChapterIds.clear();
                                  } else {
                                    _selectedChapterIds
                                      ..clear()
                                      ..addAll(chapters.map((c) => c.id));
                                  }
                                });
                              },
                              child: Text(
                                _selectedChapterIds.length == chapters.length
                                    ? '清空'
                                    : '全选',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: chapters.map((ch) {
                            final sel = _selectedChapterIds.contains(ch.id);
                            return FilterChip(
                              label: Text(
                                ch.title,
                                style: const TextStyle(fontSize: 12),
                              ),
                              selected: sel,
                              selectedColor: WoodTokens.accentTerracottaSoft,
                              onSelected: (on) {
                                setState(() {
                                  if (on) {
                                    _selectedChapterIds.add(ch.id);
                                  } else {
                                    _selectedChapterIds.remove(ch.id);
                                  }
                                });
                              },
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (_exportFormat != ExportFormat.txt) ...[
            const SizedBox(height: 16),
            Text('样式', style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: cardColor,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: borderColor),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile.adaptive(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    activeTrackColor: WoodTokens.accentTerracotta,
                    value: _preserveRichStyles,
                    title: const Text('保留文字颜色与局部字号'),
                    onChanged: (v) => setState(() => _preserveRichStyles = v),
                  ),
                  if (_exportFormat == ExportFormat.pdf)
                    SwitchListTile.adaptive(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      activeTrackColor: WoodTokens.accentTerracotta,
                      value: _pdfWarmPaper,
                      title: const Text('PDF 奶油纸底色'),
                      onChanged: (v) => setState(() => _pdfWarmPaper = v),
                    ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: EditorFontFamily.values.map((f) {
                      return ChoiceChip(
                        label: Text(f.label),
                        selected: _exportFont == f,
                        selectedColor: WoodTokens.accentTerracottaSoft,
                        onSelected: (_) => setState(() => _exportFont = f),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Text(
                        '字号 ${_exportFontSize.round()} pt',
                        style: theme.textTheme.bodySmall,
                      ),
                      Expanded(
                        child: Slider(
                          value: _exportFontSize,
                          min: 10,
                          max: 16,
                          divisions: 6,
                          activeColor: WoodTokens.accentTerracotta,
                          onChanged: (v) => setState(() => _exportFontSize = v),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 20),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: WoodTokens.accentTerracotta,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(vertical: 15),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              onPressed: _isExporting
                  ? null
                  : () => _runExport(book, volumes, chapters, codex),
              child: _isExporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : Text(
                      '导出 ${_exportFormat.extension.toUpperCase()}',
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CodexModeButton extends StatelessWidget {
  const _CodexModeButton({
    required this.label,
    required this.icon,
    required this.selected,
    required this.skin,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final PaperSkin skin;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final fg = selected
        ? WoodTokens.accentTerracotta
        : WoodTokens.subtleInkFor(skin);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: selected ? WoodTokens.cardFor(skin) : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 15, color: fg),
            const SizedBox(width: 4),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                color: fg,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

