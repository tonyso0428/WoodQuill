import 'package:flutter/material.dart';
import '../../core/theme/wood_tokens.dart';

/// Custom in-app floating text selection menu that replaces the OS/OEM default
/// selection bar in the novel editor. Styled as a compact two-row dark warm
/// charcoal card floating directly above (or below) the selected passage.
class EditorSelectionMenu extends StatelessWidget {
  const EditorSelectionMenu({
    super.key,
    required this.editableTextState,
    required this.skin,
    required this.onStash,
    required this.onFindInChapter,
    required this.onSearchInBook,
    required this.onOpenClipbox,
  });

  final EditableTextState editableTextState;
  final PaperSkin skin;
  final ValueChanged<bool> onStash; // true = cutFromArticle, false = keep
  final ValueChanged<String> onFindInChapter;
  final ValueChanged<String> onSearchInBook;
  final VoidCallback onOpenClipbox;

  String _selectedText() {
    final value = editableTextState.textEditingValue;
    final sel = value.selection;
    if (!sel.isValid || sel.isCollapsed) return '';
    final start = sel.start.clamp(0, value.text.length);
    final end = sel.end.clamp(0, value.text.length);
    if (start >= end) return '';
    return value.text.substring(start, end).trim();
  }

  void _cancelSelection() {
    final value = editableTextState.textEditingValue;
    final sel = value.selection;
    if (sel.isValid && !sel.isCollapsed) {
      editableTextState.userUpdateTextEditingValue(
        value.copyWith(
          selection: TextSelection.collapsed(offset: sel.extentOffset),
        ),
        SelectionChangedCause.toolbar,
      );
    }
    editableTextState.hideToolbar();
  }

  @override
  Widget build(BuildContext context) {
    final anchors = editableTextState.contextMenuAnchors;
    final value = editableTextState.textEditingValue;
    final hasSelection = value.selection.isValid && !value.selection.isCollapsed;
    final selected = _selectedText();
    final canSelectAll = value.text.isNotEmpty &&
        !(value.selection.start == 0 &&
            value.selection.end == value.text.length);

    final bgColor = skin == PaperSkin.night
        ? const Color(0xFF34302C)
        : const Color(0xFF2D2824);
    final borderColor = skin == PaperSkin.night
        ? const Color(0xFF4F4841)
        : const Color(0xFF433B34);
    const textColor = Color(0xFFF3ECE3);
    const accentColor = Color(0xFFE39377);

    final row1 = <_MenuAction>[
      if (hasSelection)
        _MenuAction(
          label: '复制',
          onTap: () =>
              editableTextState.copySelection(SelectionChangedCause.toolbar),
        ),
      if (hasSelection)
        _MenuAction(
          label: '剪切',
          onTap: () =>
              editableTextState.cutSelection(SelectionChangedCause.toolbar),
        ),
      _MenuAction(
        label: '粘贴',
        onTap: () =>
            editableTextState.pasteText(SelectionChangedCause.toolbar),
      ),
      if (canSelectAll)
        _MenuAction(
          label: '全选',
          onTap: () =>
              editableTextState.selectAll(SelectionChangedCause.toolbar),
        ),
      if (!hasSelection)
        _MenuAction(
          label: '留存匣',
          highlighted: true,
          onTap: () {
            editableTextState.hideToolbar();
            onOpenClipbox();
          },
        ),
      _MenuAction(
        label: '取消',
        muted: true,
        onTap: _cancelSelection,
      ),
    ];

    final row2 = <_MenuAction>[
      if (hasSelection && selected.isNotEmpty) ...[
        _MenuAction(
          label: '留存',
          highlighted: true,
          onTap: () {
            editableTextState.hideToolbar();
            onStash(false);
          },
        ),
        _MenuAction(
          label: '剪下留存',
          highlighted: true,
          onTap: () {
            editableTextState.hideToolbar();
            onStash(true);
          },
        ),
        _MenuAction(
          label: '本章搜索',
          onTap: () {
            editableTextState.hideToolbar();
            onFindInChapter(selected);
          },
        ),
        _MenuAction(
          label: '全书搜索',
          onTap: () {
            editableTextState.hideToolbar();
            onSearchInBook(selected);
          },
        ),
      ],
    ];

    return TextSelectionToolbar(
      anchorAbove: anchors.primaryAnchor,
      anchorBelow: anchors.secondaryAnchor ?? anchors.primaryAnchor,
      toolbarBuilder: (ctx, child) {
        return Material(
          color: Colors.transparent,
          child: Container(
            constraints: const BoxConstraints(maxWidth: 336),
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            decoration: BoxDecoration(
              color: bgColor.withValues(alpha: 0.96),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: borderColor, width: 0.9),
              boxShadow: [
                BoxShadow(
                  color: Colors.black.withValues(alpha: 0.28),
                  blurRadius: 14,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildActionRow(row1, textColor, accentColor),
                if (row2.isNotEmpty) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Divider(
                      height: 6,
                      thickness: 0.6,
                      color: borderColor.withValues(alpha: 0.7),
                    ),
                  ),
                  _buildActionRow(row2, textColor, accentColor),
                ],
              ],
            ),
          ),
        );
      },
      children: const [SizedBox.shrink()],
    );
  }

  Widget _buildActionRow(
    List<_MenuAction> actions,
    Color textColor,
    Color accentColor,
  ) {
    return Wrap(
      spacing: 2,
      runSpacing: 2,
      children: actions.map((act) {
        final color = act.highlighted
            ? accentColor
            : (act.muted ? textColor.withValues(alpha: 0.62) : textColor);
        return InkWell(
          borderRadius: BorderRadius.circular(6),
          onTap: act.onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 7),
            child: Text(
              act.label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: act.highlighted ? FontWeight.w600 : FontWeight.w500,
                color: color,
                height: 1.15,
              ),
            ),
          ),
        );
      }).toList(),
    );
  }
}

class _MenuAction {
  const _MenuAction({
    required this.label,
    required this.onTap,
    this.highlighted = false,
    this.muted = false,
  });

  final String label;
  final VoidCallback onTap;
  final bool highlighted;
  final bool muted;
}
