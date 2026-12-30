import 'dart:convert';
import 'package:flutter/material.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/color_utils.dart';

/// Inline rich-text formatting attributes stored per text run.
/// Serializes to/from standard Quill Delta JSON `attributes` objects.
@immutable
class RichRunStyle {
  const RichRunStyle({
    this.bold = false,
    this.italic = false,
    this.underline = false,
    this.colorHex,
    this.backgroundHex,
    this.fontSizePt,
    this.fontFamilyKey,
  });

  final bool bold;
  final bool italic;
  final bool underline;
  final String? colorHex;
  final String? backgroundHex;
  final double? fontSizePt;
  final String? fontFamilyKey;

  static const RichRunStyle empty = RichRunStyle();

  bool get isEmpty =>
      !bold &&
      !italic &&
      !underline &&
      colorHex == null &&
      backgroundHex == null &&
      fontSizePt == null &&
      fontFamilyKey == null;

  RichRunStyle copyWith({
    bool? bold,
    bool? italic,
    bool? underline,
    String? colorHex,
    bool clearColor = false,
    String? backgroundHex,
    bool clearBackground = false,
    double? fontSizePt,
    bool clearFontSize = false,
    String? fontFamilyKey,
    bool clearFontFamily = false,
  }) {
    return RichRunStyle(
      bold: bold ?? this.bold,
      italic: italic ?? this.italic,
      underline: underline ?? this.underline,
      colorHex: clearColor ? null : (colorHex ?? this.colorHex),
      backgroundHex:
          clearBackground ? null : (backgroundHex ?? this.backgroundHex),
      fontSizePt: clearFontSize ? null : (fontSizePt ?? this.fontSizePt),
      fontFamilyKey:
          clearFontFamily ? null : (fontFamilyKey ?? this.fontFamilyKey),
    );
  }

  Map<String, dynamic> toDeltaAttributes() {
    final map = <String, dynamic>{};
    if (bold) map['bold'] = true;
    if (italic) map['italic'] = true;
    if (underline) map['underline'] = true;
    if (colorHex != null) map['color'] = colorHex;
    if (backgroundHex != null) map['background'] = backgroundHex;
    if (fontSizePt != null) map['size'] = fontSizePt;
    if (fontFamilyKey != null) map['font'] = fontFamilyKey;
    return map;
  }

  factory RichRunStyle.fromDeltaAttributes(Map<String, dynamic>? attrs) {
    if (attrs == null || attrs.isEmpty) return RichRunStyle.empty;
    final rawSize = attrs['size'];
    double? parsedSize;
    if (rawSize is num) {
      parsedSize = rawSize.toDouble();
    } else if (rawSize is String) {
      parsedSize = double.tryParse(rawSize.replaceAll('pt', '').trim());
    }
    return RichRunStyle(
      bold: attrs['bold'] == true,
      italic: attrs['italic'] == true,
      underline: attrs['underline'] == true,
      colorHex: attrs['color'] is String ? attrs['color'] as String : null,
      backgroundHex:
          attrs['background'] is String ? attrs['background'] as String : null,
      fontSizePt: parsedSize,
      fontFamilyKey: attrs['font'] is String ? attrs['font'] as String : null,
    );
  }

  TextStyle toTextStyle(TextStyle base, {bool isDark = false}) {
    final family = fontFamilyKey != null
        ? EditorFontFamily.fromKey(fontFamilyKey).flutterFamily
        : base.fontFamily;
    Color? textColor = base.color;
    if (colorHex != null) {
      textColor = ColorUtils.fromHex(colorHex, fallback: base.color ?? WoodTokens.inkEspresso);
      // Slightly lighten very dark inks in night mode so they remain readable.
      if (isDark && textColor.computeLuminance() < 0.08) {
        textColor = WoodTokens.cozyNightInk;
      }
    }
    Color? bgColor;
    if (backgroundHex != null) {
      bgColor = ColorUtils.fromHex(backgroundHex);
      if (isDark) {
        bgColor = bgColor.withValues(alpha: 0.35);
      }
    }

    return base.copyWith(
      fontFamily: family,
      fontSize: fontSizePt ?? base.fontSize,
      fontWeight: bold ? FontWeight.w700 : (base.fontWeight ?? FontWeight.w400),
      fontStyle: italic ? FontStyle.italic : FontStyle.normal,
      decoration: underline ? TextDecoration.underline : TextDecoration.none,
      color: textColor,
      backgroundColor: bgColor,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    return other is RichRunStyle &&
        other.bold == bold &&
        other.italic == italic &&
        other.underline == underline &&
        other.colorHex == colorHex &&
        other.backgroundHex == backgroundHex &&
        other.fontSizePt == fontSizePt &&
        other.fontFamilyKey == fontFamilyKey;
  }

  @override
  int get hashCode => Object.hash(
        bold,
        italic,
        underline,
        colorHex,
        backgroundHex,
        fontSizePt,
        fontFamilyKey,
      );
}

@immutable
class RichTextRun {
  const RichTextRun({
    required this.text,
    this.style = RichRunStyle.empty,
  });

