import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/rich_text_models.dart';
import '../../providers/app_providers.dart';

/// Editor for a Story Bible / Codex entry (Character, World, Location, Item, Outline, Note).
/// Combines modern lightweight editable pill attributes with a full rich-text editor.
class CodexEditorScreen extends ConsumerStatefulWidget {
  const CodexEditorScreen({
    super.key,
    required this.bookId,
    this.existingEntry,
    this.initialCategory = CodexCategory.character,
  });

  final String bookId;
  final CodexEntry? existingEntry;
  final CodexCategory initialCategory;

  @override
  ConsumerState<CodexEditorScreen> createState() => _CodexEditorScreenState();
}

class _CodexEditorScreenState extends ConsumerState<CodexEditorScreen> {
  late CodexCategory _category;
  late TextEditingController _titleCtrl;
  late TextEditingController _subtitleCtrl;
  late WoodQuillRichController _richCtrl;
  late List<CodexAttribute> _attributes;
  late bool _isPinned;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existingEntry;
    final skin = ref.read(appSettingsProvider).paperSkin;
    _category = e?.category ?? widget.initialCategory;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _subtitleCtrl = TextEditingController(text: e?.subtitle ?? '');
    _richCtrl = WoodQuillRichController.fromDeltaJson(
      e?.contentDeltaJson,
      isDarkMode: skin == PaperSkin.night,
    );
    _attributes = List<CodexAttribute>.from(e?.attributes ?? const []);
    _isPinned = e?.isPinned ?? false;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _subtitleCtrl.dispose();
    _richCtrl.dispose();
    super.dispose();
  }

  Future<void> _addOrEditAttribute({int? index, String? presetKey}) async {
    final existing = index != null ? _attributes[index] : null;
    final keyCtrl = TextEditingController(text: existing?.key ?? presetKey ?? '');
    final valCtrl = TextEditingController(text: existing?.value ?? '');

    final result = await showDialog<CodexAttribute>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(index == null ? '添加属性标签' : '编辑属性标签'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: keyCtrl,
              decoration: const InputDecoration(
                labelText: '属性名',
                hintText: '例如：年龄 / 性格 / 职业 / 阵营',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: valCtrl,
              autofocus: presetKey != null,
              decoration: const InputDecoration(
                labelText: '属性内容',
                hintText: '例如：23岁 / 慢热温柔 / 独立插画师',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: WoodTokens.accentTerracotta,
            ),
            onPressed: () {
              final k = keyCtrl.text.trim();
              final v = valCtrl.text.trim();
              if (k.isEmpty && v.isEmpty) {
                Navigator.pop(ctx);
                return;
              }
              Navigator.pop(ctx, CodexAttribute(key: k, value: v));
            },
            child: const Text('确定'),
          ),
        ],
      ),
    );

    keyCtrl.dispose();
    valCtrl.dispose();

    if (result == null) return;
    setState(() {
      if (index == null) {
        _attributes.add(result);
      } else {
        _attributes[index] = result;
      }
    });
  }

  Future<void> _save() async {
    if (_saving) return;
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写设定名称（如角色名、地点名）')),
      );
      return;
    }

    setState(() => _saving = true);
    final repo = ref.read(repositoryProvider);
    final deltaJson = _richCtrl.toDeltaJson();
    final plain = _richCtrl.text;

    if (widget.existingEntry == null) {
      await repo.createCodexEntry(
        bookId: widget.bookId,
        category: _category,
        title: title,
        subtitle: _subtitleCtrl.text.trim(),
        attributes: _attributes,
        contentDeltaJson: deltaJson,
        plainText: plain,
        isPinned: _isPinned,
      );
    } else {
      await repo.updateCodexEntry(
        widget.existingEntry!.copyWith(
          category: _category,
          title: title,
          subtitle: _subtitleCtrl.text.trim(),
          attributes: _attributes,
          contentDeltaJson: deltaJson,
          plainText: plain,
          isPinned: _isPinned,
        ),
      );
    }

    triggerDataRefresh(ref);
    if (mounted) {
      setState(() => _saving = false);
      Navigator.pop(context, true);
    }
  }

  Future<void> _deleteEntry() async {
    final existing = widget.existingEntry;
    if (existing == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条设定？'),
        content: Text('将永久删除「${existing.title}」，操作不可恢复。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: const Color(0xFFB84A39)),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(repositoryProvider).deleteCodexEntry(existing.id);
    triggerDataRefresh(ref);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final skin = ref.watch(appSettingsProvider).paperSkin;
    _richCtrl.isDarkMode = skin == PaperSkin.night;
    final theme = Theme.of(context);
    final activeStyle = _richCtrl.activeStyle;

    return PaperBackground(
      skin: skin,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(widget.existingEntry == null ? '新建设定卡片' : '编辑设定卡片'),
          actions: [
            IconButton(
              tooltip: _isPinned ? '已置顶至速查小抄' : '置顶至速查小抄',
              icon: Icon(
                _isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                color: _isPinned ? WoodTokens.accentTerracotta : null,
              ),
              onPressed: () => setState(() => _isPinned = !_isPinned),
            ),
            if (widget.existingEntry != null)
              IconButton(
                tooltip: '删除设定',
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: _deleteEntry,
              ),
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
                onPressed: _saving ? null : _save,
                child: const Text('保存'),
              ),
            ),
          ],
        ),
        body: Column(
          children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    // Category selector pills
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: CodexCategory.values.map((cat) {
                          final selected = _category == cat;
                          return Padding(
                            padding: const EdgeInsets.only(right: 8),
                            child: ChoiceChip(
                              label: Text(cat.label),
                              selected: selected,
                              selectedColor: WoodTokens.accentTerracottaSoft,
                              onSelected: (_) => setState(() => _category = cat),
                            ),
                          );
                        }).toList(),
                      ),
                    ),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _titleCtrl,
                      decoration: InputDecoration(
                        labelText: '${_category.label}名称',
                        hintText: _category.hint,
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _subtitleCtrl,
                      decoration: const InputDecoration(
                        labelText: '一句话定位 / 摘要（可选）',
                        hintText: '例如：23岁 · 独立插画师 · 慢热温柔',
                      ),
                    ),
                    const SizedBox(height: 18),
                    // Lightweight structured pill attributes
                    Row(
                      children: [
                        Text('关键属性标签（可选）', style: theme.textTheme.titleMedium),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () => _addOrEditAttribute(),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('自定义属性'),
                        ),
                      ],
                    ),
                    if (_attributes.isEmpty) ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: _category.suggestedAttributeKeys.map((k) {
                          return ActionChip(
                            label: Text('+ $k'),
                            backgroundColor: WoodTokens.surfaceFor(skin),
                            side: BorderSide(color: WoodTokens.dividerFor(skin)),
                            onPressed: () => _addOrEditAttribute(presetKey: k),
                          );
                        }).toList(),
                      ),
                    ] else ...[
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (var i = 0; i < _attributes.length; i++)
                            InputChip(
                              label: Text(
                                _attributes[i].key.isEmpty
                                    ? _attributes[i].value
                                    : '${_attributes[i].key}：${_attributes[i].value}',
                              ),
                              backgroundColor: WoodTokens.surfaceFor(skin),
                              onPressed: () => _addOrEditAttribute(index: i),
                              onDeleted: () =>
                                  setState(() => _attributes.removeAt(i)),
                            ),
                          ActionChip(
                            label: const Text('+ 添加'),
                            onPressed: () => _addOrEditAttribute(),
                          ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 20),
                    Text('详细设定与备注（支持粗体与多色标重点）',
                        style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: WoodTokens.cardFor(skin),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: WoodTokens.dividerFor(skin)),
                      ),
                      child: TextField(
                        controller: _richCtrl,
                        maxLines: null,
                        minLines: 8,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(
                          fontSize: 15.5,
                          height: 1.75,
                          color: WoodTokens.inkFor(skin),
                        ),
                        decoration: const InputDecoration(
                          hintText: '自由记录人物经历、外貌细节、背景脉络或伏笔线索…',
                          border: InputBorder.none,
                          enabledBorder: InputBorder.none,
                          focusedBorder: InputBorder.none,
                          filled: false,
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            // Compact rich-text styling bar for Codex notes
            SafeArea(
              top: false,
              child: Container(
                margin: const EdgeInsets.fromLTRB(16, 4, 16, 10),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                decoration: BoxDecoration(
                  color: WoodTokens.surfaceFor(skin),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: WoodTokens.dividerFor(skin)),
                ),
                child: Row(
                  children: [
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '加粗',
                      icon: Icon(
                        Icons.format_bold_rounded,
                        color: activeStyle.bold ? WoodTokens.accentTerracotta : null,
                      ),
                      onPressed: () {
                        _richCtrl.toggleBold();
                        setState(() {});
                      },
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '斜体',
                      icon: Icon(
                        Icons.format_italic_rounded,
                        color: activeStyle.italic ? WoodTokens.accentTerracotta : null,
                      ),
                      onPressed: () {
                        _richCtrl.toggleItalic();
                        setState(() {});
                      },
                    ),
                    const SizedBox(width: 6),
                    for (final c in WoodTokens.editorInkColors.take(4))
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: GestureDetector(
                          onTap: () {
                            _richCtrl.setInkColor(c.hex);
                            setState(() {});
                          },
                          child: Container(
                            width: 22,
                            height: 22,
                            decoration: BoxDecoration(
                              color: c.swatch,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: activeStyle.colorHex == c.hex
                                    ? WoodTokens.accentTerracotta
                                    : Colors.white,
                                width: activeStyle.colorHex == c.hex ? 2.2 : 1.2,
                              ),
                            ),
                          ),
                        ),
                      ),
                    const Spacer(),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.undo_rounded, size: 19),
                      onPressed: _richCtrl.canUndo
                          ? () {
                              _richCtrl.undo();
                              setState(() {});
                            }
                          : null,
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      icon: const Icon(Icons.redo_rounded, size: 19),
                      onPressed: _richCtrl.canRedo
                          ? () {
                              _richCtrl.redo();
                              setState(() {});
                            }
                          : null,
                    ),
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
