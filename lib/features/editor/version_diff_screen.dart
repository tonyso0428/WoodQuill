import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../domain/diff/text_diff_engine.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/rich_text_models.dart';
import '../../providers/app_providers.dart';

class VersionDiffActionResult {
  const VersionDiffActionResult({
    required this.action, // 'switch' | 'promote'
    required this.versionId,
  });

  final String action;
  final String versionId;
}

/// Single-column unified visual diff viewer comparing any two parallel versions
/// of a chapter with matcha-green additions and soft terracotta strikethrough deletions.
class VersionDiffScreen extends ConsumerStatefulWidget {
  const VersionDiffScreen({
    super.key,
    required this.bookId,
    required this.chapterId,
    required this.versions,
    required this.initialBaseId,
    required this.initialTargetId,
  });

  final String bookId;
  final String chapterId;
  final List<ChapterVersion> versions;
  final String initialBaseId;
  final String initialTargetId;

  @override
  ConsumerState<VersionDiffScreen> createState() => _VersionDiffScreenState();
}

class _VersionDiffScreenState extends ConsumerState<VersionDiffScreen> {
  late String _baseId;
  late String _targetId;
  bool _onlyShowChanges = false;

  @override
  void initState() {
    super.initState();
    _baseId = widget.initialBaseId;
    _targetId = widget.initialTargetId;
  }

  ChapterVersion get _baseVersion => widget.versions.firstWhere(
        (v) => v.id == _baseId,
        orElse: () => widget.versions.first,
      );

  ChapterVersion get _targetVersion => widget.versions.firstWhere(
        (v) => v.id == _targetId,
        orElse: () => widget.versions.last,
      );

