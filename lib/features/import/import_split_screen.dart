import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/cjk_word_counter.dart';
import '../../core/utils/color_utils.dart';
import '../../domain/import/chapter_splitter_service.dart';
import '../../domain/models/entities.dart';
import '../../providers/app_providers.dart';
import '../studio/work_studio_screen.dart';

/// Imports one or multiple `.txt` / `.docx` files:
/// - Single long file: automatically splits into chapters (Smart Heading / Word Count / Custom Delimiter).
/// - Multiple files (e.g. 10 chapter files of the same story): automatically sorts in natural
///   Arabic + Chinese numeral order, maps each file to 第1章 / 第2章 / 第3章... OR merges & auto-splits,
///   with drag-and-drop reorder, chapter rename, and preview before importing.
class ImportSplitScreen extends ConsumerStatefulWidget {
  const ImportSplitScreen({
    super.key,
    this.targetBook,
  });

  final Book? targetBook;

  @override
  ConsumerState<ImportSplitScreen> createState() => _ImportSplitScreenState();
}

class _ImportSplitScreenState extends ConsumerState<ImportSplitScreen> {
  final TextEditingController _bookTitleCtrl = TextEditingController();
  final TextEditingController _delimiterCtrl = TextEditingController(text: '###');
  final TextEditingController _previewSearchCtrl = TextEditingController();
  final Uuid _uuid = const Uuid();

  List<ImportedSourceFile> _sourceFiles = [];
  MultiFileImportMode _multiMode = MultiFileImportMode.oneFilePerChapter;
  bool _autoNumberChapters = true;

  SplitMode _mode = SplitMode.smartHeading;
  int _wordsPerChapter = 3000;
  bool _includeLooseNumbers = false;
  Color _coverColor = WoodTokens.coverSwatches.first;
  List<SplitChapterDraft> _drafts = [];
  bool _loadingFile = false;
  bool _importing = false;
  String _previewQuery = '';

  @override
  void initState() {
    super.initState();
    if (widget.targetBook != null) {
      _bookTitleCtrl.text = widget.targetBook!.title;
    }
  }

  @override
  void dispose() {
    _bookTitleCtrl.dispose();
    _delimiterCtrl.dispose();
    _previewSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickFiles({bool append = false}) async {
    setState(() => _loadingFile = true);
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: append ? '继续添加章节文档' : '选择一个或多个小说文档',
        type: FileType.custom,
        allowedExtensions: ['txt', 'docx'],
      );
      if (files.isEmpty) {
        if (mounted) setState(() => _loadingFile = false);
        return;
      }

      final loaded = <ImportedSourceFile>[];
      var skippedCount = 0;
      for (final picked in files) {
        try {
          final bytes = await picked.readAsBytes();
          final extracted = ChapterSplitterService.extractPlainTextFromFileBytes(
            bytes,
            picked.name,
          ).trim();
          if (extracted.isEmpty) {
            skippedCount++;
            continue;
          }
          loaded.add(
            ImportedSourceFile(
              id: _uuid.v4(),
              fileName: picked.name,
              baseName: p.basenameWithoutExtension(picked.name),
              content: extracted,
              wordCount: CjkWordCounter.count(extracted),
            ),
          );
        } catch (_) {
          skippedCount++;
        }
      }

      if (loaded.isEmpty) {
        if (mounted) {
          setState(() => _loadingFile = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('所选文件内容为空或无法读取')),
          );
        }
        return;
      }

      final combined = append ? [..._sourceFiles, ...loaded] : loaded;
      final sorted = ChapterSplitterService.sortFilesNaturally(combined);

      setState(() {
        _sourceFiles = sorted;
        if (widget.targetBook == null && _bookTitleCtrl.text.trim().isEmpty) {
          _bookTitleCtrl.text = sorted.length == 1
              ? sorted.first.baseName
              : _inferBookTitleFromMultiple(sorted);
        }
        _loadingFile = false;
      });
      _recomputeDrafts();