  final String text;
  final RichRunStyle style;

  RichTextRun copyWith({String? text, RichRunStyle? style}) {
    return RichTextRun(
      text: text ?? this.text,
      style: style ?? this.style,
    );
  }

  Map<String, dynamic> toDeltaOp() {
    final attrs = style.toDeltaAttributes();
    if (attrs.isEmpty) {
      return {'insert': text};
    }
    return {'insert': text, 'attributes': attrs};
  }
}

class RichDocument {
  RichDocument(List<RichTextRun> runs) : runs = coalesce(runs);

  final List<RichTextRun> runs;

  String get plainText => runs.map((e) => e.text).join();

  String toDeltaJson() {
    if (runs.isEmpty) {
      return jsonEncode([
        {'insert': '\n'}
      ]);
    }
    return jsonEncode(runs.map((r) => r.toDeltaOp()).toList());
  }

  static RichDocument fromPlainText(String text, {RichRunStyle style = RichRunStyle.empty}) {
    if (text.isEmpty) return RichDocument(const []);
    return RichDocument([RichTextRun(text: text, style: style)]);
  }

  static RichDocument fromDeltaJson(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) {
      return RichDocument(const []);
    }
    try {
      final decoded = jsonDecode(rawJson);
      final List<dynamic> ops;
      if (decoded is List) {
        ops = decoded;
      } else if (decoded is Map && decoded['ops'] is List) {
        ops = decoded['ops'] as List;
      } else {
        return fromPlainText(rawJson);
      }

      final parsed = <RichTextRun>[];
      for (final op in ops) {
        if (op is Map<String, dynamic> && op['insert'] is String) {
          final insert = op['insert'] as String;
          if (insert.isEmpty) continue;
          final attrs = op['attributes'] is Map<String, dynamic>
              ? op['attributes'] as Map<String, dynamic>
              : null;
          parsed.add(
            RichTextRun(
              text: insert,
              style: RichRunStyle.fromDeltaAttributes(attrs),
            ),
          );
        }
      }

      // Trim single trailing Quill sentinel newline when the document only has "\n"
      if (parsed.length == 1 && parsed.first.text == '\n' && parsed.first.style.isEmpty) {
        return RichDocument(const []);
      }
      return RichDocument(parsed);
    } catch (_) {
      return fromPlainText(rawJson);
    }
  }

  static List<RichTextRun> coalesce(List<RichTextRun> input) {
    final result = <RichTextRun>[];
    for (final run in input) {
      if (run.text.isEmpty) continue;
      if (result.isNotEmpty && result.last.style == run.style) {
        result[result.length - 1] = RichTextRun(
          text: result.last.text + run.text,
          style: run.style,
        );
      } else {
        result.add(run);
      }
    }
    return result;
  }
}

class _EditorHistoryEntry {
  _EditorHistoryEntry({
    required this.runs,
    required this.selection,
  });

  final List<RichTextRun> runs;
  final TextSelection selection;
}

/// Native Flutter TextEditingController supporting span-level rich text
/// (bold, italic, underline, ink color, highlight, font family, font size),
/// Quill Delta JSON serialization, Android CJK IME composing safety, and Undo/Redo.
class WoodQuillRichController extends TextEditingController {
  WoodQuillRichController({
    List<RichTextRun>? initialRuns,
    this.isDarkMode = false,
  }) : super(text: (initialRuns ?? const []).map((r) => r.text).join()) {
    _runs = RichDocument.coalesce(initialRuns ?? const []);
    _syncedText = text;
    _pushHistorySnapshot();
  }

