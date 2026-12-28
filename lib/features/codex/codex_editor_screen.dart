import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/rich_text_models.dart';
import '../../providers/app_providers.dart';
import 'character_graph_screen.dart';

/// Editor for a Story Bible / Codex entry (Character, World, Location, Item, Outline, Note).
/// Combines modern lightweight editable pill attributes, hierarchical parent selection
/// (Lore Tree), character relation links, and a rich-text editor.
class CodexEditorScreen extends ConsumerStatefulWidget {
  const CodexEditorScreen({
    super.key,
    required this.bookId,
    this.existingEntry,
    this.initialCategory = CodexCategory.character,
    this.initialParentId,
  });

  final String bookId;
  final CodexEntry? existingEntry;
  final CodexCategory initialCategory;
  final String? initialParentId;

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
  String? _parentId;
  CodexEntry? _workingEntry;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.existingEntry;
    final skin = ref.read(appSettingsProvider).paperSkin;
    _workingEntry = e;
    _category = e?.category ?? widget.initialCategory;
    _titleCtrl = TextEditingController(text: e?.title ?? '');
    _subtitleCtrl = TextEditingController(text: e?.subtitle ?? '');
    _richCtrl = WoodQuillRichController.fromDeltaJson(
      e?.contentDeltaJson,
      isDarkMode: skin == PaperSkin.night,
    );
    _attributes = List<CodexAttribute>.from(e?.attributes ?? const []);
    _isPinned = e?.isPinned ?? false;
    _parentId = e?.parentId ?? widget.initialParentId;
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

