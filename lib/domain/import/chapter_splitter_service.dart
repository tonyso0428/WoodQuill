import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import '../../core/utils/cjk_word_counter.dart';

enum SplitMode {
  smartHeading('智能识别章节'),
  fixedWordCount('按字数切分'),
  customDelimiter('按自定义分隔符');

  const SplitMode(this.label);
  final String label;
}

enum MultiFileImportMode {
  oneFilePerChapter('每文件一章'),
  mergeAndAutoSplit('合并后自动分章');

  const MultiFileImportMode(this.label);
  final String label;
}

class ImportedSourceFile {
  const ImportedSourceFile({
    required this.id,
    required this.fileName,
    required this.baseName,
    required this.content,
    required this.wordCount,
  });

  final String id;
  final String fileName;
  final String baseName;
  final String content;
  final int wordCount;
}

class SplitChapterDraft {
  const SplitChapterDraft({
    required this.title,
    required this.content,
    required this.wordCount,
  });

  final String title;
  final String content;
  final int wordCount;

  SplitChapterDraft copyWith({
    String? title,
    String? content,
    int? wordCount,
  }) {
    return SplitChapterDraft(
      title: title ?? this.title,
      content: content ?? this.content,
      wordCount: wordCount ?? this.wordCount,
    );
  }
}

class ChapterSplitterService {
  /// Default regex recognizing Chinese & English novel chapter/volume headings.
  /// Matches lines like:
  /// - 第一章 雨夜 / 第12章 / 第108回 / 第三节 / 第五话
  /// - 序章 / 楔子 / 引子 / 尾声 / 番外一 / 后记
  /// - Chapter 1 / Chapter 12: The Letter / Prologue / Epilogue
  static final RegExp _smartHeadingRegex = RegExp(
    r'^(?:'
    r'第[零一二三四五六七八九十百千万两〇0-9]{1,8}[章回节话幕集部篇](?:[\s　:：·\-—、.].*)?'
    r'|(?:序章|序幕|楔子|引子|前言|终章|尾声|后记|番外)(?:[\s　0-9零一二三四五六七八九十:：·\-—、.].*)?'
    r'|(?:Chapter|CHAPTER|Part|PART)\s+[0-9IVXLCDM]+(?:[\s:：\-—.].*)?'
    r'|(?:Prologue|Epilogue)(?:[\s:：\-—.].*)?'
    r')$',
  );

  /// Secondary looser heading regex for numbered titles like "01 雨夜" / "一、初见"
  /// when strict Chinese chapter keywords aren't present.
  static final RegExp _looseNumberHeadingRegex = RegExp(
    r'^(?:[0-9]{1,4}[\.、\s　]+.{1,28}|[一二三四五六七八九十百]{1,4}[、\.][\s　]*.{1,28})$',
  );

