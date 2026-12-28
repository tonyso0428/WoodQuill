import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../domain/models/paragraph_block.dart';
import '../../domain/models/rich_text_models.dart';
import '../../providers/app_providers.dart';

/// Displays the current chapter split into tactile rounded paragraph cards so the author
/// can freely drag-and-drop paragraphs (e.g. drag paragraph 2 below paragraph 3) while
/// preserving every inline rich-text style (bold, italic, color, highlight, font, size).
class ParagraphReorderScreen extends ConsumerStatefulWidget {
  const ParagraphReorderScreen({
    super.key,
    required this.bookId,
    required this.chapterId,
    required this.initialDocument,
    required this.fontFamily,
  });

  final String bookId;
  final String chapterId;
  final RichDocument initialDocument;
  final EditorFontFamily fontFamily;

  @override
  ConsumerState<ParagraphReorderScreen> createState() =>
      _ParagraphReorderScreenState();
}

class _ParagraphReorderScreenState
    extends ConsumerState<ParagraphReorderScreen> {
  late List<ParagraphBlock> _blocks;
  bool _changed = false;

  @override
  void initState() {
    super.initState();
    _blocks = ParagraphBlockConverter.slice(widget.initialDocument);
  }

  Future<void> _stashBlock(ParagraphBlock block) async {
    final doc = RichDocument(block.runs);
    await ref.read(repositoryProvider).createClipboxItem(
          bookId: widget.bookId,
          chapterId: widget.chapterId,
          contentDeltaJson: doc.toDeltaJson(),
          plainText: doc.plainText,
        );
    triggerDataRefresh(ref);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已收入留存匣')),
      );
    }
  }

  void _mergeWithPrevious(int index) {
    if (index <= 0 || index >= _blocks.length) return;
    setState(() {
      final prev = _blocks[index - 1];
      final curr = _blocks[index];
      final trimmedCurrRuns = List<RichTextRun>.from(curr.runs);
      if (trimmedCurrRuns.isNotEmpty) {
        final firstText =
            trimmedCurrRuns.first.text.replaceFirst(RegExp(r'^[\s　]+'), '');
        trimmedCurrRuns[0] = trimmedCurrRuns.first.copyWith(text: firstText);
      }
      _blocks[index - 1] = prev.copyWith(
        runs: RichDocument.coalesce([...prev.runs, ...trimmedCurrRuns]),
      );
      _blocks.removeAt(index);
      _changed = true;
    });
  }

  void _deleteBlock(int index) {
    setState(() {
      _blocks.removeAt(index);
      _changed = true;
    });
  }

  void _finish() {
    if (!_changed) {
      Navigator.pop(context, null);
      return;
    }
    final reassembled = ParagraphBlockConverter.reassemble(_blocks);
    Navigator.pop(context, reassembled);
  }

  @override
  Widget build(BuildContext context) {
    final skin = ref.watch(appSettingsProvider).paperSkin;
    final isDark = skin == PaperSkin.night;
    final theme = Theme.of(context);
    final cardBg = WoodTokens.cardFor(skin);
    final border = WoodTokens.dividerFor(skin);
    final ink = WoodTokens.inkFor(skin);
    final subtle = WoodTokens.subtleInkFor(skin);

    return PaperBackground(
      skin: skin,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text('段落重排 · ${_blocks.length} 段'),
          actions: [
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
                onPressed: _finish,
                child: const Text('完成'),
              ),
            ),
          ],
        ),
        body: _blocks.isEmpty
            ? Center(
                child: Text('暂无可排列的段落', style: theme.textTheme.bodySmall),
              )
            : ReorderableListView.builder(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 36),
                itemCount: _blocks.length,
                proxyDecorator: (child, index, animation) {
                  return Material(
                    color: Colors.transparent,
                    elevation: 8,
                    borderRadius: BorderRadius.circular(16),
                    child: child,
                  );
                },
                onReorder: (oldIndex, newIndex) {
                  setState(() {
                    if (newIndex > oldIndex) newIndex--;
                    final item = _blocks.removeAt(oldIndex);
                    _blocks.insert(newIndex, item);
                    _changed = true;
                  });
                },
                itemBuilder: (_, index) {
                  final block = _blocks[index];
                  final baseStyle = TextStyle(
                    fontFamily: widget.fontFamily.flutterFamily,
                    fontSize: 15,
                    height: 1.65,
                    color: ink,
                  );

                  return Container(
                    key: ValueKey(block.id),
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: cardBg,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        // Explicit drag handle + clean paragraph number
                        ReorderableDragStartListener(
                          index: index,
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(12, 14, 6, 14),
                            child: Column(
                              children: [
                                Icon(
                                  Icons.drag_indicator_rounded,
                                  size: 20,
                                  color: subtle,
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  (index + 1).toString().padLeft(2, '0'),
                                  style: TextStyle(
                                    fontSize: 10.5,
                                    fontWeight: FontWeight.w600,
                                    color: subtle.withValues(alpha: 0.75),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        // Rich-text paragraph preview
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.fromLTRB(4, 14, 4, 14),
                            child: RichText(
                              maxLines: 6,
                              overflow: TextOverflow.ellipsis,
                              text: TextSpan(
                                style: baseStyle,
                                children: block.runs
                                    .map(
                                      (r) => TextSpan(
                                        text: r.text,
                                        style: r.style.toTextStyle(
                                          baseStyle,
                                          isDark: isDark,
                                        ),
                                      ),
                                    )
                                    .toList(),
                              ),
                            ),
                          ),
                        ),
                        // Compact per-card actions
                        PopupMenuButton<String>(
                          icon: Icon(
                            Icons.more_vert_rounded,
                            size: 18,
                            color: subtle,
                          ),
                          onSelected: (act) {
                            if (act == 'stash') {
                              _stashBlock(block);
                            } else if (act == 'merge') {
                              _mergeWithPrevious(index);
                            } else if (act == 'delete') {
                              _deleteBlock(index);
                            }
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(
                              value: 'stash',
                              child: Text('收入留存匣'),
                            ),
                            if (index > 0)
                              const PopupMenuItem(
                                value: 'merge',
                                child: Text('合并到上一段'),
                              ),
                            const PopupMenuItem(
                              value: 'delete',
                              child: Text('删除此段'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
              ),
      ),
    );
  }
}