      if (mounted && skippedCount > 0) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已加载 ${loaded.length} 个文件，跳过 $skippedCount 个空白文件')),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _loadingFile = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('读取文件失败：$e')),
        );
      }
    }
  }

  /// Attempts to derive a clean story title if multiple files share a common prefix,
  /// otherwise falls back cleanly to the first file's name.
  String _inferBookTitleFromMultiple(List<ImportedSourceFile> files) {
    if (files.isEmpty) return '新作品';
    final first = files.first.baseName;
    if (files.length == 1) return first;
    var prefix = first;
    for (final f in files.skip(1)) {
      while (prefix.isNotEmpty && !f.baseName.startsWith(prefix)) {
        prefix = prefix.substring(0, prefix.length - 1);
      }
    }
    final cleaned = prefix
        .replaceAll(RegExp(r'[\s_\-·—第0-9零一二三四五六七八九十]+$'), '')
        .trim();
    if (cleaned.length >= 2) return cleaned;
    return first;
  }

  void _recomputeDrafts() {
    if (_sourceFiles.isEmpty) {
      setState(() => _drafts = []);
      return;
    }
    final list = ChapterSplitterService.buildDraftsFromFiles(
      _sourceFiles,
      multiMode: _multiMode,
      autoNumberChapters: _autoNumberChapters,
      splitMode: _mode,
      wordsPerChapter: _wordsPerChapter,
      customDelimiter: _delimiterCtrl.text,
      includeLooseNumberHeadings: _includeLooseNumbers,
    );
    setState(() => _drafts = List<SplitChapterDraft>.from(list));
  }

  Future<void> _renameDraft(int index) async {
    final current = _drafts[index];
    final ctrl = TextEditingController(text: current.title);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('修改章节名'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: '章节标题'),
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
    final nextTitle = ctrl.text.trim();
    ctrl.dispose();
    if (ok == true && nextTitle.isNotEmpty) {
      setState(() {
        _drafts[index] = current.copyWith(title: nextTitle);
      });
    }
  }

  Future<void> _confirmImport() async {
    if (_importing || _drafts.isEmpty) return;
    setState(() => _importing = true);

    try {
      final repo = ref.read(repositoryProvider);
      final chapterPayloads = _drafts
          .map((d) => (title: d.title, content: d.content))
          .toList();

      if (widget.targetBook == null) {
        final fallbackTitle = _sourceFiles.isNotEmpty
            ? _sourceFiles.first.baseName
            : '未命名故事';
        final title = _bookTitleCtrl.text.trim().isEmpty
            ? fallbackTitle
            : _bookTitleCtrl.text.trim();
        final createdBook = await repo.createBookWithImportedChapters(
          title: title,
          coverColorHex: ColorUtils.toHex(_coverColor),
          coverTitleColorHex:
              ColorUtils.toHex(ColorUtils.autoReadableTextColor(_coverColor)),
          chapters: chapterPayloads,
        );
        triggerDataRefresh(ref);
        if (!mounted) return;
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => WorkStudioScreen(bookId: createdBook.id),
          ),
        );
      } else {
        await repo.importChaptersBatch(
          bookId: widget.targetBook!.id,
          chapters: chapterPayloads,
        );
        triggerDataRefresh(ref);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已导入 ${_drafts.length} 章')),
        );
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => _importing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导入失败：$e')),
        );
      }
    }
  }

  void _showChapterPreview(SplitChapterDraft draft) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.65,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 16, 16, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(draft.title, style: theme.textTheme.titleLarge),
                    ),
                    Text('${draft.wordCount} 字', style: theme.textTheme.bodySmall),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: SingleChildScrollView(
                  controller: scrollCtrl,
                  padding: const EdgeInsets.all(20),
                  child: Text(
                    draft.content.isEmpty ? '（空白章节）' : draft.content,
                    style: theme.textTheme.bodyLarge?.copyWith(height: 1.75),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final skin = ref.watch(appSettingsProvider).paperSkin;
    final theme = Theme.of(context);
    final cardBg = WoodTokens.cardFor(skin);
    final border = WoodTokens.dividerFor(skin);
    final totalWords = _drafts.fold<int>(0, (sum, d) => sum + d.wordCount);
    final isMultiFile = _sourceFiles.length > 1;
    final showSplitOptions =
        !isMultiFile || _multiMode == MultiFileImportMode.mergeAndAutoSplit;

    final filteredIndices = <int>[];
    for (var i = 0; i < _drafts.length; i++) {
      if (_previewQuery.isEmpty) {
        filteredIndices.add(i);
      } else {
        final q = _previewQuery.toLowerCase();
        if (_drafts[i].title.toLowerCase().contains(q) ||
            _drafts[i].content.toLowerCase().contains(q)) {
          filteredIndices.add(i);
        }
      }
    }

    return PaperBackground(
      skin: skin,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(widget.targetBook == null ? '导入文档与分章' : '导入章节'),
          actions: [
            if (_drafts.isNotEmpty)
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
                  onPressed: _importing ? null : _confirmImport,
                  child: _importing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Text('确认导入'),
                ),
              ),
          ],
        ),
        body: _sourceFiles.isEmpty
            ? Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 68,
                        height: 68,
                        decoration: BoxDecoration(
                          color: WoodTokens.surfaceFor(skin),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: const Icon(
                          Icons.file_open_outlined,
                          size: 32,
                          color: WoodTokens.woodOakWarm,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        '选择单个或多个 .txt / .docx',
                        style: theme.textTheme.titleLarge,
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '支持多文件批量归章排序，或单长文自动分章',
                        style: theme.textTheme.bodySmall,
                        textAlign: TextAlign.center,
                      ),
                      const SizedBox(height: 22),
                      FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: WoodTokens.accentTerracotta,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 24,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                          ),
                        ),
                        onPressed: _loadingFile ? null : () => _pickFiles(),
                        icon: _loadingFile
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.upload_file_rounded, size: 20),
                        label: Text(_loadingFile ? '读取中…' : '选择文件（可多选）'),
                      ),
                    ],
                  ),
                ),
              )
            : Column(
                children: [
                  // Top configuration card
                  Container(
                    margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: border),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                isMultiFile
                                    ? '已选 ${_sourceFiles.length} 个文件'
                                    : _sourceFiles.first.fileName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            TextButton(
                              onPressed: _loadingFile
                                  ? null
                                  : () => _pickFiles(append: true),
                              child: const Text('+ 添加'),
                            ),
                            TextButton(
                              onPressed:
                                  _loadingFile ? null : () => _pickFiles(),
                              child: const Text('重选'),
                            ),
                          ],
                        ),
                        if (widget.targetBook == null) ...[
                          const SizedBox(height: 6),
                          TextField(
                            controller: _bookTitleCtrl,
                            decoration: const InputDecoration(
                              labelText: '作品名称',
                              isDense: true,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 28,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: WoodTokens.coverSwatches.length,
                              separatorBuilder: (_, __) =>
                                  const SizedBox(width: 8),
                              itemBuilder: (_, i) {
                                final c = WoodTokens.coverSwatches[i];
                                final sel = ColorUtils.toHex(c) ==
                                    ColorUtils.toHex(_coverColor);
                                return GestureDetector(
                                  onTap: () => setState(() => _coverColor = c),
                                  child: Container(
                                    width: 26,
                                    height: 26,
                                    decoration: BoxDecoration(
                                      color: c,
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: sel
                                            ? WoodTokens.accentTerracotta
                                            : border,
                                        width: sel ? 2.2 : 1,
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                          ),
                        ],
                        if (isMultiFile) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: MultiFileImportMode.values.map((m) {
                              return ChoiceChip(
                                label: Text(m.label),
                                selected: _multiMode == m,
                                selectedColor: WoodTokens.accentTerracottaSoft,
                                onSelected: (_) {
                                  setState(() => _multiMode = m);
                                  _recomputeDrafts();
                                },
                              );
                            }).toList(),
                          ),
                          if (_multiMode ==
                              MultiFileImportMode.oneFilePerChapter)
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              activeColor: WoodTokens.accentTerracotta,
                              value: _autoNumberChapters,
                              title: Text(
                                '自动补齐「第1章 / 第2章…」序号',
                                style: theme.textTheme.bodySmall,
                              ),
                              onChanged: (v) {
                                setState(
                                    () => _autoNumberChapters = v ?? true);
                                _recomputeDrafts();
                              },
                            ),
                        ],
                        if (showSplitOptions) ...[
                          const SizedBox(height: 10),
                          Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: SplitMode.values.map((m) {
                              return ChoiceChip(
                                label: Text(m.label),
                                selected: _mode == m,
                                selectedColor: WoodTokens.accentTerracottaSoft,
                                onSelected: (_) {
                                  setState(() => _mode = m);
                                  _recomputeDrafts();
                                },
                              );
                            }).toList(),
                          ),
                          if (_mode == SplitMode.smartHeading)
                            CheckboxListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              activeColor: WoodTokens.accentTerracotta,
                              value: _includeLooseNumbers,
                              title: Text(
                                '同时识别数字序号行（如 01、一、）',
                                style: theme.textTheme.bodySmall,
                              ),
                              onChanged: (v) {
                                setState(
                                    () => _includeLooseNumbers = v ?? false);
                                _recomputeDrafts();
                              },
                            ),
                          if (_mode == SplitMode.fixedWordCount)
                            Row(
                              children: [
                                Text(
                                  '每章约 $_wordsPerChapter 字',
                                  style: theme.textTheme.bodySmall,
                                ),
                                Expanded(
                                  child: Slider(
                                    value: _wordsPerChapter.toDouble(),
                                    min: 1000,
                                    max: 10000,
                                    divisions: 18,
                                    activeColor: WoodTokens.accentTerracotta,
                                    onChanged: (v) {
                                      setState(
                                          () => _wordsPerChapter = v.round());
                                      _recomputeDrafts();
                                    },
                                  ),
                                ),
                              ],
                            ),
                          if (_mode == SplitMode.customDelimiter) ...[
                            const SizedBox(height: 8),
                            TextField(
                              controller: _delimiterCtrl,
                              onChanged: (_) => _recomputeDrafts(),
                              decoration: const InputDecoration(
                                labelText: '分隔符',
                                hintText: '例如 ### 或 ***',
                                isDense: true,
                              ),
                            ),
                          ],
                        ],
                      ],
                    ),
                  ),

                  // Summary & search inside split preview
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 0, 18, 8),
                    child: Row(
                      children: [
                        Text(
                          '共 ${_drafts.length} 章 · ${CjkWordCounter.formatCompact(totalWords)}',
                          style: theme.textTheme.bodySmall,
                        ),
                        const Spacer(),
                        SizedBox(
                          width: 145,
                          height: 34,
                          child: TextField(
                            controller: _previewSearchCtrl,
                            onChanged: (v) =>
                                setState(() => _previewQuery = v.trim()),
                            style: const TextStyle(fontSize: 12.5),
                            decoration: const InputDecoration(
                              hintText: '筛选章节',
                              prefixIcon: Icon(Icons.search_rounded, size: 16),
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 6,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  // Preview list of chapters (drag-to-reorder enabled when not filtered)
                  Expanded(
                    child: _previewQuery.isEmpty
                        ? ReorderableListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                            itemCount: _drafts.length,
                            onReorder: (oldIndex, newIndex) {
                              if (newIndex > oldIndex) newIndex--;
                              setState(() {
                                final item = _drafts.removeAt(oldIndex);
                                _drafts.insert(newIndex, item);
                                if (isMultiFile &&
                                    _multiMode ==
                                        MultiFileImportMode.oneFilePerChapter &&
                                    oldIndex < _sourceFiles.length &&
                                    newIndex <= _sourceFiles.length) {
                                  final f = _sourceFiles.removeAt(oldIndex);
                                  _sourceFiles.insert(newIndex, f);
                                }
                              });
                            },
                            itemBuilder: (_, i) => _buildDraftCard(
                              index: i,
                              draft: _drafts[i],
                              cardBg: cardBg,
                              border: border,
                              theme: theme,
                              showDragHandle: true,
                            ),
                          )
                        : ListView.builder(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                            itemCount: filteredIndices.length,
                            itemBuilder: (_, idx) {
                              final realIndex = filteredIndices[idx];
                              return _buildDraftCard(
                                index: realIndex,
                                draft: _drafts[realIndex],
                                cardBg: cardBg,
                                border: border,
                                theme: theme,
                                showDragHandle: false,
                              );
                            },
                          ),
                  ),
                ],
              ),
      ),
    );
  }

  Widget _buildDraftCard({
    required int index,
    required SplitChapterDraft draft,
    required Color cardBg,
    required Color border,
    required ThemeData theme,
    required bool showDragHandle,
  }) {
    final snippet = draft.content.replaceAll('\n', ' ').trim();
    return Container(
      key: ValueKey('draft_${index}_${draft.title}_${draft.wordCount}'),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => _showChapterPreview(draft),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
          child: Row(
            children: [
              if (showDragHandle)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: Icon(
                    Icons.drag_indicator_rounded,
                    size: 18,
                    color: theme.hintColor,
                  ),
                ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            draft.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '${draft.wordCount} 字',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                    if (snippet.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        snippet,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                tooltip: '重命名',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.edit_outlined, size: 17),
                onPressed: () => _renameDraft(index),
              ),
              IconButton(
                tooltip: '移除',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 17),
                onPressed: () {
                  setState(() {
                    _drafts.removeAt(index);
                    if (_sourceFiles.length > 1 &&
                        _multiMode == MultiFileImportMode.oneFilePerChapter &&
                        index < _sourceFiles.length) {
                      _sourceFiles.removeAt(index);
                    }
                  });
                },
              ),
            ],
          ),
        ),
      ),
    );
  }
}