  Future<void> _stashText(String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    await ref.read(repositoryProvider).createClipboxItem(
          bookId: widget.bookId,
          chapterId: widget.chapterId,
          contentDeltaJson: RichDocument.fromPlainText(trimmed).toDeltaJson(),
          plainText: trimmed,
        );
    triggerDataRefresh(ref);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已收入留存匣')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = ref.watch(appSettingsProvider).paperSkin;
    final isDark = skin == PaperSkin.night;
    final theme = Theme.of(context);
    final cardBg = WoodTokens.cardFor(skin);
    final border = WoodTokens.dividerFor(skin);
    final ink = WoodTokens.inkFor(skin);

    final base = _baseVersion;
    final target = _targetVersion;
    final diff = TextDiffEngine.compare(base.plainText, target.plainText);
    final visibleBlocks = _onlyShowChanges
        ? diff.blocks.where((b) => b.kind != ParagraphDiffKind.equal).toList()
        : diff.blocks;

    final wordDelta = target.wordCount - base.wordCount;
    final deltaStr = wordDelta >= 0 ? '+$wordDelta' : '$wordDelta';

    final addBg = isDark ? const Color(0xFF283C2B) : const Color(0xFFDFEDE0);
    final addFg = isDark ? const Color(0xFFAED9B1) : const Color(0xFF2B5230);
    final delBg = isDark ? const Color(0xFF472B27) : const Color(0xFFF5DFDA);
    final delFg = isDark ? const Color(0xFFE7A99C) : const Color(0xFF8C392A);

    return PaperBackground(
      skin: skin,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: const Text('版本对比'),
          actions: [
            FilterChip(
              label: const Text('仅看差异', style: TextStyle(fontSize: 12)),
              selected: _onlyShowChanges,
              selectedColor: WoodTokens.accentTerracottaSoft,
              onSelected: (v) => setState(() => _onlyShowChanges = v),
            ),
            const SizedBox(width: 12),
          ],
        ),
        body: Column(
          children: [
            // Version pickers bar
            Container(
              margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cardBg,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: border),
              ),
              child: Column(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _baseId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: '原版本',
                            isDense: true,
                          ),
                          items: widget.versions
                              .map(
                                (v) => DropdownMenuItem(
                                  value: v.id,
                                  child: Text(
                                    v.isActive ? '${v.name} (主稿)' : v.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _baseId = v);
                          },
                        ),
                      ),
                      const Padding(
                        padding: EdgeInsets.symmetric(horizontal: 8),
                        child: Icon(Icons.arrow_forward_rounded, size: 18),
                      ),
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          initialValue: _targetId,
                          isExpanded: true,
                          decoration: const InputDecoration(
                            labelText: '对比版本',
                            isDense: true,
                          ),
                          items: widget.versions
                              .map(
                                (v) => DropdownMenuItem(
                                  value: v.id,
                                  child: Text(
                                    v.isActive ? '${v.name} (主稿)' : v.name,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) {
                            if (v != null) setState(() => _targetId = v);
                          },
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Text(
                        '${base.wordCount} 字 → ${target.wordCount} 字 ($deltaStr)',
                        style: theme.textTheme.bodySmall,
                      ),
                      const Spacer(),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: addBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '+${diff.addedChars}',
                          style: TextStyle(
                            fontSize: 11,
                            color: addFg,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: delBg,
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          '-${diff.removedChars}',
                          style: TextStyle(
                            fontSize: 11,
                            color: delFg,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            // Unified Diff Cards
            Expanded(
              child: visibleBlocks.isEmpty
                  ? Center(
                      child: Text(
                        diff.changedBlockCount == 0 ? '两个版本内容完全一致' : '暂无差异段落',
                        style: theme.textTheme.bodySmall,
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.fromLTRB(16, 2, 16, 24),
                      itemCount: visibleBlocks.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final block = visibleBlocks[i];
                        final isEqual = block.kind == ParagraphDiffKind.equal;

                        return Container(
                          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
                          decoration: BoxDecoration(
                            color: isEqual
                                ? cardBg.withValues(alpha: 0.6)
                                : cardBg,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: isEqual
                                  ? border.withValues(alpha: 0.6)
                                  : WoodTokens.woodBirchLight,
                            ),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: RichText(
                                  text: TextSpan(
                                    style: TextStyle(
                                      fontSize: 15,
                                      height: 1.7,
                                      color: isEqual
                                          ? ink.withValues(alpha: 0.68)
                                          : ink,
                                    ),
                                    children: block.segments.map((seg) {
                                      switch (seg.kind) {
                                        case DiffSegmentKind.equal:
                                          return TextSpan(text: seg.text);
                                        case DiffSegmentKind.added:
                                          return TextSpan(
                                            text: seg.text,
                                            style: TextStyle(
                                              backgroundColor: addBg,
                                              color: addFg,
                                            ),
                                          );
                                        case DiffSegmentKind.removed:
                                          return TextSpan(
                                            text: seg.text,
                                            style: TextStyle(
                                              backgroundColor: delBg,
                                              color: delFg,
                                              decoration:
                                                  TextDecoration.lineThrough,
                                            ),
                                          );
                                      }
                                    }).toList(),
                                  ),
                                ),
                              ),
                              if (!isEqual)
                                IconButton(
                                  tooltip: '收入留存匣',
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.bookmark_add_outlined,
                                    size: 18,
                                    color: WoodTokens.subtleInkFor(skin),
                                  ),
                                  onPressed: () => _stashText(block.rawTargetText),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
            ),

            // Decision Action Footer
            SafeArea(
              top: false,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
                decoration: BoxDecoration(
                  color: cardBg,
                  border: Border(top: BorderSide(color: border)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14),
                          ),
                        ),
                        onPressed: () {
                          Navigator.pop(
                            context,
                            VersionDiffActionResult(
                              action: 'switch',
                              versionId: target.id,
                            ),
                          );
                        },
                        child: Text('编辑「${target.name}」',
                            overflow: TextOverflow.ellipsis),
                      ),
                    ),
                    if (!target.isActive) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: WoodTokens.accentTerracotta,
                            foregroundColor: Colors.white,
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                            ),
                          ),
                          onPressed: () {
                            Navigator.pop(
                              context,
                              VersionDiffActionResult(
                                action: 'promote',
                                versionId: target.id,
                              ),
                            );
                          },
                          child: const Text('设为主稿'),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