  factory WoodQuillRichController.fromDeltaJson(
    String? deltaJson, {
    bool isDarkMode = false,
  }) {
    final doc = RichDocument.fromDeltaJson(deltaJson);
    return WoodQuillRichController(
      initialRuns: doc.runs,
      isDarkMode: isDarkMode,
    );
  }

  bool isDarkMode;
  List<RichTextRun> _runs = [];
  String _syncedText = '';
  RichRunStyle? _pendingTypingStyle;
  bool _internalUpdate = false;

  // Non-destructive visual search highlights (never steals focus or mutates text/selection)
  List<int> _searchMatchOffsets = const [];
  int _searchMatchLength = 0;
  int _activeSearchMatchIndex = -1;

  final List<_EditorHistoryEntry> _history = [];
  int _historyIndex = -1;
  static const int _maxHistory = 80;

  List<RichTextRun> get runs => List.unmodifiable(_runs);

  bool get canUndo => _historyIndex > 0;
  bool get canRedo => _historyIndex >= 0 && _historyIndex < _history.length - 1;

  void setSearchHighlights(List<int> offsets, int matchLength, int activeIndex) {
    _searchMatchOffsets = List<int>.unmodifiable(offsets);
    _searchMatchLength = matchLength;
    _activeSearchMatchIndex = activeIndex;
    notifyListeners();
  }

  void clearSearchHighlights() {
    if (_searchMatchOffsets.isEmpty && _searchMatchLength == 0) return;
    _searchMatchOffsets = const [];
    _searchMatchLength = 0;
    _activeSearchMatchIndex = -1;
    notifyListeners();
  }

  String toDeltaJson() => RichDocument(_runs).toDeltaJson();

  void loadDeltaJson(String? deltaJson) {
    final doc = RichDocument.fromDeltaJson(deltaJson);
    _internalUpdate = true;
    _runs = List<RichTextRun>.from(doc.runs);
    _syncedText = doc.plainText;
    _pendingTypingStyle = null;
    value = TextEditingValue(
      text: _syncedText,
      selection: TextSelection.collapsed(offset: _syncedText.length),
    );
    _history.clear();
    _historyIndex = -1;
    _pushHistorySnapshot();
    _internalUpdate = false;
    notifyListeners();
  }

  /// Returns the effective formatting style at the current cursor or selection start.
  RichRunStyle get activeStyle {
    if (_pendingTypingStyle != null) return _pendingTypingStyle!;
    if (_runs.isEmpty || text.isEmpty) return RichRunStyle.empty;

    final sel = selection;
    int probeIndex;
    if (!sel.isValid) {
      probeIndex = text.length - 1;
    } else if (!sel.isCollapsed) {
      probeIndex = sel.start.clamp(0, text.length - 1);
    } else {
      probeIndex = (sel.baseOffset - 1).clamp(0, text.length - 1);
    }
    return _styleAtOffset(probeIndex);
  }

  RichRunStyle _styleAtOffset(int offset) {
    if (_runs.isEmpty) return RichRunStyle.empty;
    var cursor = 0;
    for (final run in _runs) {
      final end = cursor + run.text.length;
      if (offset >= cursor && offset < end) {
        return run.style;
      }
      cursor = end;
    }
    return _runs.last.style;
  }

  @override
  set value(TextEditingValue newValue) {
    if (!_internalUpdate && newValue.text != _syncedText) {
      _reconcileTextChange(_syncedText, newValue.text);
      _syncedText = newValue.text;
      // Only push history when not in the middle of IME composing
      if (!newValue.composing.isValid || newValue.composing.isCollapsed) {
        _pushHistorySnapshot(overrideSelection: newValue.selection);
      }
    } else if (!_internalUpdate &&
        newValue.selection != value.selection &&
        newValue.text == _syncedText) {
      // Moving caret clears any unconsumed pending toggle style
      _pendingTypingStyle = null;
    }
    super.value = newValue;
  }

