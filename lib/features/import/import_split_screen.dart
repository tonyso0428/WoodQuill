import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/cjk_word_counter.dart';
import '../../core/utils/color_utils.dart';
import '../../domain/import/chapter_splitter_service.dart';
import '../../domain/models/entities.dart';
import '../../providers/app_providers.dart';
import '../studio/work_studio_screen.dart';

/// Imports a long `.txt` or `.docx` file and automatically splits it into chapters.
/// If [targetBook] is null, creates a new book on the bookshelf; otherwise appends
/// the split chapters into [targetBook].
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

  String? _fileName;
  String _rawText = '';
  SplitMode _mode = SplitMode.smartHeading;
  int _wordsPerChapter = 3000;
  bool _includeLooseNumbers = false;
  Color _coverColor = WoodTokens.coverSwatches.first;
  List<SplitChapterDraft> _drafts = const [];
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

  Future<void> _pickFile() async {
    setState(() => _loadingFile = true);
    try {
      final files = await FilePicker.pickFiles(
        dialogTitle: '选择小说文档',
        type: FileType.custom,
        allowedExtensions: ['txt', 'docx'],
      );
      if (files.isEmpty) {
        if (mounted) setState(() => _loadingFile = false);
        return;
      }

      final picked = files.first;
      final bytes = await picked.readAsBytes();
      final extracted =
          ChapterSplitterService.extractPlainTextFromFileBytes(bytes, picked.name);

      if (extracted.trim().isEmpty) {
        if (mounted) {
          setState(() => _loadingFile = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('文件内容为空')),
          );
        }
        return;
      }

      final baseName = p.basenameWithoutExtension(picked.name);
      setState(() {
        _fileName = picked.name;
        _rawText = extracted;
        if (widget.targetBook == null && _bookTitleCtrl.text.trim().isEmpty) {
          _bookTitleCtrl.text = baseName;
        }
        _loadingFile = false;
      });
      _recomputeSplit();
    } catch (e) {
      if (mounted) {
        setState(() => _loadingFile = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('读取文件失败：$e')),
        );
      }
    }
  }

  void _recomputeSplit() {
    if (_rawText.isEmpty) return;
    final list = ChapterSplitterService.split(
      _rawText,
      mode: _mode,
      wordsPerChapter: _wordsPerChapter,
      customDelimiter: _delimiterCtrl.text,
      includeLooseNumberHeadings: _includeLooseNumbers,
    );
    setState(() => _drafts = list);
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
        final title = _bookTitleCtrl.text.trim().isEmpty
            ? (_fileName != null ? p.basenameWithoutExtension(_fileName!) : '未命名故事')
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

    final filteredDrafts = _previewQuery.isEmpty
        ? _drafts
        : _drafts.where((d) {
            final q = _previewQuery.toLowerCase();
            return d.title.toLowerCase().contains(q) ||
                d.content.toLowerCase().contains(q);
          }).toList();

    return PaperBackground(
      skin: skin,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(widget.targetBook == null ? '导入长文并分章' : '导入章节'),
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
        body: _rawText.isEmpty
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
                      Text('选择 .txt 或 .docx 文件', style: theme.textTheme.titleLarge),
                      const SizedBox(height: 8),
                      Text(
                        '自动识别章节标题或按字数切分',
                        style: theme.textTheme.bodySmall,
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
                        onPressed: _loadingFile ? null : _pickFile,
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
                        label: Text(_loadingFile ? '读取中…' : '选择文件'),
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
                                _fileName ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.titleMedium,
                              ),
                            ),
                            TextButton(
                              onPressed: _pickFile,
                              child: const Text('换文件'),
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
                              separatorBuilder: (_, __) => const SizedBox(width: 8),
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
                        const SizedBox(height: 12),
                        // Split mode selector pills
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
                                _recomputeSplit();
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
                              setState(() => _includeLooseNumbers = v ?? false);
                              _recomputeSplit();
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
                                    setState(() => _wordsPerChapter = v.round());
                                    _recomputeSplit();
                                  },
                                ),
                              ),
                            ],
                          ),
                        if (_mode == SplitMode.customDelimiter) ...[
                          const SizedBox(height: 8),
                          TextField(
                            controller: _delimiterCtrl,
                            onChanged: (_) => _recomputeSplit(),
                            decoration: const InputDecoration(
                              labelText: '分隔符',
                              hintText: '例如 ### 或 ***',
                              isDense: true,
                            ),
                          ),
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
                          '共切分 ${_drafts.length} 章 · ${CjkWordCounter.formatCompact(totalWords)}',
                          style: theme.textTheme.bodySmall,
                        ),
                        const Spacer(),
                        SizedBox(
                          width: 150,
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

                  // Preview list of split chapters
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
                      itemCount: filteredDrafts.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final draft = filteredDrafts[i];
                        final snippet = draft.content.replaceAll('\n', ' ').trim();
                        return InkWell(
                          borderRadius: BorderRadius.circular(14),
                          onTap: () => _showChapterPreview(draft),
                          child: Container(
                            padding: const EdgeInsets.all(13),
                            decoration: BoxDecoration(
                              color: cardBg,
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: border),
                            ),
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
                                    const SizedBox(width: 8),
                                    Text(
                                      '${draft.wordCount} 字',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ],
                                ),
                                if (snippet.isNotEmpty) ...[
                                  const SizedBox(height: 4),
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
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}