  Future<CodexEntry?> _persistCurrentEntry() async {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请填写设定名称')),
      );
      return null;
    }

    final repo = ref.read(repositoryProvider);
    final deltaJson = _richCtrl.toDeltaJson();
    final plain = _richCtrl.text;

    if (_workingEntry == null) {
      final created = await repo.createCodexEntry(
        bookId: widget.bookId,
        category: _category,
        title: title,
        subtitle: _subtitleCtrl.text.trim(),
        attributes: _attributes,
        contentDeltaJson: deltaJson,
        plainText: plain,
        isPinned: _isPinned,
        parentId: _parentId,
      );
      _workingEntry = created;
    } else {
      final updated = _workingEntry!.copyWith(
        category: _category,
        title: title,
        subtitle: _subtitleCtrl.text.trim(),
        attributes: _attributes,
        contentDeltaJson: deltaJson,
        plainText: plain,
        isPinned: _isPinned,
        parentId: _parentId,
        clearParentId: _parentId == null,
      );
      await repo.updateCodexEntry(updated);
      _workingEntry = updated;
    }

    triggerDataRefresh(ref);
    return _workingEntry;
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final saved = await _persistCurrentEntry();
    if (mounted) {
      setState(() => _saving = false);
      if (saved != null) Navigator.pop(context, true);
    }
  }

  Future<void> _addOrEditCharacterRelation(
    List<CodexEntry> allCharacters, {
    CharacterRelation? existing,
  }) async {
    var current = _workingEntry;
    if (current == null) {
      current = await _persistCurrentEntry();
      if (current == null || !mounted) return;
      setState(() {});
    }

    final others = allCharacters.where((c) => c.id != current!.id).toList();
    if (others.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先创建其他人物卡片')),
      );
      return;
    }

    final isExistingSource = existing == null || existing.sourceEntryId == current.id;
    String otherId = existing != null
        ? (isExistingSource ? existing.targetEntryId : existing.sourceEntryId)
        : others.first.id;
    if (!others.any((o) => o.id == otherId)) {
      otherId = others.first.id;
    }

    final labelCtrl = TextEditingController(text: existing?.label ?? '');
    String colorHex = existing?.colorHex ?? kRelationColorPalette.first;
    bool isBidirectional = existing?.isBidirectional ?? false;

    final action = await showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => AlertDialog(
          title: Text(existing == null ? '添加人物关系' : '编辑人物关系'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                DropdownButtonFormField<String>(
                  initialValue: otherId,
                  decoration: const InputDecoration(labelText: '关联人物'),
                  items: others
                      .map(
                        (c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(c.title, overflow: TextOverflow.ellipsis),
                        ),
                      )
                      .toList(),
                  onChanged: (v) {
                    if (v != null) setDialogState(() => otherId = v);
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: labelCtrl,
                  decoration: const InputDecoration(
                    labelText: '关系',
                    hintText: '如：好友 / 恋人 / 师徒 / 对手',
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: kRelationPresetLabels.map((preset) {
                    return ActionChip(
                      label: Text(preset, style: const TextStyle(fontSize: 12)),
                      visualDensity: VisualDensity.compact,
                      onPressed: () => labelCtrl.text = preset,
                    );
                  }).toList(),
                ),
                const SizedBox(height: 6),
                SwitchListTile.adaptive(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  activeTrackColor: WoodTokens.accentTerracotta,
                  title: const Text('双向关系'),
                  value: isBidirectional,
                  onChanged: (v) => setDialogState(() => isBidirectional = v),
                ),
                const SizedBox(height: 6),
                Row(
                  children: kRelationColorPalette.map((hex) {
                    final selected = colorHex == hex;
                    return Padding(
                      padding: const EdgeInsets.only(right: 10),
                      child: GestureDetector(
                        onTap: () => setDialogState(() => colorHex = hex),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            color: WoodTokens.fromHex(hex),
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: selected
                                  ? WoodTokens.inkEspresso
                                  : Colors.transparent,
                              width: 2.2,
                            ),
                          ),
                          child: selected
                              ? const Icon(Icons.check, size: 13, color: Colors.white)
                              : null,
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ],
            ),
          ),
          actions: [
            if (existing != null)
              TextButton(
                style: TextButton.styleFrom(
                  foregroundColor: const Color(0xFFB84A39),
                ),
                onPressed: () => Navigator.pop(ctx, 'delete'),
                child: const Text('删除'),
              ),
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: WoodTokens.accentTerracotta,
              ),
              onPressed: () => Navigator.pop(ctx, 'save'),
              child: const Text('保存'),
            ),
          ],
        ),
      ),
    );

    final label = labelCtrl.text.trim();
    labelCtrl.dispose();

    if (action == null) return;
    final repo = ref.read(repositoryProvider);

    if (action == 'delete' && existing != null) {
      await repo.deleteCharacterRelation(existing.id);
      triggerDataRefresh(ref);
      return;
    }

    if (action == 'save') {
      if (existing == null) {
        await repo.createCharacterRelation(
          bookId: widget.bookId,
          sourceEntryId: current.id,
          targetEntryId: otherId,
          label: label.isEmpty ? '相关' : label,
          colorHex: colorHex,
          isBidirectional: isBidirectional,
        );
      } else {
        await repo.updateCharacterRelation(
          existing.copyWith(
            sourceEntryId: isExistingSource ? current.id : otherId,
            targetEntryId: isExistingSource ? otherId : current.id,
            label: label.isEmpty ? '相关' : label,
            colorHex: colorHex,
            isBidirectional: isBidirectional,
          ),
        );
      }
      triggerDataRefresh(ref);
    }
  }

  Future<void> _deleteEntry() async {
    final existing = _workingEntry;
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
    final repo = ref.read(repositoryProvider);

    final allEntries =
        ref.watch(codexEntriesProvider(widget.bookId)).valueOrNull ??
            const <CodexEntry>[];
    final currentId = _workingEntry?.id;
    final validParents = allEntries.where((e) {
      if (currentId == null) return true;
      return !repo.wouldCreateCodexCycle(allEntries, currentId, e.id);
    }).toList();
    final safeParentValue = validParents.any((e) => e.id == _parentId)
        ? _parentId
        : null;

    final allCharacters = allEntries
        .where((e) => e.category == CodexCategory.character)
        .toList();
    final charMap = {for (final c in allCharacters) c.id: c};
    final entryRelations = currentId != null
        ? (ref.watch(entryRelationsProvider(currentId)).valueOrNull ??
            const <CharacterRelation>[])
        : const <CharacterRelation>[];

    return PaperBackground(
      skin: skin,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          title: Text(_workingEntry == null ? '新建设定' : '编辑设定'),
          actions: [
            IconButton(
              tooltip: _isPinned ? '已置顶' : '置顶',
              icon: Icon(
                _isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                color: _isPinned ? WoodTokens.accentTerracotta : null,
              ),
              onPressed: () => setState(() => _isPinned = !_isPinned),
            ),
            if (_workingEntry != null)
              IconButton(
                tooltip: '删除',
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
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _subtitleCtrl,
                      decoration: const InputDecoration(
                        labelText: '简述',
                      ),
                    ),
                    if (validParents.isNotEmpty) ...[
                      const SizedBox(height: 12),
                      DropdownButtonFormField<String?>(
                        initialValue: safeParentValue,
                        decoration: const InputDecoration(
                          labelText: '上级设定（设定树层级）',
                        ),
                        items: [
                          const DropdownMenuItem<String?>(
                            value: null,
                            child: Text('无（顶层）'),
                          ),
                          ...validParents.map(
                            (e) => DropdownMenuItem<String?>(
                              value: e.id,
                              child: Text(
                                '[${e.category.label}] ${e.title}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ),
                        ],
                        onChanged: (v) => setState(() => _parentId = v),
                      ),
                    ],
                    if (_category == CodexCategory.character) ...[
                      const SizedBox(height: 18),
                      Row(
                        children: [
                          Text('人物关系', style: theme.textTheme.titleMedium),
                          const Spacer(),
                          TextButton.icon(
                            onPressed: () {
                              Navigator.push(
                                context,
                                MaterialPageRoute(
                                  builder: (_) => CharacterGraphScreen(
                                    bookId: widget.bookId,
                                    bookTitle: '',
                                  ),
                                ),
                              );
                            },
                            icon: const Icon(Icons.hub_outlined, size: 17),
                            label: const Text('关系图'),
                          ),
                          TextButton.icon(
                            onPressed: () =>
                                _addOrEditCharacterRelation(allCharacters),
                            icon: const Icon(Icons.add_rounded, size: 18),
                            label: const Text('添加'),
                          ),
                        ],
                      ),
                      if (entryRelations.isEmpty)
                        Text(
                          allCharacters.length < 2
                              ? '创建更多人物后可在此关联关系并生成关系图'
                              : '暂未关联其他人物',
                          style: theme.textTheme.bodySmall,
                        )
                      else
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: entryRelations.map((rel) {
                            final isSource = rel.sourceEntryId == currentId;
                            final otherId = isSource
                                ? rel.targetEntryId
                                : rel.sourceEntryId;
                            final otherTitle =
                                charMap[otherId]?.title ?? '未知人物';
                            final arrow = rel.isBidirectional
                                ? '↔'
                                : (isSource ? '→' : '←');
                            return InputChip(
                              avatar: CircleAvatar(
                                backgroundColor:
                                    WoodTokens.fromHex(rel.colorHex),
                                radius: 5,
                              ),
                              label: Text('${rel.label} $arrow $otherTitle'),
                              backgroundColor: WoodTokens.surfaceFor(skin),
                              onPressed: () => _addOrEditCharacterRelation(
                                allCharacters,
                                existing: rel,
                              ),
                              onDeleted: () async {
                                await repo.deleteCharacterRelation(rel.id);
                                triggerDataRefresh(ref);
                              },
                            );
                          }).toList(),
                        ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Text('属性', style: theme.textTheme.titleMedium),
                        const Spacer(),
                        TextButton.icon(
                          onPressed: () => _addOrEditAttribute(),
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('添加'),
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
                    Text('详情', style: theme.textTheme.titleMedium),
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
                          hintText: '输入详细内容…',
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
