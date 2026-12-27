import '../../core/theme/wood_tokens.dart';
import '../models/entities.dart';
import '../models/rich_text_models.dart';

enum ExportFormat {
  docx('docx', 'Word 文档 (.docx)', '保留字体、字号、粗体与墨色，兼容 Word / WPS'),
  pdf('pdf', 'PDF 电子书 (.pdf)', '内嵌中文字体精美排版，适合通读与打印'),
  txt('txt', '纯文本 (.txt)', 'UTF-8 通用格式，适合投稿与网文平台上传');

  const ExportFormat(this.extension, this.label, this.subtitle);
  final String extension;
  final String label;
  final String subtitle;
}

class ExportOptions {
  const ExportOptions({
    required this.format,
    this.includeCoverAndSynopsis = true,
    this.includeCodex = true,
    this.selectedCodexCategories = const {
      CodexCategory.character,
      CodexCategory.world,
      CodexCategory.location,
      CodexCategory.item,
      CodexCategory.outline,
      CodexCategory.note,
    },
    this.selectedChapterIds = const {},
    this.preserveRichStyles = true,
    this.pdfWarmPaperBg = false,
    this.fontFamily = EditorFontFamily.serif,
    this.baseFontSizePt = 12.0,
  });

  final ExportFormat format;
  final bool includeCoverAndSynopsis;
  final bool includeCodex;
  final Set<CodexCategory> selectedCodexCategories;
  final Set<String> selectedChapterIds;
  final bool preserveRichStyles;
  final bool pdfWarmPaperBg;
  final EditorFontFamily fontFamily;
  final double baseFontSizePt;
}

class BookExportPayload {
  const BookExportPayload({
    required this.book,
    required this.volumes,
    required this.chapters,
    required this.codexEntries,
    required this.options,
  });

  final Book book;
  final List<Volume> volumes;
  final List<Chapter> chapters;
  final List<CodexEntry> codexEntries;
  final ExportOptions options;

  List<Chapter> get includedChapters {
    if (options.selectedChapterIds.isEmpty) return chapters;
    return chapters
        .where((c) => options.selectedChapterIds.contains(c.id))
        .toList();
  }

  List<CodexEntry> get includedCodex {
    if (!options.includeCodex) return const [];
    return codexEntries
        .where((e) => options.selectedCodexCategories.contains(e.category))
        .toList();
  }
}

/// Breaks a [RichDocument] into paragraph-level lists of [RichTextRun].
List<List<RichTextRun>> splitRichDocumentIntoParagraphs(RichDocument doc) {
  final paragraphs = <List<RichTextRun>>[];
  var current = <RichTextRun>[];

  for (final run in doc.runs) {
    final parts = run.text.split('\n');
    for (var i = 0; i < parts.length; i++) {
      final seg = parts[i];
      if (seg.isNotEmpty) {
        current.add(RichTextRun(text: seg, style: run.style));
      }
      if (i < parts.length - 1) {
        paragraphs.add(current);
        current = <RichTextRun>[];
      }
    }
  }
  if (current.isNotEmpty || paragraphs.isEmpty) {
    paragraphs.add(current);
  }
  return paragraphs;
}