  void _reconcileTextChange(String oldText, String newText) {
    if (oldText == newText) return;

    var prefix = 0;
    final minLen = oldText.length < newText.length ? oldText.length : newText.length;
    while (prefix < minLen && oldText.codeUnitAt(prefix) == newText.codeUnitAt(prefix)) {
      prefix++;
    }

    var oldEnd = oldText.length;
    var newEnd = newText.length;
    while (oldEnd > prefix &&
        newEnd > prefix &&
        oldText.codeUnitAt(oldEnd - 1) == newText.codeUnitAt(newEnd - 1)) {
      oldEnd--;
      newEnd--;
    }

    final insertedText = newText.substring(prefix, newEnd);
    final insertStyle = _pendingTypingStyle ??
        (prefix > 0
            ? _styleAtOffset(prefix - 1)
            : (_runs.isNotEmpty ? _runs.first.style : RichRunStyle.empty));

    final updated = <RichTextRun>[];
    var cursor = 0;
    var inserted = false;

    for (final run in _runs) {
      final runStart = cursor;
      final runEnd = cursor + run.text.length;
      cursor = runEnd;

      // Completely before edit
      if (runEnd <= prefix) {
        updated.add(run);
        continue;
      }

      // Completely after edit
      if (runStart >= oldEnd) {
        if (!inserted) {
          if (insertedText.isNotEmpty) {
            updated.add(RichTextRun(text: insertedText, style: insertStyle));
          }
          inserted = true;
        }
        updated.add(run);
        continue;
      }

      // Overlapping edit
      if (runStart < prefix) {
        final leftPart = run.text.substring(0, prefix - runStart);
        if (leftPart.isNotEmpty) {
          updated.add(RichTextRun(text: leftPart, style: run.style));
        }
      }

      if (!inserted) {
        if (insertedText.isNotEmpty) {
          updated.add(RichTextRun(text: insertedText, style: insertStyle));
        }
        inserted = true;
      }

      if (runEnd > oldEnd) {
        final rightPart = run.text.substring(oldEnd - runStart);
        if (rightPart.isNotEmpty) {
          updated.add(RichTextRun(text: rightPart, style: run.style));
        }
      }
    }

    if (!inserted && insertedText.isNotEmpty) {
      updated.add(RichTextRun(text: insertedText, style: insertStyle));
    }

    _runs = RichDocument.coalesce(updated);
    if (insertedText.isNotEmpty) {
      _pendingTypingStyle = null;
    }
  }

  /// Applies a transformation to the currently selected range, or sets the
  /// pending typing style if the cursor is collapsed.
  void applyStyleTransform(RichRunStyle Function(RichRunStyle current) transform) {
    final sel = selection;
    if (!sel.isValid || sel.isCollapsed) {
      _pendingTypingStyle = transform(activeStyle);
      notifyListeners();
      return;
    }

    final start = sel.start.clamp(0, text.length);
    final end = sel.end.clamp(0, text.length);
    if (start >= end) return;

    final updated = <RichTextRun>[];
    var cursor = 0;
    for (final run in _runs) {
      final runStart = cursor;
      final runEnd = cursor + run.text.length;
      cursor = runEnd;

      if (runEnd <= start || runStart >= end) {
        updated.add(run);
        continue;
      }

      if (runStart < start) {
        updated.add(
          RichTextRun(
            text: run.text.substring(0, start - runStart),
            style: run.style,
          ),
        );
      }

      final midStart = (start - runStart).clamp(0, run.text.length);
      final midEnd = (end - runStart).clamp(0, run.text.length);
      if (midEnd > midStart) {
        updated.add(
          RichTextRun(
            text: run.text.substring(midStart, midEnd),
            style: transform(run.style),
          ),
        );
      }

      if (runEnd > end) {
        updated.add(
          RichTextRun(
            text: run.text.substring(end - runStart),
            style: run.style,
          ),
        );
      }
    }

    _runs = RichDocument.coalesce(updated);
    _pushHistorySnapshot();
    notifyListeners();
  }

  void toggleBold() {
    final target = !activeStyle.bold;
    applyStyleTransform((s) => s.copyWith(bold: target));
  }

  void toggleItalic() {
    final target = !activeStyle.italic;
    applyStyleTransform((s) => s.copyWith(italic: target));
  }

  void toggleUnderline() {
    final target = !activeStyle.underline;
    applyStyleTransform((s) => s.copyWith(underline: target));
  }

  void setInkColor(String? hex) {
    applyStyleTransform(
      (s) => hex == null ? s.copyWith(clearColor: true) : s.copyWith(colorHex: hex),
    );
  }

  void setHighlightColor(String? hex) {
    applyStyleTransform(
      (s) => hex == null
          ? s.copyWith(clearBackground: true)
          : s.copyWith(backgroundHex: hex),
    );
  }

  void setSelectionFontSize(double? sizePt) {
    applyStyleTransform(
      (s) => sizePt == null
          ? s.copyWith(clearFontSize: true)
          : s.copyWith(fontSizePt: sizePt),
    );
  }

