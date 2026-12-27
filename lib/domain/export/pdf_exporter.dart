import 'dart:io';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import '../../core/utils/color_utils.dart';
import '../models/entities.dart';
import '../models/rich_text_models.dart';
import 'export_models.dart';

class PdfBookExporter {
  /// Exports the book payload to PDF bytes with embedded Chinese TrueType fonts.
  /// Pass [regularFontBytes] and [boldFontBytes] directly in unit tests if rootBundle is unavailable.
  static Future<Uint8List> exportBytes(
    BookExportPayload payload, {
    ByteData? regularFontBytes,
    ByteData? boldFontBytes,
  }) async {
    final regData = regularFontBytes ??
        await rootBundle.load('assets/fonts/LXGWWenKaiLite-Regular.ttf');
    final boldData = boldFontBytes ??
        await rootBundle.load('assets/fonts/LXGWWenKaiLite-Medium.ttf');

    final regularFont = pw.Font.ttf(regData);
    final boldFont = pw.Font.ttf(boldData);

    final opts = payload.options;
    final book = payload.book;
    final pageBg = opts.pdfWarmPaperBg
        ? PdfColor.fromInt(0xFFFAF6F0)
        : PdfColors.white;
    final inkColor = opts.preserveRichStyles
        ? PdfColor.fromInt(0xFF2F2A26)
        : PdfColors.black;
    final subtleColor = PdfColor.fromInt(0xFF7A6F66);
    final accentColor = opts.preserveRichStyles
        ? PdfColor.fromInt(0xFFC96F53)
        : PdfColors.black;
    final oakColor = opts.preserveRichStyles
        ? PdfColor.fromInt(0xFF9C7A5B)
        : PdfColors.grey700;

    final theme = pw.ThemeData.withFont(
      base: regularFont,
      bold: boldFont,
      italic: regularFont,
      boldItalic: boldFont,
    );

    final pdf = pw.Document(
      title: book.title,
      author: book.authorName,
      creator: 'WoodQuill',
      theme: theme,
    );

    final pageTheme = pw.PageTheme(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.symmetric(horizontal: 52, vertical: 56),
      theme: theme,
      buildBackground: (context) => pw.FullPage(
        ignoreMargins: true,
        child: pw.Container(color: pageBg),
      ),
    );

    // 1. Cover / Title Page
    if (opts.includeCoverAndSynopsis) {
      pw.MemoryImage? coverImg;
      final snapPath = book.coverSnapshotPath ?? book.fullCoverImagePath;
      if (snapPath != null && snapPath.isNotEmpty && File(snapPath).existsSync()) {
        try {
          coverImg = pw.MemoryImage(await File(snapPath).readAsBytes());
        } catch (_) {}
      }

      pdf.addPage(
        pw.Page(
          pageTheme: pageTheme,
          build: (context) => pw.Column(
            mainAxisAlignment: pw.MainAxisAlignment.center,
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              if (coverImg != null) ...[
                pw.Container(
                  width: 180,
                  height: 240,
                  decoration: pw.BoxDecoration(
                    borderRadius: pw.BorderRadius.circular(10),
                  ),
                  child: pw.ClipRRect(
                    horizontalRadius: 10,
                    verticalRadius: 10,
                    child: pw.Image(coverImg, fit: pw.BoxFit.cover),
                  ),
                ),
                pw.SizedBox(height: 28),
              ],
              pw.Text(
                book.title,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  font: boldFont,
                  fontSize: 28,
                  color: inkColor,
                ),
              ),
              if (book.authorName.trim().isNotEmpty) ...[
                pw.SizedBox(height: 12),
                pw.Text(
                  book.authorName.trim(),
                  style: pw.TextStyle(fontSize: 14, color: subtleColor),
                ),
              ],
              if (book.synopsis.trim().isNotEmpty) ...[
                pw.SizedBox(height: 30),
                pw.Container(
                  width: 380,
                  padding: const pw.EdgeInsets.all(16),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(
                      color: PdfColor.fromInt(0xFFD8BE9E),
                      width: 0.8,
                    ),
                    borderRadius: pw.BorderRadius.circular(10),
                  ),
                  child: pw.Text(
                    book.synopsis.trim(),
                    style: pw.TextStyle(
                      fontSize: 11.5,
                      color: inkColor,
                      lineSpacing: 5,
                    ),
                  ),
                ),
              ],
              pw.Spacer(),
              pw.Text(
                '由 WoodQuill 木简排版汇出 · 共 ${book.totalWordCount} 字',
                style: pw.TextStyle(fontSize: 9.5, color: subtleColor),
              ),
            ],
          ),
        ),
      );
    }

    // 2. Story Bible (Codex) Pages
    final codex = payload.includedCodex;
    if (codex.isNotEmpty) {
      pdf.addPage(
        pw.MultiPage(
          pageTheme: pageTheme,
          footer: (context) => _buildFooter(context, book.title, subtleColor),
          build: (context) {
            final widgets = <pw.Widget>[
              pw.Text(
                '故事设定本',
                style: pw.TextStyle(
                  font: boldFont,
                  fontSize: 20,
                  color: accentColor,
                ),
              ),
              pw.Divider(color: PdfColor.fromInt(0xFFD8BE9E), thickness: 0.8),
              pw.SizedBox(height: 10),
            ];

            for (final cat in CodexCategory.values) {
              final items = codex.where((e) => e.category == cat).toList();
              if (items.isEmpty) continue;

              widgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 10, bottom: 6),
                  child: pw.Text(
                    cat.label,
                    style: pw.TextStyle(
                      font: boldFont,
                      fontSize: 15,
                      color: oakColor,
                    ),
                  ),
                ),
              );

              for (final entry in items) {
                final richDoc = RichDocument.fromDeltaJson(entry.contentDeltaJson);
                widgets.add(
                  pw.Container(
                    margin: const pw.EdgeInsets.only(bottom: 12),
                    padding: const pw.EdgeInsets.all(12),
                    decoration: pw.BoxDecoration(
                      color: opts.pdfWarmPaperBg
                          ? PdfColor.fromInt(0xFFF3EBDE)
                          : PdfColor.fromInt(0xFFF9F7F4),
                      borderRadius: pw.BorderRadius.circular(8),
                      border: pw.Border.all(
                        color: PdfColor.fromInt(0xFFE5D8C6),
                        width: 0.6,
                      ),
                    ),
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          entry.subtitle.trim().isEmpty
                              ? entry.title
                              : '${entry.title}  ·  ${entry.subtitle.trim()}',
                          style: pw.TextStyle(
                            font: boldFont,
                            fontSize: 13,
                            color: inkColor,
                          ),
                        ),
                        if (entry.attributes.isNotEmpty) ...[
                          pw.SizedBox(height: 6),
                          pw.Wrap(
                            spacing: 6,
                            runSpacing: 4,
                            children: entry.attributes.map((attr) {
                              return pw.Container(
                                padding: const pw.EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: pw.BoxDecoration(
                                  color: PdfColor.fromInt(0xFFEFE6D8),
                                  borderRadius: pw.BorderRadius.circular(6),
                                ),
                                child: pw.Text(
                                  '${attr.key}：${attr.value}',
                                  style: pw.TextStyle(
                                    fontSize: 9.5,
                                    color: inkColor,
                                  ),
                                ),
                              );
                            }).toList(),
                          ),
                        ],
                        if (entry.plainText.trim().isNotEmpty) ...[
                          pw.SizedBox(height: 6),
                          ..._buildRichParagraphWidgets(
                            richDoc,
                            opts: opts,
                            regularFont: regularFont,
                            boldFont: boldFont,
                            defaultInk: inkColor,
                            baseFontSize: (opts.baseFontSizePt - 0.5).clamp(10.0, 16.0),
                            autoIndent: false,
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }
            }
            return widgets;
          },
        ),
      );
    }

    // 3. Manuscript (Volumes & Chapters)
    final chapters = payload.includedChapters;
    final volumeMap = {for (final v in payload.volumes) v.id: v};
    String? lastVolumeId;

    if (chapters.isNotEmpty) {
      pdf.addPage(
        pw.MultiPage(
          pageTheme: pageTheme,
          footer: (context) => _buildFooter(context, book.title, subtleColor),
          build: (context) {
            final widgets = <pw.Widget>[];
            for (var i = 0; i < chapters.length; i++) {
              final ch = chapters[i];
              if (ch.volumeId != null && ch.volumeId != lastVolumeId) {
                final vol = volumeMap[ch.volumeId];
                if (vol != null) {
                  if (i > 0) widgets.add(pw.NewPage());
                  widgets.add(
                    pw.Padding(
                      padding: const pw.EdgeInsets.only(top: 12, bottom: 10),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.center,
                        children: [
                          pw.Text(
                            vol.title,
                            style: pw.TextStyle(
                              font: boldFont,
                              fontSize: 18,
                              color: oakColor,
                            ),
                          ),
                          if (vol.summary.trim().isNotEmpty) ...[
                            pw.SizedBox(height: 4),
                            pw.Text(
                              vol.summary.trim(),
                              style: pw.TextStyle(
                                fontSize: 10.5,
                                color: subtleColor,
                              ),
                            ),
                          ],
                          pw.SizedBox(height: 8),
                          pw.Divider(
                            color: PdfColor.fromInt(0xFFD8BE9E),
                            thickness: 0.6,
                          ),
                        ],
                      ),
                    ),
                  );
                }
                lastVolumeId = ch.volumeId;
              } else if (i > 0) {
                widgets.add(pw.NewPage());
              }

              widgets.add(
                pw.Padding(
                  padding: const pw.EdgeInsets.only(bottom: 14),
                  child: pw.Text(
                    ch.title,
                    style: pw.TextStyle(
                      font: boldFont,
                      fontSize: 16,
                      color: inkColor,
                    ),
                  ),
                ),
              );

              final richDoc = RichDocument.fromDeltaJson(ch.contentDeltaJson);
              widgets.addAll(
                _buildRichParagraphWidgets(
                  richDoc,
                  opts: opts,
                  regularFont: regularFont,
                  boldFont: boldFont,
                  defaultInk: inkColor,
                  baseFontSize: opts.baseFontSizePt,
                  autoIndent: true,
                ),
              );
            }
            return widgets;
          },
        ),
      );
    }

    return pdf.save();
  }

  static List<pw.Widget> _buildRichParagraphWidgets(
    RichDocument doc, {
    required ExportOptions opts,
    required pw.Font regularFont,
    required pw.Font boldFont,
    required PdfColor defaultInk,
    required double baseFontSize,
    required bool autoIndent,
  }) {
    final paragraphs = splitRichDocumentIntoParagraphs(doc);
    final widgets = <pw.Widget>[];

    for (final runs in paragraphs) {
      final plain = runs.map((e) => e.text).join();
      if (plain.trim().isEmpty) continue;

      final spans = <pw.InlineSpan>[];
      if (autoIndent && !plain.startsWith('　　')) {
        spans.add(
          pw.TextSpan(
            text: '　　',
            style: pw.TextStyle(font: regularFont, fontSize: baseFontSize),
          ),
        );
      }

      for (final run in runs) {
        if (run.text.isEmpty) continue;
        final st = run.style;
        final runColor = (opts.preserveRichStyles && st.colorHex != null)
            ? PdfColor.fromHex(ColorUtils.toOoxmlHex(st.colorHex!))
            : defaultInk;
        final runSize = (opts.preserveRichStyles && st.fontSizePt != null)
            ? (st.fontSizePt! * 0.72).clamp(9.0, 24.0)
            : baseFontSize;
        final runBg = (opts.preserveRichStyles && st.backgroundHex != null)
            ? PdfColor.fromHex(ColorUtils.toOoxmlHex(st.backgroundHex!))
            : null;

        spans.add(
          pw.TextSpan(
            text: run.text,
            style: pw.TextStyle(
              font: st.bold ? boldFont : regularFont,
              fontSize: runSize,
              color: runColor,
              decoration:
                  st.underline ? pw.TextDecoration.underline : pw.TextDecoration.none,
              background: runBg != null ? pw.BoxDecoration(color: runBg) : null,
            ),
          ),
        );
      }

      widgets.add(
        pw.Padding(
          padding: const pw.EdgeInsets.only(bottom: 8),
          child: pw.RichText(
            text: pw.TextSpan(
              style: pw.TextStyle(
                font: regularFont,
                fontSize: baseFontSize,
                color: defaultInk,
                lineSpacing: 5,
              ),
              children: spans,
            ),
          ),
        ),
      );
    }
    return widgets;
  }

  static pw.Widget _buildFooter(
    pw.Context context,
    String bookTitle,
    PdfColor subtleColor,
  ) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 12),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(bookTitle, style: pw.TextStyle(fontSize: 9, color: subtleColor)),
          pw.Text(
            '${context.pageNumber} / ${context.pagesCount}',
            style: pw.TextStyle(fontSize: 9, color: subtleColor),
          ),
        ],
      ),
    );
  }
}
