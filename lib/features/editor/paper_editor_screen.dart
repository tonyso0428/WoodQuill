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
import '../search/global_search_screen.dart';
import 'editor_selection_menu.dart';
import 'editor_side_panel.dart';
import 'paragraph_reorder_screen.dart';
import 'version_diff_screen.dart';

class PaperEditorScreen extends ConsumerStatefulWidget {
  const PaperEditorScreen({
    super.key,
    required this.book,
    required this.chapter,
    this.initialSearchQuery,
  });

  final Book book;
  final Chapter chapter;
  final String? initialSearchQuery;

  @override
  ConsumerState<PaperEditorScreen> createState() => _PaperEditorScreenState();
}

class _PaperEditorScreenState extends ConsumerState<PaperEditorScreen>
    with WidgetsBindingObserver {
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final GlobalKey _scrollViewportKey = GlobalKey();
  final GlobalKey _bodyFieldKey = GlobalKey();
  final ScrollController _editorScrollCtrl = ScrollController();
  final FocusNode _bodyFocusNode = FocusNode();
  final FocusNode _findFocusNode = FocusNode();
  final TextEditingController _findCtrl = TextEditingController();
  bool _updatingSearchHighlight = false;

  late TextEditingController _titleController;
  late WoodQuillRichController _richController;
  late EditorFontFamily _fontFamily;
  late double _fontSize;
  late bool _isCompleted;

  // Parallel Versions (layers) state
  ChapterVersion? _currentVersion;
  int _versionCount = 1;
  int _drawerInitialTab = 0; // 0: 设定, 1: 留存, 2: 版本

  Timer? _debounceTimer;
  bool _isDirty = false;
  bool _isSaving = false;
  DateTime _lastSnapshotTime = DateTime.now();
  int _lastSnapshotWordCount = 0;
  int _currentWordCount = 0;
  String _prevPlainTextForAutoIndent = '';

  // In-chapter find state
  bool _showFindBar = false;
  List<int> _matchOffsets = const [];
  int _activeMatchIndex = -1;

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

    _initParallelVersions();

    final initQ = widget.initialSearchQuery?.trim();
    if (initQ != null && initQ.isNotEmpty) {
      _showFindBar = true;
      _findCtrl.text = initQ;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _runInChapterFind(initQ, jumpToFirst: true);
      });
    }
  }

  Future<void> _initParallelVersions() async {
    final repo = ref.read(repositoryProvider);
    final versions = await repo.ensureChapterVersions(widget.chapter);
    if (!mounted || versions.isEmpty) return;
    final active = versions.firstWhere(
      (v) => v.isActive,
      orElse: () => versions.first,
    );
    setState(() {
      _currentVersion = active;
      _versionCount = versions.length;
    });
    triggerDataRefresh(ref);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _debounceTimer?.cancel();
    _titleController.removeListener(_onContentChanged);
    _richController.removeListener(_onRichControllerChanged);
    _titleController.dispose();
    _richController.dispose();
    _findCtrl.dispose();
    _editorScrollCtrl.dispose();
    _bodyFocusNode.dispose();
    _findFocusNode.dispose();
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

  void _openSidePanelTab(int tabIndex) {
    setState(() => _drawerInitialTab = tabIndex);
    _scaffoldKey.currentState?.openEndDrawer();
  }

  // ---------------------------------------------------------------------------
  // Clipbox Stash (留存 / 剪下留存)
  // ---------------------------------------------------------------------------

  Future<void> _stashSelection({required bool cutFromArticle}) async {
    final selectedDoc = _richController.extractSelectedDocument();
    if (selectedDoc == null || selectedDoc.plainText.trim().isEmpty) return;

    await ref.read(repositoryProvider).createClipboxItem(
          bookId: widget.book.id,
          chapterId: widget.chapter.id,
          contentDeltaJson: selectedDoc.toDeltaJson(),
          plainText: selectedDoc.plainText,
        );
    triggerDataRefresh(ref);

    if (cutFromArticle) {
      _richController.deleteSelection();
      _prevPlainTextForAutoIndent = _richController.text;
      _onContentChanged();
    }

    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(cutFromArticle ? '已剪下并收入留存匣' : '已收入留存匣'),
          action: SnackBarAction(
            label: '查看',
            textColor: WoodTokens.woodBirchLight,
            onPressed: () => _openSidePanelTab(1),
          ),
        ),
      );
    }
  }

  void _insertFromClipbox(ClipboxItem item) {
    final doc = RichDocument.fromDeltaJson(item.contentDeltaJson);
    _richController.insertRichDocumentAtCursor(doc);
    _prevPlainTextForAutoIndent = _richController.text;
    _onContentChanged();
    _bodyFocusNode.requestFocus();
  }

  // ---------------------------------------------------------------------------
  // Paragraph Card Drag-and-Drop Reorder
  // ---------------------------------------------------------------------------

  Future<void> _openParagraphReorder() async {
    await _flushSaveNow();
    if (!mounted) return;
    final currentDoc = RichDocument(_richController.runs);
    final reorderedDoc = await Navigator.push<RichDocument?>(
      context,
      MaterialPageRoute(
        builder: (_) => ParagraphReorderScreen(
          bookId: widget.book.id,
          chapterId: widget.chapter.id,
          initialDocument: currentDoc,
          fontFamily: _fontFamily,
        ),
      ),
    );
    if (reorderedDoc == null || !mounted) return;
    _richController.replaceDocumentWithHistory(reorderedDoc);
    _prevPlainTextForAutoIndent = _richController.text;
    _isDirty = true;
    await _flushSaveNow();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已更新段落顺序')),
      );
    }
  }

  // ---------------------------------------------------------------------------
  // Parallel Chapter Versions (复制分叉 / 空白版本 / 切换 / 对比差异 / 设为主稿)
  // ---------------------------------------------------------------------------

  Future<void> _switchToVersion(ChapterVersion target) async {
    await _flushSaveNow();
    // Reload latest target from DB
    final versions =
        await ref.read(repositoryProvider).getChapterVersions(widget.chapter.id);
    final freshTarget = versions.firstWhere(
      (v) => v.id == target.id,
      orElse: () => target,
    );

    _richController.loadDeltaJson(freshTarget.contentDeltaJson);
    _prevPlainTextForAutoIndent = _richController.text;
    final includePunct =
        ref.read(appSettingsProvider).includePunctuationInWordCount;
    final wc = CjkWordCounter.count(
      _richController.text,
      includePunctuation: includePunct,
    );

    if (mounted) {
      setState(() {
        _currentVersion = freshTarget;
        _versionCount = versions.length;
        _currentWordCount = wc;
        _isDirty = false;
      });
    }
  }

  Future<void> _forkCurrentVersion() async {
    await _flushSaveNow();
    final nameCtrl = TextEditingController(text: '版本 ${_versionCount + 1}');
    if (!mounted) {
      nameCtrl.dispose();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('复制当前版本分叉'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '新版本名称',
            hintText: '例如：结局 B / 坦白线',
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
            child: const Text('创建并切换'),
          ),
        ],
      ),
    );
    final name = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (ok != true) return;

    final created = await ref.read(repositoryProvider).createChapterVersion(
          chapterId: widget.chapter.id,
          name: name,
          contentDeltaJson: _richController.toDeltaJson(),
          plainText: _richController.text,
          includePunctuation:
              ref.read(appSettingsProvider).includePunctuationInWordCount,
        );
    triggerDataRefresh(ref);
    if (mounted) {
      Navigator.pop(context); // close drawer
      await _switchToVersion(created);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已切换到「${created.name}」')),
        );
      }
    }
  }

  Future<void> _createBlankVersion() async {
    await _flushSaveNow();
    final nameCtrl = TextEditingController(text: '新构思 ${_versionCount + 1}');
    if (!mounted) {
      nameCtrl.dispose();
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建空白版本'),
        content: TextField(
          controller: nameCtrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: '版本名称'),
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
            child: const Text('创建并切换'),
          ),
        ],
      ),
    );
    final name = nameCtrl.text.trim();
    nameCtrl.dispose();
    if (ok != true) return;

    final created = await ref.read(repositoryProvider).createChapterVersion(
          chapterId: widget.chapter.id,
          name: name,
          contentDeltaJson: '[{"insert":"\\n"}]',
          plainText: '',
        );
    triggerDataRefresh(ref);
    if (mounted) {
      Navigator.pop(context);
      await _switchToVersion(created);
    }
  }

  Future<void> _promoteVersionToMain(ChapterVersion version) async {
    await _flushSaveNow();
    await ref.read(repositoryProvider).setActiveChapterVersion(
          bookId: widget.book.id,
          chapterId: widget.chapter.id,
          versionId: version.id,
        );
    triggerDataRefresh(ref);
    if (_currentVersion?.id == version.id) {
      setState(() => _currentVersion = version.copyWith(isActive: true));
    } else if (_currentVersion != null) {
      setState(() => _currentVersion = _currentVersion!.copyWith(isActive: false));
    }
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已将「${version.name}」设为主稿')),
      );
    }
  }

  Future<void> _renameVersion(ChapterVersion version) async {
    final ctrl = TextEditingController(text: version.name);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名版本'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(labelText: '版本名称'),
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
    final nextName = ctrl.text.trim();
    ctrl.dispose();
    if (ok != true || nextName.isEmpty) return;

    await ref.read(repositoryProvider).renameChapterVersion(version.id, nextName);
    triggerDataRefresh(ref);
    if (_currentVersion?.id == version.id && mounted) {
      setState(() => _currentVersion = _currentVersion!.copyWith(name: nextName));
    }
  }

  Future<void> _deleteVersion(ChapterVersion version) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('删除「${version.name}」？'),
        content: const Text('删除后无法恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: const Color(0xFFB84A39),
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;

    final deleted = await ref.read(repositoryProvider).deleteChapterVersion(
          bookId: widget.book.id,
          chapterId: widget.chapter.id,
          versionId: version.id,
        );
    if (!deleted) return;
    triggerDataRefresh(ref);

    final remaining =
        await ref.read(repositoryProvider).getChapterVersions(widget.chapter.id);
    if (!mounted || remaining.isEmpty) return;
    setState(() => _versionCount = remaining.length);
    if (_currentVersion?.id == version.id) {
      await _switchToVersion(remaining.first);
    }
  }

  Future<void> _openCompareVersions(List<ChapterVersion> versions) async {
    await _flushSaveNow();
    final freshVersions =
        await ref.read(repositoryProvider).getChapterVersions(widget.chapter.id);
    if (freshVersions.length < 2 || !mounted) return;

    final mainV = freshVersions.firstWhere(
      (v) => v.isActive,
      orElse: () => freshVersions.first,
    );
    final otherV = freshVersions.firstWhere(
      (v) => v.id != mainV.id,
      orElse: () => freshVersions.last,
    );

    final res = await Navigator.push<VersionDiffActionResult?>(
      context,
      MaterialPageRoute(
        builder: (_) => VersionDiffScreen(
          bookId: widget.book.id,
          chapterId: widget.chapter.id,
          versions: freshVersions,
          initialBaseId: mainV.id,
          initialTargetId:
              (_currentVersion != null && _currentVersion!.id != mainV.id)
                  ? _currentVersion!.id
                  : otherV.id,
        ),
      ),
    );
    if (res == null || !mounted) return;

    final target = freshVersions.firstWhere(
      (v) => v.id == res.versionId,
      orElse: () => mainV,
    );
    if (res.action == 'promote') {
      await _promoteVersionToMain(target);
      await _switchToVersion(target.copyWith(isActive: true));
    } else if (res.action == 'switch') {
      await _switchToVersion(target);
    }
  }

  // ---------------------------------------------------------------------------
  // In-chapter Find (focus-safe visual highlights + pixel-exact auto-scroll)
  // ---------------------------------------------------------------------------

  void _updateSearchHighlightsSafely(
    List<int> offsets,
    int queryLen,
    int activeIdx,
  ) {
    _updatingSearchHighlight = true;
    try {
      if (offsets.isEmpty || queryLen <= 0) {
        _richController.clearSearchHighlights();
      } else {
        _richController.setSearchHighlights(offsets, queryLen, activeIdx);
      }
    } finally {
      _updatingSearchHighlight = false;
    }
  }

  void _runInChapterFind(String rawQuery, {bool jumpToFirst = false}) {
    final q = rawQuery.trim();
    if (q.isEmpty) {
      _updateSearchHighlightsSafely(const [], 0, -1);
      setState(() {
        _matchOffsets = const [];
        _activeMatchIndex = -1;
      });
      return;
    }

    final lowerText = _richController.text.toLowerCase();
    final lowerQ = q.toLowerCase();
    final offsets = <int>[];
    var pos = 0;
    while (true) {
      final idx = lowerText.indexOf(lowerQ, pos);
      if (idx < 0) break;
      offsets.add(idx);
      pos = idx + lowerQ.length;
    }

    int nextActive;
    if (offsets.isEmpty) {
      nextActive = -1;
    } else if (jumpToFirst ||
        _activeMatchIndex < 0 ||
        _activeMatchIndex >= offsets.length) {
      nextActive = 0;
    } else {
      nextActive = _activeMatchIndex;
    }

    _updateSearchHighlightsSafely(offsets, q.length, nextActive);
    setState(() {
      _matchOffsets = offsets;
      _activeMatchIndex = nextActive;
    });

    if (offsets.isNotEmpty && nextActive >= 0) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _scrollToMatchAt(nextActive);
      });
    }
  }

  void _stepMatch(int delta) {
    final q = _findCtrl.text.trim();
    if (_matchOffsets.isEmpty || q.isEmpty) return;
    final next = (_activeMatchIndex + delta) % _matchOffsets.length;
    final wrapped = next < 0 ? _matchOffsets.length - 1 : next;
    _updateSearchHighlightsSafely(_matchOffsets, q.length, wrapped);
    setState(() => _activeMatchIndex = wrapped);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _scrollToMatchAt(wrapped);
    });
  }

  void _scrollToMatchAt(int matchIdx) {
    if (!mounted ||
        matchIdx < 0 ||
        matchIdx >= _matchOffsets.length ||
        !_editorScrollCtrl.hasClients) {
      return;
    }
    final start = _matchOffsets[matchIdx].clamp(0, _richController.text.length);
    final bodyBox =
        _bodyFieldKey.currentContext?.findRenderObject() as RenderBox?;
    final viewportBox =
        _scrollViewportKey.currentContext?.findRenderObject() as RenderBox?;
    if (bodyBox == null || viewportBox == null || !bodyBox.hasSize) return;

    final settings = ref.read(appSettingsProvider);
    final ink = WoodTokens.inkFor(settings.paperSkin);
    final baseStyle = TextStyle(
      fontFamily: _fontFamily.flutterFamily,
      fontSize: _fontSize,
      color: ink,
      height: settings.editorLineHeight,
      letterSpacing: 0.3,
    );

    final span = _richController.buildTextSpan(
      context: context,
      style: baseStyle,
      withComposing: false,
    );
    final painter = TextPainter(
      text: span,
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: bodyBox.size.width);

    final caretOffset =
        painter.getOffsetForCaret(TextPosition(offset: start), Rect.zero);
    painter.dispose();

    // Compute exact scroll offset of bodyField top relative to the scroll viewport
    final bodyGlobalY = bodyBox.localToGlobal(Offset.zero).dy;
    final viewportGlobalY = viewportBox.localToGlobal(Offset.zero).dy;
    final bodyTopInScroll =
        (bodyGlobalY - viewportGlobalY) + _editorScrollCtrl.offset;

    final matchYInScroll = bodyTopInScroll + caretOffset.dy;
    final viewportHeight = viewportBox.size.height;
    final targetOffset = (matchYInScroll - viewportHeight * 0.32).clamp(
      _editorScrollCtrl.position.minScrollExtent,
      _editorScrollCtrl.position.maxScrollExtent,
    );

    _editorScrollCtrl.animateTo(
      targetOffset,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  // ---------------------------------------------------------------------------
  // Auto-Save & Snapshots
  // ---------------------------------------------------------------------------

  void _onRichControllerChanged() {
    if (_updatingSearchHighlight) return;
    final settings = ref.read(appSettingsProvider);
    final newText = _richController.text;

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

    if (_currentVersion != null) {
      await repo.saveChapterVersionContent(
        versionId: _currentVersion!.id,
        chapterId: widget.chapter.id,
        bookId: widget.book.id,
        chapterTitle: _titleController.text,
        contentDeltaJson: deltaJson,
        plainText: plainText,
        isActiveVersion: _currentVersion!.isActive,
        includePunctuation: includePunct,
      );
    } else {
      await repo.saveChapterContent(
        chapterId: widget.chapter.id,
        bookId: widget.book.id,
        title: _titleController.text,
        contentDeltaJson: deltaJson,
        plainText: plainText,
        includePunctuation: includePunct,
      );
    }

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
        const SnackBar(content: Text('已保存当前版本')),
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
          initialChildSize: 0.6,
          minChildSize: 0.4,
          maxChildSize: 0.9,
          builder: (_, scrollCtrl) => Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 14, 16, 10),
                child: Row(
                  children: [
                    Text('历史快照', style: theme.textTheme.titleLarge),
                    const Spacer(),
                    TextButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _createManualSnapshot();
                      },
                      icon: const Icon(Icons.bookmark_add_outlined, size: 18),
                      label: const Text('保存当前'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: snapshots.isEmpty
                    ? Center(
                        child: Text('暂无历史快照', style: theme.textTheme.bodySmall),
                      )
                    : ListView.separated(
                        controller: scrollCtrl,
                        padding: const EdgeInsets.all(16),
                        itemCount: snapshots.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 10),
                        itemBuilder: (_, i) {
                          final snap = snapshots[i];
                          final timeLabel =
                              DateFormat('MM/dd HH:mm').format(snap.createdAt);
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
                                      Text(timeLabel,
                                          style: theme.textTheme.titleMedium),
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
                                        ? '空白'
                                        : snap.plainText
                                            .replaceAll('\n', ' ')
                                            .trim(),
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
        title: const Text('恢复到这个快照？'),
        content: const Text('当前内容会自动留存一份备份。'),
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
            child: const Text('恢复'),
          ),
        ],
      ),
    );
    if (ok != true) return;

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
        const SnackBar(content: Text('已恢复')),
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
                Text('排版与纸张', style: theme.textTheme.titleLarge),
                const SizedBox(height: 16),
                Text('字体', style: theme.textTheme.bodySmall),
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
                Text('纸张', style: theme.textTheme.bodySmall),
                const SizedBox(height: 8),
                Row(
                  children: [
                    _PaperSkinPill(
                      label: '奶油',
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
                      label: '暖杏',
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
                      label: '夜间',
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
              Text('颜色与高亮', style: theme.textTheme.titleLarge),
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
              Text('高亮', style: theme.textTheme.bodySmall),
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
          endDrawer: EditorSidePanel(
            key: ValueKey('drawer_$_drawerInitialTab'),
            bookId: widget.book.id,
            chapterId: widget.chapter.id,
            initialTab: _drawerInitialTab,
            currentVersionId: _currentVersion?.id,
            onInsertClipboxItem: _insertFromClipbox,
            onSwitchVersion: _switchToVersion,
            onForkCurrentVersion: _forkCurrentVersion,
            onCreateBlankVersion: _createBlankVersion,
            onPromoteVersionToMain: _promoteVersionToMain,
            onRenameVersion: _renameVersion,
            onDeleteVersion: _deleteVersion,
            onOpenCompareVersions: _openCompareVersions,
          ),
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
                Text(
                  '$_currentWordCount 字',
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: subtle,
                  ),
                ),
                const SizedBox(width: 7),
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
                if (_currentVersion != null && _versionCount > 1) ...[
                  const SizedBox(width: 8),
                  GestureDetector(
                    onTap: () => _openSidePanelTab(2),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2.5,
                      ),
                      decoration: BoxDecoration(
                        color: WoodTokens.surfaceFor(skin),
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: _currentVersion!.isActive
                              ? WoodTokens.dividerFor(skin)
                              : WoodTokens.accentTerracotta,
                        ),
                      ),
                      child: Text(
                        _currentVersion!.name,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: _currentVersion!.isActive
                              ? subtle
                              : WoodTokens.accentTerracotta,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              IconButton(
                tooltip: '查找',
                icon: Icon(
                  Icons.search_rounded,
                  size: 20,
                  color: _showFindBar ? WoodTokens.accentTerracotta : null,
                ),
                onPressed: () {
                  setState(() {
                    _showFindBar = !_showFindBar;
                    if (!_showFindBar) {
                      _matchOffsets = const [];
                      _activeMatchIndex = -1;
                      _updateSearchHighlightsSafely(const [], 0, -1);
                    }
                  });
                  if (_showFindBar) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      _findFocusNode.requestFocus();
                    });
                  }
                },
              ),
              IconButton(
                tooltip: '段落重排',
                icon: const Icon(Icons.view_agenda_outlined, size: 20),
                onPressed: _openParagraphReorder,
              ),
              IconButton(
                tooltip: '留存匣',
                icon: const Icon(Icons.bookmarks_outlined, size: 20),
                onPressed: () => _openSidePanelTab(1),
              ),
              IconButton(
                tooltip: '版本与设定',
                icon: const Icon(Icons.layers_outlined, size: 20),
                onPressed: () => _openSidePanelTab(2),
              ),
              PopupMenuButton<String>(
                icon: const Icon(Icons.more_horiz_rounded),
                onSelected: (action) async {
                  switch (action) {
                    case 'codex':
                      _openSidePanelTab(0);
                    case 'format':
                      _richController.autoFormatChineseParagraphs();
                      _prevPlainTextForAutoIndent = _richController.text;
                      _onContentChanged();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已整理段首缩进')),
                        );
                      }
                    case 'paper':
                      _openFontAndPaperSheet();
                    case 'snapshots':
                      await _openSnapshotsSheet();
                    case 'toggle_complete':
                      setState(() => _isCompleted = !_isCompleted);
                      await _flushSaveNow();
                      final fresh = await ref
                          .read(repositoryProvider)
                          .getChapterById(widget.chapter.id);
                      if (fresh != null) {
                        await ref
                            .read(repositoryProvider)
                            .updateChapterMeta(
                              fresh.copyWith(isCompleted: _isCompleted),
                            );
                        triggerDataRefresh(ref);
                      }
                  }
                },
                itemBuilder: (_) => [
                  const PopupMenuItem(
                    value: 'codex',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.auto_stories_outlined, size: 19),
                      title: Text('查看设定'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'format',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.format_indent_increase_rounded, size: 19),
                      title: Text('首行缩进整理'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'paper',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.style_outlined, size: 19),
                      title: Text('排版与纸张'),
                    ),
                  ),
                  const PopupMenuItem(
                    value: 'snapshots',
                    child: ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(Icons.history_rounded, size: 19),
                      title: Text('历史快照'),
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
                        size: 19,
                      ),
                      title: Text(_isCompleted ? '改回草稿' : '标记完稿'),
                    ),
                  ),
                ],
              ),
            ],
          ),
          body: Column(
            children: [
              Divider(height: 1, color: WoodTokens.dividerFor(skin)),
              if (_showFindBar) _buildInChapterFindBar(skin, theme),
              Expanded(
                key: _scrollViewportKey,
                child: SingleChildScrollView(
                  controller: _editorScrollCtrl,
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 100),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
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
                          hintText: '章节标题',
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
                      TextField(
                        key: _bodyFieldKey,
                        focusNode: _bodyFocusNode,
                        controller: _richController,
                        maxLines: null,
                        minLines: 18,
                        keyboardType: TextInputType.multiline,
                        contextMenuBuilder: (ctx, editableTextState) {
                          return EditorSelectionMenu(
                            editableTextState: editableTextState,
                            skin: skin,
                            onStash: (cut) => _stashSelection(cutFromArticle: cut),
                            onFindInChapter: _findSelectionInChapter,
                            onSearchInBook: _searchSelectionInBook,
                            onOpenClipbox: () => _openSidePanelTab(1),
                          );
                        },
                        style: TextStyle(
                          fontFamily: _fontFamily.flutterFamily,
                          fontSize: _fontSize,
                          color: ink,
                          height: settings.editorLineHeight,
                          letterSpacing: 0.3,
                        ),
                        decoration: InputDecoration(
                          hintText: '开始写作…',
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
              _buildFloatingToolbar(skin, settings.preferCornerQuotes, activeStyle),
            ],
          ),
        ),
      ),
    );
  }

  void _findSelectionInChapter(String query) {
    final trimmed = query.replaceAll('\n', ' ').trim();
    if (trimmed.isEmpty) return;
    setState(() {
      _showFindBar = true;
      _findCtrl.text = trimmed;
    });
    _runInChapterFind(trimmed, jumpToFirst: true);
  }

  Future<void> _searchSelectionInBook(String query) async {
    final trimmed = query.replaceAll('\n', ' ').trim();
    if (trimmed.isEmpty) return;
    await _flushSaveNow();
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GlobalSearchScreen(
          bookId: widget.book.id,
          bookTitle: widget.book.title,
          initialQuery: trimmed,
        ),
      ),
    );
  }

  Widget _buildInChapterFindBar(PaperSkin skin, ThemeData theme) {
    final countText = _findCtrl.text.trim().isEmpty
        ? ''
        : (_matchOffsets.isEmpty
            ? '0/0'
            : '${_activeMatchIndex + 1}/${_matchOffsets.length}');

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
      decoration: BoxDecoration(
        color: WoodTokens.surfaceFor(skin),
        border: Border(bottom: BorderSide(color: WoodTokens.dividerFor(skin))),
      ),
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _findCtrl,
              focusNode: _findFocusNode,
              autofocus: widget.initialSearchQuery == null,
              textInputAction: TextInputAction.search,
              onChanged: (v) => _runInChapterFind(v, jumpToFirst: true),
              onSubmitted: (_) => _stepMatch(1),
              style: const TextStyle(fontSize: 13.5),
              decoration: const InputDecoration(
                hintText: '在当前章节中查找…',
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              ),
            ),
          ),
          if (countText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(countText, style: theme.textTheme.bodySmall),
            ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '上一处',
            icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 22),
            onPressed: _matchOffsets.isEmpty ? null : () => _stepMatch(-1),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '下一处',
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 22),
            onPressed: _matchOffsets.isEmpty ? null : () => _stepMatch(1),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: '关闭',
            icon: const Icon(Icons.close_rounded, size: 19),
            onPressed: () {
              _updateSearchHighlightsSafely(const [], 0, -1);
              setState(() {
                _showFindBar = false;
                _findCtrl.clear();
                _matchOffsets = const [];
                _activeMatchIndex = -1;
              });
            },
          ),
        ],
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
              _ToolbarChip(
                label: 'Aa',
                tooltip: '字体与纸张',
                onTap: _openFontAndPaperSheet,
                textColor: ink,
              ),
              const SizedBox(width: 4),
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
              _ToolbarChip(
                label: '$quoteOpen $quoteClose',
                tooltip: '引号',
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
                tooltip: '首行缩进',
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