  void setSelectionFontFamily(String? fontKey) {
    applyStyleTransform(
      (s) => fontKey == null
          ? s.copyWith(clearFontFamily: true)
          : s.copyWith(fontFamilyKey: fontKey),
    );
  }

  /// Inserts paired Chinese quotes (e.g. 「」 or “”) around selection or places caret inside.
  void insertPairedQuotes(String open, String close) {
    final sel = selection.isValid
        ? selection
        : TextSelection.collapsed(offset: text.length);
    final start = sel.start.clamp(0, text.length);
    final end = sel.end.clamp(0, text.length);
    final selected = text.substring(start, end);
    final replacement = '$open$selected$close';
    final newText = text.replaceRange(start, end, replacement);
    final newCaret = selected.isEmpty ? start + open.length : start + replacement.length;

    value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: newCaret),
    );
  }

  /// Inserts punctuation or full-width indent at the current cursor.
  void insertSnippet(String snippet) {
    final sel = selection.isValid
        ? selection
        : TextSelection.collapsed(offset: text.length);
    final start = sel.start.clamp(0, text.length);
    final end = sel.end.clamp(0, text.length);
    final newText = text.replaceRange(start, end, snippet);
    value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: start + snippet.length),
    );
  }

  /// Extracts the currently selected text with all of its exact [RichRunStyle] runs.
  RichDocument? extractSelectedDocument() {
    final sel = selection;
    if (!sel.isValid || sel.isCollapsed) return null;
    final start = sel.start.clamp(0, text.length);
    final end = sel.end.clamp(0, text.length);
    if (start >= end) return null;

    final out = <RichTextRun>[];
    var cursor = 0;
    for (final run in _runs) {
      final runStart = cursor;
      final runEnd = cursor + run.text.length;
      cursor = runEnd;
      if (runEnd <= start || runStart >= end) continue;
      final segStart = (start - runStart).clamp(0, run.text.length);
      final segEnd = (end - runStart).clamp(0, run.text.length);
      if (segEnd > segStart) {
        out.add(
          RichTextRun(
            text: run.text.substring(segStart, segEnd),
            style: run.style,
          ),
        );
      }
    }
    return RichDocument(out);
  }

  /// Removes the currently selected range cleanly (used for Cut-to-Clipbox).
  void deleteSelection() {
    final sel = selection;
    if (!sel.isValid || sel.isCollapsed) return;
    final start = sel.start.clamp(0, text.length);
    final end = sel.end.clamp(0, text.length);
    if (start >= end) return;
    final newText = text.replaceRange(start, end, '');
    value = TextEditingValue(
      text: newText,
      selection: TextSelection.collapsed(offset: start),
    );
  }

  /// Inserts a [RichDocument] (e.g. from Clipbox) at the current cursor preserving styles.
  void insertRichDocumentAtCursor(RichDocument doc) {
    if (doc.runs.isEmpty) return;
    final sel = selection.isValid
        ? selection
        : TextSelection.collapsed(offset: text.length);
    final start = sel.start.clamp(0, text.length);
    final end = sel.end.clamp(0, text.length);

    final updated = <RichTextRun>[];
    var cursor = 0;
    var inserted = false;

    for (final run in _runs) {
      final runStart = cursor;
      final runEnd = cursor + run.text.length;
      cursor = runEnd;

      if (runEnd <= start) {
        updated.add(run);
        continue;
      }
      if (runStart >= end) {
        if (!inserted) {
          updated.addAll(doc.runs);
          inserted = true;
        }
        updated.add(run);
        continue;
      }

      if (runStart < start) {
        updated.add(
          RichTextRun(
            text: run.text.substring(0, start - runStart),
            style: run.style,
          ),
        );
      }
      if (!inserted) {
        updated.addAll(doc.runs);
        inserted = true;
      }
      if (runEnd > end) {
        updated.add(
          RichTextRun(
            text: run.text.substring(end - runStart),
            style: run.style,
          ),
        );
      }
    }
    if (!inserted) {
      updated.addAll(doc.runs);
    }

    final coalesced = RichDocument.coalesce(updated);
    final nextText = coalesced.map((e) => e.text).join();
    final insertedLen = doc.plainText.length;

    _internalUpdate = true;
    _runs = coalesced;
    _syncedText = nextText;
    value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(
        offset: (start + insertedLen).clamp(0, nextText.length),
      ),
    );
    _pushHistorySnapshot();
    _internalUpdate = false;
    notifyListeners();
  }

  /// Replaces the entire rich document while pushing onto Undo history (for Paragraph Reorder).
  void replaceDocumentWithHistory(RichDocument doc) {
    final coalesced = RichDocument.coalesce(doc.runs);
    final nextText = coalesced.map((e) => e.text).join();
    _internalUpdate = true;
    _runs = coalesced;
    _syncedText = nextText;
    value = TextEditingValue(
      text: nextText,
      selection: TextSelection.collapsed(offset: nextText.length),
    );
    _pushHistorySnapshot();
    _internalUpdate = false;
    notifyListeners();
  }

  /// Formats all non-empty paragraphs with standard Chinese 2 full-width spaces (　　)
  /// and collapses excessive blank lines while preserving inline rich styles.
  void autoFormatChineseParagraphs() {
    if (text.trim().isEmpty) return;

    // Build paragraph runs preserving per-character style
    final charStyles = <RichRunStyle>[];
    for (final run in _runs) {
      for (var i = 0; i < run.text.length; i++) {
        charStyles.add(run.style);
      }
    }

    final raw = text;
    final newRuns = <RichTextRun>[];
    var lineStart = 0;
    var firstParagraph = true;

    void processLine(int start, int end) {
      var trimmedStart = start;
      while (trimmedStart < end && _isIndentOrSpace(raw.codeUnitAt(trimmedStart))) {
        trimmedStart++;
      }
      var trimmedEnd = end;
      while (trimmedEnd > trimmedStart && _isIndentOrSpace(raw.codeUnitAt(trimmedEnd - 1))) {
        trimmedEnd--;
      }
      if (trimmedStart >= trimmedEnd) return;

      if (!firstParagraph) {
        newRuns.add(const RichTextRun(text: '\n\n'));
      }
      firstParagraph = false;

      final leadStyle = trimmedStart < charStyles.length
          ? charStyles[trimmedStart]
          : RichRunStyle.empty;
      newRuns.add(RichTextRun(text: '　　', style: leadStyle));

      var segStart = trimmedStart;
      var segStyle = leadStyle;
      for (var i = trimmedStart; i < trimmedEnd; i++) {
        final st = i < charStyles.length ? charStyles[i] : RichRunStyle.empty;
        if (st != segStyle) {
          newRuns.add(RichTextRun(text: raw.substring(segStart, i), style: segStyle));
          segStart = i;
          segStyle = st;
        }
      }
      if (segStart < trimmedEnd) {
        newRuns.add(RichTextRun(text: raw.substring(segStart, trimmedEnd), style: segStyle));
      }
    }

    for (var i = 0; i < raw.length; i++) {
      if (raw.codeUnitAt(i) == 0x0A) {
        processLine(lineStart, i);
        lineStart = i + 1;
      }
    }
    if (lineStart <= raw.length) {
      processLine(lineStart, raw.length);
    }

    final coalesced = RichDocument.coalesce(newRuns);
    final formattedText = coalesced.map((e) => e.text).join();

    _internalUpdate = true;
    _runs = coalesced;
    _syncedText = formattedText;
    value = TextEditingValue(
      text: formattedText,
      selection: TextSelection.collapsed(offset: formattedText.length),
    );
    _pushHistorySnapshot();
    _internalUpdate = false;
    notifyListeners();
  }

  bool _isIndentOrSpace(int codeUnit) {
    return codeUnit == 0x20 || // space
        codeUnit == 0x09 || // tab
        codeUnit == 0x3000 || // full-width ideographic space 　
        codeUnit == 0x0D; // CR
  }

  void undo() {
    if (!canUndo) return;
    _historyIndex--;
    _restoreHistoryEntry(_history[_historyIndex]);
  }

  void redo() {
    if (!canRedo) return;
    _historyIndex++;
    _restoreHistoryEntry(_history[_historyIndex]);
  }

  void _restoreHistoryEntry(_EditorHistoryEntry entry) {
    _internalUpdate = true;
    _runs = List<RichTextRun>.from(entry.runs);
    _syncedText = _runs.map((e) => e.text).join();
    _pendingTypingStyle = null;
    final clampedOffset = entry.selection.baseOffset.clamp(0, _syncedText.length);
    value = TextEditingValue(
      text: _syncedText,
      selection: TextSelection.collapsed(offset: clampedOffset),
    );
    _internalUpdate = false;
    notifyListeners();
  }

  void _pushHistorySnapshot({TextSelection? overrideSelection}) {
    if (_historyIndex >= 0 && _historyIndex < _history.length - 1) {
      _history.removeRange(_historyIndex + 1, _history.length);
    }
    if (_history.isNotEmpty) {
      final last = _history.last;
      if (_runsEqual(last.runs, _runs)) return;
    }
    _history.add(
      _EditorHistoryEntry(
        runs: List<RichTextRun>.from(_runs),
        selection: overrideSelection ?? selection,
      ),
    );
    if (_history.length > _maxHistory) {
      _history.removeAt(0);
    }
    _historyIndex = _history.length - 1;
  }

  bool _runsEqual(List<RichTextRun> a, List<RichTextRun> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].text != b[i].text || a[i].style != b[i].style) return false;
    }
    return true;
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final baseStyle = style ?? const TextStyle();
    if (_runs.isEmpty) {
      return TextSpan(style: baseStyle, text: text);
    }

    final composing = value.composing;
    final hasComposing =
        withComposing && composing.isValid && !composing.isCollapsed;
    final hasSearch =
        _searchMatchOffsets.isNotEmpty && _searchMatchLength > 0;

    final children = <InlineSpan>[];
    var cursor = 0;

    for (final run in _runs) {
      final runStart = cursor;
      final runEnd = cursor + run.text.length;
      cursor = runEnd;

      final runTextStyle = run.style.toTextStyle(baseStyle, isDark: isDarkMode);

      if (!hasComposing && !hasSearch) {
        children.add(TextSpan(text: run.text, style: runTextStyle));
        continue;
      }

      // Collect all split boundaries within [runStart, runEnd]
      final cutPoints = <int>{runStart, runEnd};
      if (hasComposing && runEnd > composing.start && runStart < composing.end) {
        cutPoints.add(composing.start.clamp(runStart, runEnd));
        cutPoints.add(composing.end.clamp(runStart, runEnd));
      }

      final overlappingMatches = <({int start, int end, bool isActive})>[];
      if (hasSearch) {
        for (var i = 0; i < _searchMatchOffsets.length; i++) {
          final mStart = _searchMatchOffsets[i];
          final mEnd = mStart + _searchMatchLength;
          if (mEnd <= runStart) continue;
          if (mStart >= runEnd) break;
          final clampedS = mStart.clamp(runStart, runEnd);
          final clampedE = mEnd.clamp(runStart, runEnd);
          if (clampedE > clampedS) {
            cutPoints.add(clampedS);
            cutPoints.add(clampedE);
            overlappingMatches.add((
              start: clampedS,
              end: clampedE,
              isActive: i == _activeSearchMatchIndex,
            ));
          }
        }
      }

      if (cutPoints.length == 2 && overlappingMatches.isEmpty) {
        final inComposing = hasComposing &&
            runStart >= composing.start &&
            runEnd <= composing.end;
        children.add(
          TextSpan(
            text: run.text,
            style: inComposing
                ? runTextStyle.copyWith(decoration: TextDecoration.underline)
                : runTextStyle,
          ),
        );
        continue;
      }

      final sortedCuts = cutPoints.toList()..sort();
      for (var c = 0; c < sortedCuts.length - 1; c++) {
        final segStart = sortedCuts[c];
        final segEnd = sortedCuts[c + 1];
        if (segEnd <= segStart) continue;

        var segStyle = runTextStyle;
        if (hasComposing &&
            segStart >= composing.start &&
            segEnd <= composing.end) {
          segStyle = segStyle.copyWith(decoration: TextDecoration.underline);
        }

        for (final m in overlappingMatches) {
          if (segStart >= m.start && segEnd <= m.end) {
            if (m.isActive) {
              segStyle = segStyle.copyWith(
                backgroundColor: const Color(0xFFC96F53),
                color: Colors.white,
              );
            } else {
              segStyle = segStyle.copyWith(
                backgroundColor: isDarkMode
                    ? const Color(0x66D99B43)
                    : const Color(0x77F0C975),
              );
            }
            break;
          }
        }

        children.add(
          TextSpan(
            text: run.text.substring(segStart - runStart, segEnd - runStart),
            style: segStyle,
          ),
        );
      }
    }

    return TextSpan(style: baseStyle, children: children);
  }
}