  /// Extracts clean plain text from `.txt` or `.docx` bytes.
  static String extractPlainTextFromFileBytes(Uint8List bytes, String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.docx')) {
      return _extractTextFromDocx(bytes);
    }
    return _decodeTextBytes(bytes);
  }

  static String _decodeTextBytes(Uint8List bytes) {
    if (bytes.isEmpty) return '';
    // Strip UTF-8 BOM if present
    var data = bytes;
    if (data.length >= 3 && data[0] == 0xEF && data[1] == 0xBB && data[2] == 0xBF) {
      data = data.sublist(3);
    }
    // Check UTF-16 LE BOM
    if (data.length >= 2 && data[0] == 0xFF && data[1] == 0xFE) {
      final units = <int>[];
      for (var i = 2; i + 1 < data.length; i += 2) {
        units.add(data[i] | (data[i + 1] << 8));
      }
      return String.fromCharCodes(units).replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    }
    // Check UTF-16 BE BOM
    if (data.length >= 2 && data[0] == 0xFE && data[1] == 0xFF) {
      final units = <int>[];
      for (var i = 2; i + 1 < data.length; i += 2) {
        units.add((data[i] << 8) | data[i + 1]);
      }
      return String.fromCharCodes(units).replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    }

    final decoded = utf8.decode(data, allowMalformed: true);
    return decoded.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
  }

  static String _extractTextFromDocx(Uint8List bytes) {
    final archive = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? docEntry;
    for (final file in archive) {
      if (file.name == 'word/document.xml') {
        docEntry = file;
        break;
      }
    }
    if (docEntry == null) {
      throw const FormatException('无法读取该 .docx 文件的正文内容');
    }
    final xmlStr = utf8.decode(docEntry.content as List<int>, allowMalformed: true);
    final document = XmlDocument.parse(xmlStr);

    final paragraphs = <String>[];
    for (final pNode in document.findAllElements('p', namespace: '*')) {
      final buf = StringBuffer();
      for (final node in pNode.descendants) {
        if (node is XmlElement) {
          if (node.name.local == 't') {
            buf.write(node.innerText);
          } else if (node.name.local == 'br') {
            buf.write('\n');
          } else if (node.name.local == 'tab') {
            buf.write('　');
          }
        }
      }
      paragraphs.add(buf.toString());
    }
    return paragraphs.join('\n');
  }

  /// Splits a long novel string into chapters according to the selected [mode].
  static List<SplitChapterDraft> split(
    String rawText, {
    SplitMode mode = SplitMode.smartHeading,
    int wordsPerChapter = 3000,
    String customDelimiter = '###',
    bool includeLooseNumberHeadings = false,
  }) {
    final normalized =
        rawText.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    if (normalized.isEmpty) return const [];

    switch (mode) {
      case SplitMode.smartHeading:
        return _splitByHeadings(
          normalized,
          includeLooseNumbers: includeLooseNumberHeadings,
          fallbackWordsPerChapter: wordsPerChapter,
        );
      case SplitMode.fixedWordCount:
        return _splitByWordCount(
          normalized,
          targetWords: wordsPerChapter.clamp(300, 50000),
        );
      case SplitMode.customDelimiter:
        return _splitByCustomDelimiter(normalized, customDelimiter);
    }
  }

  static List<SplitChapterDraft> _splitByHeadings(
    String text, {
    required bool includeLooseNumbers,
    required int fallbackWordsPerChapter,
  }) {
    final lines = text.split('\n');
    final headingIndices = <int>[];

    for (var i = 0; i < lines.length; i++) {
      final trimmed = lines[i].trim();
      if (trimmed.isEmpty || trimmed.length > 42) continue;
      if (_smartHeadingRegex.hasMatch(trimmed)) {
        headingIndices.add(i);
      } else if (includeLooseNumbers && _looseNumberHeadingRegex.hasMatch(trimmed)) {
        headingIndices.add(i);
      }
    }

    // If no headings matched at all, keep as single chapter if short, or split gracefully by word count if long
    if (headingIndices.isEmpty) {
      final totalWc = CjkWordCounter.count(text);
      if (totalWc > fallbackWordsPerChapter * 1.4) {
        return _splitByWordCount(text, targetWords: fallbackWordsPerChapter);
      }
      return [
        SplitChapterDraft(
          title: '第一章',
          content: text,
          wordCount: totalWc,
        ),
      ];
    }

    final chapters = <SplitChapterDraft>[];

    // Preserve any meaningful preface text before the very first chapter heading
    if (headingIndices.first > 0) {
      final preface = lines.sublist(0, headingIndices.first).join('\n').trim();
      if (preface.isNotEmpty) {
        chapters.add(
          SplitChapterDraft(
            title: '楔子 / 前言',
            content: preface,
            wordCount: CjkWordCounter.count(preface),
          ),
        );
      }
    }

    for (var idx = 0; idx < headingIndices.length; idx++) {
      final startLine = headingIndices[idx];
      final endLine =
          idx + 1 < headingIndices.length ? headingIndices[idx + 1] : lines.length;
      final title = lines[startLine].trim();
      final body = startLine + 1 < endLine
          ? lines.sublist(startLine + 1, endLine).join('\n').trim()
          : '';
      chapters.add(
        SplitChapterDraft(
          title: title,
          content: body,
          wordCount: CjkWordCounter.count(body),
        ),
      );
    }

    return chapters;
  }

  static List<SplitChapterDraft> _splitByWordCount(
    String text, {
    required int targetWords,
  }) {
    final paragraphs = text
        .split('\n')
        .map((e) => e.trimRight())
        .where((e) => e.trim().isNotEmpty)
        .toList();

    final chapters = <SplitChapterDraft>[];
    final currentParas = <String>[];
    var currentWords = 0;

    void flushChapter() {
      if (currentParas.isEmpty) return;
      final content = currentParas.join('\n\n');
      chapters.add(
        SplitChapterDraft(
          title: '第${chapters.length + 1}章',
          content: content,
          wordCount: CjkWordCounter.count(content),
        ),
      );
      currentParas.clear();
      currentWords = 0;
    }

    for (final para in paragraphs) {
      final pWords = CjkWordCounter.count(para);
      if (currentWords > 0 && currentWords + pWords > targetWords) {
        flushChapter();
      }
      currentParas.add(para);
      currentWords += pWords;
    }
    flushChapter();

    return chapters;
  }

  static List<SplitChapterDraft> _splitByCustomDelimiter(
    String text,
    String delimiter,
  ) {
    final delim = delimiter.trim();
    if (delim.isEmpty) {
      return [
        SplitChapterDraft(
          title: '第一章',
          content: text,
          wordCount: CjkWordCounter.count(text),
        ),
      ];
    }

    final chunks = text.split(delim);
    final chapters = <SplitChapterDraft>[];
    for (final chunk in chunks) {
      final trimmed = chunk.trim();
      if (trimmed.isEmpty) continue;
      final lines = trimmed.split('\n');
      String title;
      String body;
      if (lines.length > 1 && lines.first.trim().length <= 36) {
        title = lines.first.trim();
        body = lines.sublist(1).join('\n').trim();
      } else {
        title = '第${chapters.length + 1}章';
        body = trimmed;
      }
      chapters.add(
        SplitChapterDraft(
          title: title,
          content: body,
          wordCount: CjkWordCounter.count(body),
        ),
      );
    }
    return chapters;
  }

  // ---------------------------------------------------------------------------
  // Multi-File Batch Import & Natural Chapter Ordering (Chinese + Arabic)
  // ---------------------------------------------------------------------------

  static final RegExp _leadingChapterTagRegex = RegExp(
    r'^(?:第[零一二三四五六七八九十百千万两〇0-9]{1,8}[章回节话幕集部篇]|(?:序章|序幕|楔子|引子|前言|终章|尾声|后记|番外)|(?:Chapter|CHAPTER)\s+[0-9]+)',
  );

  static final RegExp _pureNumberTitleRegex = RegExp(r'^[0-9零一二三四五六七八九十百千万两〇\s_\-.]+$');

  static final RegExp _tokenRegex = RegExp(
    r'([0-9]+|[零一二三四五六七八九十百千万两〇]+|[^0-9零一二三四五六七八九十百千万两〇]+)',
  );

  /// Parses common Chinese numerals (零..九千九百九十九) into integers for natural sorting.
  static int? parseChineseNumeral(String text) {
    if (text.isEmpty) return null;
    const digits = {
      '零': 0,
      '〇': 0,
      '一': 1,
      '二': 2,
      '两': 2,
      '三': 3,
      '四': 4,
      '五': 5,
      '六': 6,
      '七': 7,
      '八': 8,
      '九': 9,
    };
    const units = {'十': 10, '百': 100, '千': 1000, '万': 10000};

    var total = 0;
    var section = 0;
    var current = 0;
    var hasDigit = false;

    for (final rune in text.runes) {
      final ch = String.fromCharCode(rune);
      if (digits.containsKey(ch)) {
        current = digits[ch]!;
        hasDigit = true;
      } else if (units.containsKey(ch)) {
        final unit = units[ch]!;
        if (unit == 10000) {
          section = (section + (hasDigit ? current : 1)) * 10000;
          total += section;
          section = 0;
          current = 0;
          hasDigit = false;
        } else {
          final val = hasDigit ? current : 1;
          section += val * unit;
          current = 0;
          hasDigit = false;
        }
      } else {
        return null;
      }
    }
    return total + section + current;
  }

  static int _specialPrefixRank(String s) {
    final t = s.trim();
    if (RegExp(r'^(序章|序幕|楔子|引子|前言|Prologue)', caseSensitive: false)
        .hasMatch(t)) {
      return -1;
    }
    if (RegExp(r'^(终章|尾声|后记|番外|Epilogue)', caseSensitive: false)
        .hasMatch(t)) {
      return 1;
    }
    return 0;
  }

  /// Natural comparator supporting both Arabic (`2.txt` < `10.txt`) and Chinese
  /// chapter numerals (`第二章.txt` < `第十章.txt`), plus preface/epilogue ordering.
  static int naturalCompareFileNames(String a, String b) {
    final rankA = _specialPrefixRank(a);
    final rankB = _specialPrefixRank(b);
    if (rankA != rankB) return rankA.compareTo(rankB);

    final tokensA = _tokenRegex.allMatches(a).map((m) => m.group(0)!).toList();
    final tokensB = _tokenRegex.allMatches(b).map((m) => m.group(0)!).toList();
    final len = tokensA.length < tokensB.length ? tokensA.length : tokensB.length;

    for (var i = 0; i < len; i++) {
      final ta = tokensA[i];
      final tb = tokensB[i];
      if (ta == tb) continue;

      final numA = int.tryParse(ta) ?? parseChineseNumeral(ta);
      final numB = int.tryParse(tb) ?? parseChineseNumeral(tb);
      if (numA != null && numB != null) {
        if (numA != numB) return numA.compareTo(numB);
        continue;
      }
      final cmp = ta.toLowerCase().compareTo(tb.toLowerCase());
      if (cmp != 0) return cmp;
    }
    return tokensA.length.compareTo(tokensB.length);
  }

  /// Sorts a list of uploaded source files in natural story order.
  static List<ImportedSourceFile> sortFilesNaturally(
    List<ImportedSourceFile> files,
  ) {
    final copy = List<ImportedSourceFile>.from(files);
    copy.sort((a, b) => naturalCompareFileNames(a.baseName, b.baseName));
    return copy;
  }

  /// Converts one or multiple uploaded files into ordered [SplitChapterDraft]s.
  static List<SplitChapterDraft> buildDraftsFromFiles(
    List<ImportedSourceFile> files, {
    required MultiFileImportMode multiMode,
    bool autoNumberChapters = true,
    SplitMode splitMode = SplitMode.smartHeading,
    int wordsPerChapter = 3000,
    String customDelimiter = '###',
    bool includeLooseNumberHeadings = false,
  }) {
    if (files.isEmpty) return const [];

    if (files.length == 1 || multiMode == MultiFileImportMode.mergeAndAutoSplit) {
      final combined = files.map((f) => f.content.trim()).where((s) => s.isNotEmpty).join('\n\n');
      return split(
        combined,
        mode: splitMode,
        wordsPerChapter: wordsPerChapter,
        customDelimiter: customDelimiter,
        includeLooseNumberHeadings: includeLooseNumberHeadings,
      );
    }

    // One file per chapter mode
    final drafts = <SplitChapterDraft>[];
    for (var i = 0; i < files.length; i++) {
      final file = files[i];
      final cleanBase = file.baseName.trim();
      final lines = file.content.replaceAll('\r\n', '\n').trim().split('\n');
      var body = file.content.trim();
      var title = cleanBase;

      // If the very first line of the file is identical to the filename or is a clean chapter heading when filename is purely numeric
      if (lines.isNotEmpty) {
        final firstLine = lines.first.trim();
        if (firstLine == cleanBase && lines.length > 1) {
          body = lines.sublist(1).join('\n').trim();
        } else if (_pureNumberTitleRegex.hasMatch(cleanBase) &&
            firstLine.length <= 36 &&
            _smartHeadingRegex.hasMatch(firstLine)) {
          title = firstLine;
          body = lines.length > 1 ? lines.sublist(1).join('\n').trim() : '';
        }
      }

      if (autoNumberChapters && !_leadingChapterTagRegex.hasMatch(title)) {
        if (title.isEmpty || _pureNumberTitleRegex.hasMatch(title)) {
          title = '第${i + 1}章';
        } else {
          title = '第${i + 1}章 $title';
        }
      } else if (title.isEmpty) {
        title = '第${i + 1}章';
      }

      drafts.add(
        SplitChapterDraft(
          title: title,
          content: body,
          wordCount: CjkWordCounter.count(body),
        ),
      );
    }
    return drafts;
  }
}

