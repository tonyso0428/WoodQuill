import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/cjk_word_counter.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/rich_text_models.dart';
import '../../providers/app_providers.dart';

class PaperEditorScreen extends ConsumerStatefulWidget {
  const PaperEditorScreen({
    super.key,
    required this.book,
    required this.chapter,
  });

  final Book book;
  final Chapter chapter;

  @override
  ConsumerState<PaperEditorScreen> createState() => _PaperEditorScreenState();
}

class _PaperEditorScreenState extends ConsumerState<PaperEditorScreen>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();

  late TextEditingController _titleController;
  late WoodQuillRichController _richController;
  late EditorFontFamily _fontFamily;
  late double _fontSize;
  late bool _isCompleted;

  Timer? _debounceTimer;
  bool _isDirty = false;
  bool _isSaving = false;
  DateTime _lastSnapshotTime = DateTime.now();
  int _lastSnapshotWordCount = 0;
  int _currentWordCount = 0;
  String _prevPlainTextForAutoIndent = '';

  String _codexSearchQuery = '';
  CodexEntry? _expandedQuickPeekEntry;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);

    final skin = ref.read(appSettingsProvider).paperSkin;
    _fontFamily = EditorFontFamily.fromKey(widget.book.defaultFontFamily);
    _fontSize = widget.book.defaultFontSize.clamp(14.0, 28.0);
    _isCompleted = widget.chapter.isCompleted;

    _titleController = TextEditingController(text: widget.chapter.title);
    _richController = WoodQuillRichController.fromDeltaJson(
      widget.chapter.contentDeltaJson,
      isDarkMode: skin == PaperSkin.night,
    );
    _prevPlainTextForAutoIndent = _richController.text;
    _currentWordCount = CjkWordCounter.count(
      _richController.text,
      includePunctuation:
          ref.read(appSettingsProvider).includePunctuationInWordCount,
    );
    _lastSnapshotWordCount = _currentWordCount;

    _titleController.addListener(_onContentChanged);
    _richController.addListener(_onRichControllerChanged);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounceTimer?.cancel();
    _titleController.removeListener(_onContentChanged);
    _richController.removeListener(_onRichControllerChanged);
    _titleController.dispose();
    _richController.dispose();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.inactive ||
        state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      _flushSaveNow(createExitSnapshot: false);
    }
  }

  void _onRichControllerChanged() {
    final settings = ref.read(appSettingsProvider);
    final newText = _richController.text;

    // Gentle auto-indent when user presses Enter in Chinese prose
    if (settings.autoIndentOnEnter &&
        newText.length == _prevPlainTextForAutoIndent.length + 1 &&
        _richController.selection.isValid &&
        _richController.selection.isCollapsed) {
      final pos = _richController.selection.baseOffset;
      if (pos > 0 && newText.codeUnitAt(pos - 1) == 0x0A) {
        _prevPlainTextForAutoIndent = '$newText　　';
        _richController.insertSnippet('　　');
        return;
      }
    }
    _prevPlainTextForAutoIndent = newText;
    _onContentChanged();
  }

  void _onContentChanged() {
    final includePunct =
        ref.read(appSettingsProvider).includePunctuationInWordCount;
    final wc = CjkWordCounter.count(
      _richController.text,
      includePunctuation: includePunct,
    );

    if (mounted) {
      setState(() {
        _currentWordCount = wc;
        _isDirty = true;
      });
    }

    _debounceTimer?.cancel();
    _debounceTimer = Timer(const Duration(milliseconds: 800), () {
      _flushSaveNow(createExitSnapshot: false);
    });
  }

  Future<void> _flushSaveNow({bool createExitSnapshot = false}) async {
    _debounceTimer?.cancel();
    if (!_isDirty && !createExitSnapshot) return;

    if (mounted) setState(() => _isSaving = true);
    final repo = ref.read(repositoryProvider);
    final deltaJson = _richController.toDeltaJson();
    final plainText = _richController.text;
    final includePunct =
        ref.read(appSettingsProvider).includePunctuationInWordCount;

    await repo.saveChapterContent(
      chapterId: widget.chapter.id,
      bookId: widget.book.id,
      title: _titleController.text,
      contentDeltaJson: deltaJson,
      plainText: plainText,
      includePunctuation: includePunct,
    );

    // Rolling periodic snapshot (every 10 min with >= 120 char delta, or on exit with changes)
    final now = DateTime.now();
    final wordDiff = (_currentWordCount - _lastSnapshotWordCount).abs();
    final shouldAutoSnapshot = (now.difference(_lastSnapshotTime).inMinutes >= 10 &&
            wordDiff >= 120) ||
        (createExitSnapshot && wordDiff >= 25);

    if (shouldAutoSnapshot && plainText.trim().isNotEmpty) {
      await repo.createSnapshot(
        chapterId: widget.chapter.id,
        contentDeltaJson: deltaJson,
        plainText: plainText,
        wordCount: _currentWordCount,
        triggerType: createExitSnapshot ? 'exit' : 'auto',
      );
      _lastSnapshotTime = now;
      _lastSnapshotWordCount = _currentWordCount;
    }

    triggerDataRefresh(ref);

    if (mounted) {
      setState(() {
        _isDirty = false;
        _isSaving = false;
      });
    }
  }

  Future<void> _saveBookTypographyPreference() async {
    final repo = ref.read(repositoryProvider);
    final fresh = await repo.getBookById(widget.book.id);
    if (fresh == null) return;
    await repo.updateBook(
      fresh.copyWith(
        defaultFontFamily: _fontFamily.key,
        defaultFontSize: _fontSize,
      ),
    );
    triggerDataRefresh(ref);
  }

  Future<void> _createManualSnapshot() async {
    await _flushSaveNow();
    await ref.read(repositoryProvider).createSnapshot(
          chapterId: widget.chapter.id,
          contentDeltaJson: _richController.toDeltaJson(),
          plainText: _richController.text,
          wordCount: _currentWordCount,
          triggerType: 'manual',
        );
    _lastSnapshotTime = DateTime.now();
    _lastSnapshotWordCount = _currentWordCount;
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已保存当前版本至时光机快照')),
      );
    }
  }

  Future<void> _openSnapshotsSheet() async {
    await _flushSaveNow();
    final snapshots =
        await ref.read(repositoryProvider).getSnapshots(widget.chapter.id);
    if (!mounted) return;

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.62,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                child: Row(
                  children: [
                    const Icon(Icons.history_rounded, color: WoodTokens.woodOakWarm),
                    const SizedBox(width: 8),
                    Text('章节时光机快照', style: theme.textTheme.titleLarge),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _createManualSnapshot();
                      },
                      icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                      label: const Text('手动留存'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: snapshots.isEmpty
                    ? Center(
                        child: Text(
                          '还没有历史快照，点击右上角「手动留存」\n或持续写作后将自动为你保存安全备份',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.all(16),
                        itemCount: snapshots.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) {
                          final snap = snapshots[i];
                          final timeLabel =
                              DateFormat('MM/dd HH:mm:ss').format(snap.createdAt);
                          final badge = switch (snap.triggerType) {
                            'manual' => '手动快照',
                            'pre_restore' => '恢复前自动备份',
                            'exit' => '退出保存',
                            _ => '自动快照',
                          };
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _confirmRestoreSnapshot(ctx, snap),
                            child: Container(
                              padding: const EdgeInsets.all(14),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surfaceContainerHighest
                                    .withValues(alpha: 0.55),
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: theme.dividerColor),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Text(timeLabel, style: theme.textTheme.titleMedium),
                                      const SizedBox(width: 8),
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
                                          badge,
                                          style: const TextStyle(
                                            fontSize: 11,
                                            color: WoodTokens.accentTerracotta,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ),
                                      const Spacer(),
                                      Text(
                                        '${snap.wordCount} 字',
                                        style: theme.textTheme.bodySmall,
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 6),
                                  Text(
                                    snap.plainText.trim().isEmpty
                                        ? '（空白内容）'
                                        : snap.plainText.replaceAll('\n', ' ').trim(),
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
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

  Future<void> _confirmRestoreSnapshot(
    BuildContext sheetCtx,
    ChapterSnapshot snap,
  ) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dCtx) => AlertDialog(
        title: const Text('恢复到这个版本？'),
        content: const Text(
          '恢复前系统会自动把你当前的内容另存一份安全快照，随时可以反悔。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dCtx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: WoodTokens.accentTerracotta,
            ),
            onPressed: () => Navigator.pop(dCtx, true),
            child: const Text('确认恢复'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    // Preserve current draft before restoring
    await ref.read(repositoryProvider).createSnapshot(
          chapterId: widget.chapter.id,
          contentDeltaJson: _richController.toDeltaJson(),
          plainText: _richController.text,
          wordCount: _currentWordCount,
          triggerType: 'pre_restore',
        );

    _richController.loadDeltaJson(snap.contentDeltaJson);
    _prevPlainTextForAutoIndent = _richController.text;
    _isDirty = true;
    await _flushSaveNow();

    if (sheetCtx.mounted) Navigator.pop(sheetCtx);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已成功恢复至所选历史版本')),
      );
    }
  }

  void _openFontAndPaperSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          final settings = ref.watch(appSettingsProvider);
          final theme = Theme.of(ctx);
          return Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 28),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('排版与稿纸设置', style: theme.textTheme.titleLarge),
                const SizedBox(height: 16),
                Text('正文字体（选中文字时可局部换字体，未选中时切换整章）',
                    style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 10,
                  children: EditorFontFamily.values.map((f) {
                    final selected = _fontFamily == f;
                    return ChoiceChip(
                      label: Text(
                        f.label,
                        style: TextStyle(fontFamily: f.flutterFamily),
                      ),
                      selected: selected,
                      selectedColor: WoodTokens.accentTerracottaSoft,
                      onSelected: (_) {
                        final hasSel = _richController.selection.isValid &&
                            !_richController.selection.isCollapsed;
                        if (hasSel) {
                          _richController.setSelectionFontFamily(f.key);
                          _onContentChanged();
                        } else {
                          setState(() => _fontFamily = f);
                          setSheetState(() {});
                          _saveBookTypographyPreference();
                        }
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 16),
                Text('稿纸纸感底色', style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _PaperSkinPill(
                      label: '燕麦奶油',
                      color: WoodTokens.paperCream,
                      selected: settings.paperSkin == PaperSkin.cream,
                      onTap: () {
                        ref.read(appSettingsProvider.notifier).update(
                              settings.copyWith(paperSkin: PaperSkin.cream),
                            );
                        _richController.isDarkMode = false;
                        setSheetState(() {});
                      },
                    ),
                    const SizedBox(width: 10),
                    _PaperSkinPill(
                      label: '暖杏手账',
                      color: WoodTokens.paperApricot,
                      selected: settings.paperSkin == PaperSkin.apricot,
                      onTap: () {
                        ref.read(appSettingsProvider.notifier).update(
                              settings.copyWith(paperSkin: PaperSkin.apricot),
                            );
                        _richController.isDarkMode = false;
                        setSheetState(() {});
                      },
                    ),
                    const SizedBox(width: 10),
                    _PaperSkinPill(
                      label: '夜间暖炭',
                      color: WoodTokens.cozyNightBg,
                      textColor: WoodTokens.cozyNightInk,
                      selected: settings.paperSkin == PaperSkin.night,
                      onTap: () {
                        ref.read(appSettingsProvider.notifier).update(
                              settings.copyWith(paperSkin: PaperSkin.night),
                            );
                        _richController.isDarkMode = true;
                        setSheetState(() {});
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Text(
                      '行距 ${settings.editorLineHeight.toStringAsFixed(1)}x',
                      style: theme.textTheme.bodySmall,
                    ),
                    Expanded(
                      child: Slider(
                        value: settings.editorLineHeight.clamp(1.4, 2.3),
                        min: 1.4,
                        max: 2.3,
                        divisions: 9,
                        activeColor: WoodTokens.accentTerracotta,
                        onChanged: (v) {
                          ref.read(appSettingsProvider.notifier).update(
                                settings.copyWith(editorLineHeight: v),
                              );
                          setSheetState(() {});
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          );
        },
      ),
    );
  }

  void _openInkAndHighlightSheet() {
    showModalBottomSheet<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        final active = _richController.activeStyle;
        return Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('文字墨色与高亮标记', style: theme.textTheme.titleLarge),
              const SizedBox(height: 4),
              Text(
                '提示：导出时可选择「保留彩色标记」或一键切换「纯净黑字交稿版」',
                style: theme.textTheme.bodySmall,
              ),
              const SizedBox(height: 14),
              Text('文字颜色', style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: WoodTokens.editorInkColors.map((c) {
                  final selected = active.colorHex == c.hex;
                  return GestureDetector(
                    onTap: () {
                      _richController.setInkColor(c.hex);
                      _onContentChanged();
                      Navigator.pop(ctx);
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: c.swatch,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected
                                  ? WoodTokens.accentTerracotta
                                  : theme.dividerColor,
                              width: selected ? 2.5 : 1,
                            ),
                          ),
                          child: selected
                              ? const Icon(Icons.check, size: 16, color: Colors.white)
                              : null,
                        ),
                        const SizedBox(height: 4),
                        Text(c.name, style: const TextStyle(fontSize: 11)),
                      ],
                    ),
                  );
                }).toList(),
              ),
              const SizedBox(height: 16),
              Text('荧光标记底色', style: theme.textTheme.bodySmall),
              const SizedBox(height: 8),
              Wrap(
                spacing: 12,
                runSpacing: 10,
                children: WoodTokens.editorHighlightColors.map((h) {
                  final selected = active.backgroundHex == h.hex;
                  return GestureDetector(
                    onTap: () {
                      _richController.setHighlightColor(h.hex);
                      _onContentChanged();
                      Navigator.pop(ctx);
                    },
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 34,
                          height: 34,
                          decoration: BoxDecoration(
                            color: h.hex == null ? theme.cardColor : h.swatch,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected
                                  ? WoodTokens.accentTerracotta
                                  : theme.dividerColor,
                              width: selected ? 2.5 : 1.2,
                            ),
                          ),
                          child: h.hex == null
                              ? Icon(Icons.format_color_reset_rounded,
                                  size: 16, color: theme.hintColor)
                              : (selected
                                  ? const Icon(Icons.check,
                                      size: 16, color: WoodTokens.inkEspresso)
                                  : null),
                        ),
                        const SizedBox(height: 4),
                        Text(h.name, style: const TextStyle(fontSize: 11)),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ],
          ),
        );
      },
    );
  }

  void _adjustFontSize(double delta) {
    final hasSel = _richController.selection.isValid &&
        !_richController.selection.isCollapsed;
    if (hasSel) {
      final current = _richController.activeStyle.fontSizePt ?? _fontSize;
      _richController.setSelectionFontSize((current + delta).clamp(13.0, 30.0));
      _onContentChanged();
    } else {
      setState(() {
        _fontSize = (_fontSize + delta).clamp(13.0, 28.0);
      });
      _saveBookTypographyPreference();
    }
  }

  @override
  Widget build(BuildContext context) {
    final settings = ref.watch(appSettingsProvider);
    final skin = settings.paperSkin;
    _richController.isDarkMode = skin == PaperSkin.night;
    final theme = Theme.of(context);
    final ink = WoodTokens.inkFor(skin);
    final subtle = WoodTokens.subtleInkFor(skin);
    final activeStyle = _richController.activeStyle;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        await _flushSaveNow(createExitSnapshot: true);
        if (context.mounted) Navigator.pop(context);
      },
      child: PaperBackground(
        skin: skin,
        child: Scaffold(
          key: _scaffoldKey,
          backgroundColor: Colors.transparent,
          endDrawer: _buildCodexQuickPeekDrawer(skin, theme),
          appBar: AppBar(
            leading: IconButton(
              icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 19),
              onPressed: () async {
                await _flushSaveNow(createExitSnapshot: true);
                if (context.mounted) Navigator.pop(context);
              },
            ),
            titleSpacing: 0,
            title: Row(
              children: [
                Flexible(
                  child: Text(
                    '$_currentWordCount 字',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: subtle,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: _isSaving || _isDirty
                        ? WoodTokens.accentTerracotta
                        : WoodTokens.statusMatcha,
                  ),
                ),
                const SizedBox(width: 4),
                Text(
                  _isSaving ? '保存中' : (_isDirty ? '编辑中' : '已保存'),
                  style: TextStyle(fontSize: 12, color: subtle),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: '设定速查小抄（也可右缘左滑）',
                icon: const Icon(Icons.auto_stories_outlined, size: 21),
                onPressed: () => _scaffoldKey.currentState?.openEndDrawer(),
              ),
              IconButton(
                tooltip: '章节时光机快照',
                icon: const Icon(Icons.history_rounded, size: 21),
                onPressed: _openSnapshotsSheet,
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: (action) async {
                  switch (action) {
                    case 'format':
                      _richController.autoFormatChineseParagraphs();
                      _prevPlainTextForAutoIndent = _richController.text;
                      _onContentChanged();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已整理为标准段首两格缩进')),
                        );
                      }
                    case 'paper':
                      _openFontAndPaperSheet();
                    case 'snapshot':
                      await _createManualSnapshot();
                    case 'toggle_complete':
                      setState(() => _isCompleted = !_isCompleted);
                      await _flushSaveNow();
                      final fresh = await ref
                          .read(repositoryProvider)
                          .getChapterById(widget.chapter.id);
                      if (fresh != null) {
                        await ref
                            .read(repositoryProvider)
                            .updateChapterMeta(fresh.copyWith(isCompleted: _isCompleted));
                        triggerDataRefresh(ref);
                      }
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'format',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.format_indent_increase_rounded, size: 20),
                      title: Text('一键规范排版（首行缩进）'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'paper',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.style_outlined, size: 20),
                      title: Text('字体与稿纸底色'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'snapshot',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.bookmark_add_outlined, size: 20),
                      title: Text('立即保存历史快照'),
                    ),
                  ),
                  PopupMenuItem(
                    value: 'toggle_complete',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        _isCompleted
                            ? Icons.edit_note_rounded
                            : Icons.check_circle_outline_rounded,
                        size: 20,
                      ),
                      title: Text(_isCompleted ? '改回草稿状态' : '标记本章已完稿'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              Divider(height: 1, color: WoodTokens.dividerFor(skin)),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 100),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Clean Chapter Heading Input
                      TextField(
                        controller: _titleController,
                        style: TextStyle(
                          fontFamily: _fontFamily.flutterFamily,
                          fontSize: (_fontSize + 5.5).clamp(20.0, 30.0),
                          fontWeight: FontWeight.w700,
                          color: ink,
                          height: 1.35,
                        ),
                        decoration: InputDecoration(
                          hintText: '输入章节标题…',
                          hintStyle: TextStyle(color: subtle.withValues(alpha: 0.55)),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          contentPadding: EdgeInsets.zero,
                        ),
                        maxLines: null,
                      ),
                      const SizedBox(height: 14),
                      // Distraction-Free Rich Prose Editor
                      TextField(
                        controller: _richController,
                        maxLines: null,
                        minLines: 18,
                        keyboardType: TextInputType.multiline,
                        style: TextStyle(
                          fontFamily: _fontFamily.flutterFamily,
                          fontSize: _fontSize,
                          color: ink,
                          height: settings.editorLineHeight,
                          letterSpacing: 0.3,
                        ),
                        decoration: InputDecoration(
                          hintText: '在微黄稿纸上，慢慢写下你的故事…\n\n（右缘左滑可随时呼出角色与世界观设定速查）',
                          hintStyle: TextStyle(
                            color: subtle.withValues(alpha: 0.5),
                            height: 1.8,
                          ),
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              // Floating Latte Capsule Formatting & Chinese Punctuation Bar
              _buildFloatingToolbar(skin, settings.preferCornerQuotes, activeStyle),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFloatingToolbar(
    PaperSkin skin,
    bool preferCornerQuotes,
    RichRunStyle activeStyle,
  ) {
    final barBg = WoodTokens.surfaceFor(skin);
    final border = WoodTokens.dividerFor(skin);
    final ink = WoodTokens.inkFor(skin);
    final quoteOpen = preferCornerQuotes ? '「' : '“';
    final quoteClose = preferCornerQuotes ? '」' : '”';

    return SafeArea(
      top: false,
      child: Container(
        margin: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: barBg,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: border),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: skin == PaperSkin.night ? 0.3 : 0.08),
              blurRadius: 12,
              offset: const Offset(0, 4),
            ),
          ],
        ),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              // Font & paper sheet
              _ToolbarChip(
                label: 'Aa',
                tooltip: '字体与纸张',
                onTap: _openFontAndPaperSheet,
                textColor: ink,
              ),
              const SizedBox(width: 4),
              // Font size step controls
              _ToolbarChip(
                label: 'A-',
                tooltip: '减小字号',
                onTap: () => _adjustFontSize(-1),
                textColor: ink,
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  '${(activeStyle.fontSizePt ?? _fontSize).round()}',
                  style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: ink,
                  ),
                ),
              ),
              _ToolbarChip(
                label: 'A+',
                tooltip: '增大字号',
                onTap: () => _adjustFontSize(1),
                textColor: ink,
              ),
              _ToolbarDivider(color: border),
              // Bold / Italic / Underline
              _ToolbarChip(
                label: 'B',
                bold: true,
                active: activeStyle.bold,
                tooltip: '加粗',
                onTap: () {
                  _richController.toggleBold();
                  _onContentChanged();
                },
                textColor: ink,
              ),
              _ToolbarChip(
                label: 'I',
                italic: true,
                active: activeStyle.italic,
                tooltip: '斜体',
                onTap: () {
                  _richController.toggleItalic();
                  _onContentChanged();
                },
                textColor: ink,
              ),
              _ToolbarChip(
                label: 'U',
                underline: true,
                active: activeStyle.underline,
                tooltip: '下划线',
                onTap: () {
                  _richController.toggleUnderline();
                  _onContentChanged();
                },
                textColor: ink,
              ),
              const SizedBox(width: 4),
              // Quick Ink Color dots + full ink/highlight sheet trigger
              GestureDetector(
                onTap: _openInkAndHighlightSheet,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    color: activeStyle.colorHex != null || activeStyle.backgroundHex != null
                        ? WoodTokens.accentTerracottaSoft
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    children: [
                      _InkMiniDot(color: WoodTokens.inkEspresso),
                      const SizedBox(width: 3),
                      _InkMiniDot(color: WoodTokens.accentTerracotta),
                      const SizedBox(width: 3),
                      _InkMiniDot(color: WoodTokens.statusMatcha),
                    ],
                  ),
                ),
              ),
              _ToolbarDivider(color: border),
              // Chinese punctuation shortcuts
              _ToolbarChip(
                label: '$quoteOpen $quoteClose',
                tooltip: '成对引号',
                onTap: () => _richController.insertPairedQuotes(quoteOpen, quoteClose),
                textColor: ink,
              ),
              _ToolbarChip(
                label: '——',
                tooltip: '破折号',
                onTap: () => _richController.insertSnippet('——'),
                textColor: ink,
              ),
              _ToolbarChip(
                label: '……',
                tooltip: '省略号',
                onTap: () => _richController.insertSnippet('……'),
                textColor: ink,
              ),
              _ToolbarChip(
                label: '缩进',
                tooltip: '插入两格全角缩进',
                onTap: () => _richController.insertSnippet('　　'),
                textColor: ink,
              ),
              _ToolbarDivider(color: border),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '撤销',
                icon: Icon(
                  Icons.undo_rounded,
                  size: 19,
                  color: _richController.canUndo ? ink : ink.withValues(alpha: 0.3),
                ),
                onPressed: _richController.canUndo
                    ? () {
                        _richController.undo();
                        _onContentChanged();
                      }
                    : null,
              ),
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: '重做',
                icon: Icon(
                  Icons.redo_rounded,
                  size: 19,
                  color: _richController.canRedo ? ink : ink.withValues(alpha: 0.3),
                ),
                onPressed: _richController.canRedo
                    ? () {
                        _richController.redo();
                        _onContentChanged();
                      }
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCodexQuickPeekDrawer(PaperSkin skin, ThemeData theme) {
    final codexAsync = ref.watch(codexEntriesProvider(widget.book.id));
    final cardBg = WoodTokens.cardFor(skin);
    final surfaceBg = WoodTokens.surfaceFor(skin);

    return Drawer(
      width: MediaQuery.of(context).size.width * 0.80,
      backgroundColor: cardBg,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(left: Radius.circular(24)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 12, 10),
              child: Row(
                children: [
                  const Icon(
                    Icons.auto_stories_rounded,
                    size: 20,
                    color: WoodTokens.accentTerracotta,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '设定速查小抄',
                      style: theme.textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close_rounded, size: 20),
                    onPressed: () => Navigator.pop(context),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                onChanged: (v) => setState(() => _codexSearchQuery = v.trim()),
                decoration: const InputDecoration(
                  hintText: '搜索角色、背景、地点…',
                  prefixIcon: Icon(Icons.search_rounded, size: 19),
                  isDense: true,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: codexAsync.when(
                loading: () => const Center(child: CircularProgressIndicator()),
                error: (e, _) => Center(child: Text('加载失败：$e')),
                data: (entries) {
                  final filtered = entries.where((e) {
                    if (_codexSearchQuery.isEmpty) return true;
                    final q = _codexSearchQuery.toLowerCase();
                    return e.title.toLowerCase().contains(q) ||
                        e.subtitle.toLowerCase().contains(q) ||
                        e.plainText.toLowerCase().contains(q);
                  }).toList();

                  if (filtered.isEmpty) {
                    return Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Text(
                          entries.isEmpty
                              ? '还没有添加角色或世界观设定。\n返回作品页「故事设定本」即可创建，写正文时随时右滑速查！'
                              : '没有找到匹配的设定词条',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final entry = filtered[i];
                      final expanded = _expandedQuickPeekEntry?.id == entry.id;
                      return GestureDetector(
                        onTap: () => setState(() {
                          _expandedQuickPeekEntry = expanded ? null : entry;
                        }),
                        child: AnimatedContainer(
                          duration: const Duration(milliseconds: 180),
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: surfaceBg.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(
                              color: entry.isPinned
                                  ? WoodTokens.woodBirchLight
                                  : WoodTokens.dividerFor(skin),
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
                                  if (entry.isPinned)
                                    const Icon(
                                      Icons.push_pin_rounded,
                                      size: 14,
                                      color: WoodTokens.woodOakWarm,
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
        ),
      ),
    );
  }
}

class _ToolbarChip extends StatelessWidget {
  const _ToolbarChip({
    required this.label,
    required this.onTap,
    required this.textColor,
    this.tooltip,
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.active = false,
  });

  final String label;
  final VoidCallback onTap;
  final Color textColor;
  final String? tooltip;
  final bool bold;
  final bool italic;
  final bool underline;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final child = InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
        decoration: BoxDecoration(
          color: active ? WoodTokens.accentTerracottaSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 13.5,
            fontWeight: bold || active ? FontWeight.w700 : FontWeight.w500,
            fontStyle: italic ? FontStyle.italic : FontStyle.normal,
            decoration: underline ? TextDecoration.underline : TextDecoration.none,
            color: active ? WoodTokens.accentTerracotta : textColor,
          ),
        ),
      ),
    );
    return tooltip != null ? Tooltip(message: tooltip!, child: child) : child;
  }
}

class _ToolbarDivider extends StatelessWidget {
  const _ToolbarDivider({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 1,
      height: 18,
      margin: const EdgeInsets.symmetric(horizontal: 6),
      color: color,
    );
  }
}

class _InkMiniDot extends StatelessWidget {
  const _InkMiniDot({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 11,
      height: 11,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 1),
      ),
    );
  }
}

class _PaperSkinPill extends StatelessWidget {
  const _PaperSkinPill({
    required this.label,
    required this.color,
    required this.selected,
    required this.onTap,
    this.textColor = WoodTokens.inkEspresso,
  });

  final String label;
  final Color color;
  final bool selected;
  final VoidCallback onTap;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 12),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: selected
                  ? WoodTokens.accentTerracotta
                  : WoodTokens.woodDivider,
              width: selected ? 2.2 : 1,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: textColor,
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}
