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

class SplitChapterDraft {
  const SplitChapterDraft({
    required this.title,
    required this.content,
    required this.wordCount,
  });

  final String title;
  final String content;
  final int wordCount;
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
}
