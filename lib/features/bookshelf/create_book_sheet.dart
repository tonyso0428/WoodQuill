import 'package:flutter/material.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/color_utils.dart';
import '../../domain/models/entities.dart';
import '../cover/color_picker_sheet.dart';

class CreateBookResult {
  const CreateBookResult({
    required this.title,
    required this.authorName,
    required this.synopsis,
    required this.serialStatus,
    required this.coverColorHex,
    required this.coverTitleColorHex,
    required this.openCoverCanvasAfter,
  });

  final String title;
  final String authorName;
  final String synopsis;
  final SerialStatus serialStatus;
  final String coverColorHex;
  final String coverTitleColorHex;
  final bool openCoverCanvasAfter;
}

/// Minimalist Create/Edit Story bottom sheet.
/// Starts strictly clean: pure solid cover color + title (with full custom color picker).
Future<CreateBookResult?> showCreateOrEditBookSheet(
  BuildContext context, {
  Book? existingBook,
}) {
  return showModalBottomSheet<CreateBookResult>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) => _CreateBookSheet(existingBook: existingBook),
  );
}

class _CreateBookSheet extends StatefulWidget {
  const _CreateBookSheet({this.existingBook});

  final Book? existingBook;

  @override
  State<_CreateBookSheet> createState() => _CreateBookSheetState();
}

class _CreateBookSheetState extends State<_CreateBookSheet> {
  late TextEditingController _titleCtrl;
  late TextEditingController _authorCtrl;
  late TextEditingController _synopsisCtrl;
  late SerialStatus _status;
  late Color _coverColor;
  late Color _titleColor;
  bool _openCoverCanvasAfter = false;

  @override
  void initState() {
    super.initState();
    final b = widget.existingBook;
    _titleCtrl = TextEditingController(text: b?.title ?? '');
    _authorCtrl = TextEditingController(text: b?.authorName ?? '');
    _synopsisCtrl = TextEditingController(text: b?.synopsis ?? '');
    _status = b?.serialStatus ?? SerialStatus.ongoing;
    _coverColor = b != null
        ? ColorUtils.fromHex(b.coverColorHex)
        : WoodTokens.coverSwatches.first;
    _titleColor = b != null
        ? ColorUtils.fromHex(b.coverTitleColorHex)
        : ColorUtils.autoReadableTextColor(_coverColor);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _authorCtrl.dispose();
    _synopsisCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickCustomColor() async {
    final picked = await showCozyColorPicker(
      context,
      initialColor: _coverColor,
      title: '自定义纯色封面',
    );
    if (picked == null) return;
    setState(() {
      _coverColor = picked;
      _titleColor = ColorUtils.autoReadableTextColor(picked);
    });
  }

  void _submit() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先给你的故事起一个名字')),
      );
      return;
    }
    Navigator.pop(
      context,
      CreateBookResult(
        title: title,
        authorName: _authorCtrl.text.trim(),
        synopsis: _synopsisCtrl.text.trim(),
        serialStatus: _status,
        coverColorHex: ColorUtils.toHex(_coverColor),
        coverTitleColorHex: ColorUtils.toHex(_titleColor),
        openCoverCanvasAfter: _openCoverCanvasAfter,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isEdit = widget.existingBook != null;
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 14, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: theme.dividerColor,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Text(
                  isEdit ? '编辑作品信息' : '新建一部故事',
                  style: theme.textTheme.titleLarge,
                ),
                const Spacer(),
                // Live minimalist pure-color + title mini preview
                Container(
                  width: 48,
                  height: 64,
                  padding: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    color: _coverColor,
                    borderRadius: BorderRadius.circular(7),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.12),
                        blurRadius: 6,
                        offset: const Offset(0, 3),
                      ),
                    ],
                  ),
                  child: Text(
                    _titleCtrl.text.trim().isEmpty
                        ? '书名'
                        : _titleCtrl.text.trim(),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _titleColor,
                      fontSize: 8.5,
                      fontWeight: FontWeight.w700,
                      height: 1.25,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _titleCtrl,
              autofocus: !isEdit,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                labelText: '作品名称',
                hintText: '例如：雨夜便利店 / 海边邮局的信',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _authorCtrl,
              decoration: const InputDecoration(
                labelText: '作者署名（可选）',
                hintText: '你的笔名',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _synopsisCtrl,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: '一句话简介（可选）',
                hintText: '记录这个故事最打动你的灵感轮廓…',
              ),
            ),
            const SizedBox(height: 14),
            Text('作品状态', style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: SerialStatus.values.map((s) {
                final selected = _status == s;
                return ChoiceChip(
                  label: Text(s.label),
                  selected: selected,
                  selectedColor: WoodTokens.accentTerracottaSoft,
                  onSelected: (_) => setState(() => _status = s),
                );
              }).toList(),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text('初始纯色封面', style: theme.textTheme.bodySmall),
                const Spacer(),
                TextButton.icon(
                  onPressed: _pickCustomColor,
                  icon: const Icon(Icons.colorize_rounded, size: 16),
                  label: const Text('自由取色'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: WoodTokens.coverSwatches.map((swatch) {
                final selected =
                    ColorUtils.toHex(swatch) == ColorUtils.toHex(_coverColor);
                return GestureDetector(
                  onTap: () => setState(() {
                    _coverColor = swatch;
                    _titleColor = ColorUtils.autoReadableTextColor(swatch);
                  }),
                  child: Container(
                    width: 32,
                    height: 32,
                    decoration: BoxDecoration(
                      color: swatch,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: selected
                            ? WoodTokens.accentTerracotta
                            : theme.dividerColor,
                        width: selected ? 2.4 : 1,
                      ),
                    ),
                    child: selected
                        ? Icon(
                            Icons.check,
                            size: 16,
                            color: ColorUtils.autoReadableTextColor(swatch),
                          )
                        : null,
                  ),
                );
              }).toList(),
            ),
            if (!isEdit) ...[
              const SizedBox(height: 8),
              CheckboxListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                value: _openCoverCanvasAfter,
                activeColor: WoodTokens.accentTerracotta,
                title: Text(
                  '创建后立即进入「封面自由画布」上传封面或自由拼贴图片',
                  style: theme.textTheme.bodySmall,
                ),
                onChanged: (v) =>
                    setState(() => _openCoverCanvasAfter = v ?? false),
              ),
            ],
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: WoodTokens.accentTerracotta,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                onPressed: _submit,
                child: Text(isEdit ? '保存修改' : '放到书架上'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
