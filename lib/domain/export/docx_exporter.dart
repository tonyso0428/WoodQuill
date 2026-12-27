import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:xml/xml.dart';
import '../../core/theme/wood_tokens.dart';
import '../../core/utils/color_utils.dart';
import '../models/entities.dart';
import '../models/rich_text_models.dart';
import 'export_models.dart';

/// Pure-Dart ECMA-376 OpenXML (.docx) exporter.
/// Generates a real Microsoft Word / WPS compatible archive with:
/// - Heading hierarchy (Book Title, Codex Categories, Volumes, Chapters)
/// - Full span-level formatting: EastAsia font, font size (half-pt), Bold, Italic,
///   Underline, Text Color, Highlight Shading (or clean black submission mode)
/// - Bordered Word tables (`<w:tbl>`) for Character / World Codex attribute cards!
class DocxOoxmlExporter {
  static const String _wNs =
      'http://schemas.openxmlformats.org/wordprocessingml/2006/main';

  static Uint8List exportBytes(BookExportPayload payload) {
    final archive = Archive();

    void addXml(String path, String xmlContent) {
      final bytes = utf8.encode(xmlContent);
      archive.addFile(ArchiveFile(path, bytes.length, bytes));
    }

    addXml('[Content_Types].xml', _contentTypesXml);
    addXml('_rels/.rels', _rootRelsXml);
    addXml('word/_rels/document.xml.rels', _docRelsXml);
    addXml('word/styles.xml', _buildStylesXml(payload.options));
    addXml('word/document.xml', _buildDocumentXml(payload));

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  static String _buildDocumentXml(BookExportPayload payload) {
    final opts = payload.options;
    final book = payload.book;
    final defaultEastAsia = opts.fontFamily.docxEastAsiaFont;
    final baseHalfPt = (opts.baseFontSizePt * 2).round();

    final builder = XmlBuilder();
    builder.processing('xml', 'version="1.0" encoding="UTF-8" standalone="yes"');
    builder.element(
      'w:document',
      attributes: {'xmlns:w': _wNs},
      nest: () {
        builder.element('w:body', nest: () {
          // 1. Cover / Title Block
          if (opts.includeCoverAndSynopsis) {
            _writeHeadingParagraph(
              builder,
              book.title,
              styleId: 'Title',
              eastAsiaFont: defaultEastAsia,
              halfPt: 44,
              colorHex: opts.preserveRichStyles ? '2F2A26' : '000000',
              center: true,
            );

            if (book.authorName.trim().isNotEmpty) {
              _writeSimpleParagraph(
                builder,
                '作者：${book.authorName.trim()}',
                eastAsiaFont: defaultEastAsia,
                halfPt: 24,
                colorHex: opts.preserveRichStyles ? '7A6F66' : '333333',
                center: true,
                spaceAfter: 240,
              );
            }

            if (book.synopsis.trim().isNotEmpty) {
              _writeHeadingParagraph(
                builder,
                '作品简介',
                styleId: 'Heading2',
                eastAsiaFont: defaultEastAsia,
                halfPt: 28,
                colorHex: opts.preserveRichStyles ? '9C7A5B' : '000000',
              );
              for (final line in book.synopsis.split('\n')) {
                final trimmed = line.trim();
                if (trimmed.isEmpty) continue;
                _writeSimpleParagraph(
                  builder,
                  trimmed,
                  eastAsiaFont: defaultEastAsia,
                  halfPt: baseHalfPt,
                  indentFirstLine: true,
                );
              }
            }

            _writePageBreak(builder);
          }

          // 2. Story Bible (Codex) Section
          final codex = payload.includedCodex;
          if (codex.isNotEmpty) {
            _writeHeadingParagraph(
              builder,
              '故事设定本',
              styleId: 'Heading1',
              eastAsiaFont: defaultEastAsia,
              halfPt: 34,
              colorHex: opts.preserveRichStyles ? 'C96F53' : '000000',
            );

            for (final cat in CodexCategory.values) {
              final items = codex.where((e) => e.category == cat).toList();
              if (items.isEmpty) continue;

              _writeHeadingParagraph(
                builder,
                cat.label,
                styleId: 'Heading2',
                eastAsiaFont: defaultEastAsia,
                halfPt: 28,
                colorHex: opts.preserveRichStyles ? '9C7A5B' : '000000',
              );

              for (final entry in items) {
                final headerText = entry.subtitle.trim().isEmpty
                    ? entry.title
                    : '${entry.title}  —  ${entry.subtitle.trim()}';
                _writeHeadingParagraph(
                  builder,
                  headerText,
                  styleId: 'Heading3',
                  eastAsiaFont: defaultEastAsia,
                  halfPt: 25,
                  colorHex: opts.preserveRichStyles ? '2F2A26' : '000000',
                );

                // Bordered key-value table for structured Codex attributes
                if (entry.attributes.isNotEmpty) {
                  _writeAttributeTable(
                    builder,
                    entry.attributes,
                    eastAsiaFont: defaultEastAsia,
                    halfPt: (baseHalfPt - 2).clamp(18, 32),
                  );
                }

                final richDoc = RichDocument.fromDeltaJson(entry.contentDeltaJson);
                _writeRichDocumentParagraphs(
                  builder,
                  richDoc,
                  opts: opts,
                  defaultEastAsia: defaultEastAsia,
                  defaultHalfPt: baseHalfPt,
                  autoIndent: false,
                );
              }
            }

            _writePageBreak(builder);
          }

          // 3. Manuscript (Volumes & Chapters)
          final chapters = payload.includedChapters;
          final volumeMap = {for (final v in payload.volumes) v.id: v};
          String? lastVolumeId;

          for (var i = 0; i < chapters.length; i++) {
            final ch = chapters[i];
            if (ch.volumeId != null && ch.volumeId != lastVolumeId) {
              final vol = volumeMap[ch.volumeId];
              if (vol != null) {
                if (i > 0) _writePageBreak(builder);
                _writeHeadingParagraph(
                  builder,
                  vol.title,
                  styleId: 'Heading1',
                  eastAsiaFont: defaultEastAsia,
                  halfPt: 34,
                  colorHex: opts.preserveRichStyles ? '9C7A5B' : '000000',
                  center: true,
                );
                if (vol.summary.trim().isNotEmpty) {
                  _writeSimpleParagraph(
                    builder,
                    vol.summary.trim(),
                    eastAsiaFont: defaultEastAsia,
                    halfPt: (baseHalfPt - 2).clamp(18, 28),
                    colorHex: '7A6F66',
                    center: true,
                    spaceAfter: 240,
                  );
                }
              }
              lastVolumeId = ch.volumeId;
            }

            _writeHeadingParagraph(
              builder,
              ch.title,
              styleId: 'Heading2',
              eastAsiaFont: defaultEastAsia,
              halfPt: 30,
              colorHex: opts.preserveRichStyles ? '2F2A26' : '000000',
            );

            final richDoc = RichDocument.fromDeltaJson(ch.contentDeltaJson);
            _writeRichDocumentParagraphs(
              builder,
              richDoc,
              opts: opts,
              defaultEastAsia: defaultEastAsia,
              defaultHalfPt: baseHalfPt,
              autoIndent: true,
            );

            if (i < chapters.length - 1) {
              _writePageBreak(builder);
            }
          }

          // Standard A4 page margins
          builder.element('w:sectPr', nest: () {
            builder.element('w:pgSz', attributes: {
              'w:w': '11906',
              'w:h': '16838',
            });
            builder.element('w:pgMar', attributes: {
              'w:top': '1440',
              'w:right': '1440',
              'w:bottom': '1440',
              'w:left': '1440',
            });
          });
        });
      },
    );

    return builder.buildDocument().toXmlString(pretty: false);
  }

  static void _writeRichDocumentParagraphs(
    XmlBuilder builder,
    RichDocument doc, {
    required ExportOptions opts,
    required String defaultEastAsia,
    required int defaultHalfPt,
    required bool autoIndent,
  }) {
    final paragraphs = splitRichDocumentIntoParagraphs(doc);
    for (final paraRuns in paragraphs) {
      final paraPlain = paraRuns.map((e) => e.text).join();
      if (paraPlain.trim().isEmpty) continue;

      builder.element('w:p', nest: () {
        builder.element('w:pPr', nest: () {
          builder.element('w:spacing', attributes: {
            'w:after': '160',
            'w:line': '360',
            'w:lineRule': 'auto',
          });
          if (autoIndent && !paraPlain.startsWith('　　')) {
            builder.element('w:ind', attributes: {'w:firstLineChars': '200'});
          }
        });

        for (final run in paraRuns) {
          if (run.text.isEmpty) continue;
          final st = run.style;
          final runEastAsia = (opts.preserveRichStyles && st.fontFamilyKey != null)
              ? EditorFontFamily.fromKey(st.fontFamilyKey).docxEastAsiaFont
              : defaultEastAsia;
          final runHalfPt = (opts.preserveRichStyles && st.fontSizePt != null)
              ? ((st.fontSizePt! * 0.78).clamp(9.0, 28.0) * 2).round()
              : defaultHalfPt;

          builder.element('w:r', nest: () {
            builder.element('w:rPr', nest: () {
              builder.element('w:rFonts', attributes: {
                'w:ascii': runEastAsia,
                'w:hAnsi': runEastAsia,
                'w:eastAsia': runEastAsia,
              });
              builder.element('w:sz', attributes: {'w:val': '$runHalfPt'});
              builder.element('w:szCs', attributes: {'w:val': '$runHalfPt'});

              if (st.bold) builder.element('w:b');
              if (st.italic) builder.element('w:i');
              if (st.underline) {
                builder.element('w:u', attributes: {'w:val': 'single'});
              }

              if (opts.preserveRichStyles && st.colorHex != null) {
                builder.element('w:color', attributes: {
                  'w:val': ColorUtils.toOoxmlHex(st.colorHex!),
                });
              } else if (!opts.preserveRichStyles) {
                builder.element('w:color', attributes: {'w:val': '000000'});
              }

              if (opts.preserveRichStyles && st.backgroundHex != null) {
                builder.element('w:shd', attributes: {
                  'w:val': 'clear',
                  'w:color': 'auto',
                  'w:fill': ColorUtils.toOoxmlHex(st.backgroundHex!),
                });
              }
            });

            builder.element(
              'w:t',
              attributes: {'xml:space': 'preserve'},
              nest: () => builder.text(run.text),
            );
          });
        }
      });
    }
  }

  static void _writeAttributeTable(
    XmlBuilder builder,
    List<CodexAttribute> attrs, {
    required String eastAsiaFont,
    required int halfPt,
  }) {
    builder.element('w:tbl', nest: () {
      builder.element('w:tblPr', nest: () {
        builder.element('w:tblW', attributes: {'w:w': '9026', 'w:type': 'dxa'});
        builder.element('w:tblBorders', nest: () {
          for (final side in ['top', 'left', 'bottom', 'right', 'insideH', 'insideV']) {
            builder.element('w:$side', attributes: {
              'w:val': 'single',
              'w:sz': '4',
              'w:space': '0',
              'w:color': 'D8BE9E',
            });
          }
        });
      });

      for (final attr in attrs) {
        builder.element('w:tr', nest: () {
          _writeTableCell(
            builder,
            attr.key,
            widthDxa: '2400',
            eastAsiaFont: eastAsiaFont,
            halfPt: halfPt,
            bold: true,
            fillHex: 'F5ECDF',
          );
          _writeTableCell(
            builder,
            attr.value,
            widthDxa: '6626',
            eastAsiaFont: eastAsiaFont,
            halfPt: halfPt,
            bold: false,
            fillHex: 'FAF6F0',
          );
        });
      }
    });

    // Small spacer after table
    _writeSimpleParagraph(
      builder,
      '',
      eastAsiaFont: eastAsiaFont,
      halfPt: 12,
      spaceAfter: 80,
    );
  }

  static void _writeTableCell(
    XmlBuilder builder,
    String text, {
    required String widthDxa,
    required String eastAsiaFont,
    required int halfPt,
    required bool bold,
    required String fillHex,
  }) {
    builder.element('w:tc', nest: () {
      builder.element('w:tcPr', nest: () {
        builder.element('w:tcW', attributes: {'w:w': widthDxa, 'w:type': 'dxa'});
        builder.element('w:shd', attributes: {
          'w:val': 'clear',
          'w:color': 'auto',
          'w:fill': fillHex,
        });
      });
      builder.element('w:p', nest: () {
        builder.element('w:pPr', nest: () {
          builder.element('w:spacing', attributes: {'w:before': '60', 'w:after': '60'});
        });
        builder.element('w:r', nest: () {
          builder.element('w:rPr', nest: () {
            builder.element('w:rFonts', attributes: {
              'w:ascii': eastAsiaFont,
              'w:hAnsi': eastAsiaFont,
              'w:eastAsia': eastAsiaFont,
            });
            builder.element('w:sz', attributes: {'w:val': '$halfPt'});
            if (bold) builder.element('w:b');
          });
          builder.element(
            'w:t',
            attributes: {'xml:space': 'preserve'},
            nest: () => builder.text(text),
          );
        });
      });
    });
  }

  static void _writeHeadingParagraph(
    XmlBuilder builder,
    String text, {
    required String styleId,
    required String eastAsiaFont,
    required int halfPt,
    String colorHex = '2F2A26',
    bool center = false,
  }) {
    builder.element('w:p', nest: () {
      builder.element('w:pPr', nest: () {
        builder.element('w:pStyle', attributes: {'w:val': styleId});
        builder.element('w:spacing', attributes: {'w:before': '240', 'w:after': '160'});
        if (center) {
          builder.element('w:jc', attributes: {'w:val': 'center'});
        }
      });
      builder.element('w:r', nest: () {
        builder.element('w:rPr', nest: () {
          builder.element('w:rFonts', attributes: {
            'w:ascii': eastAsiaFont,
            'w:hAnsi': eastAsiaFont,
            'w:eastAsia': eastAsiaFont,
          });
          builder.element('w:b');
          builder.element('w:sz', attributes: {'w:val': '$halfPt'});
          builder.element('w:szCs', attributes: {'w:val': '$halfPt'});
          builder.element('w:color', attributes: {'w:val': colorHex});
        });
        builder.element(
          'w:t',
          attributes: {'xml:space': 'preserve'},
          nest: () => builder.text(text),
        );
      });
    });
  }

  static void _writeSimpleParagraph(
    XmlBuilder builder,
    String text, {
    required String eastAsiaFont,
    required int halfPt,
    String colorHex = '2F2A26',
    bool center = false,
    bool indentFirstLine = false,
    int spaceAfter = 140,
  }) {
    builder.element('w:p', nest: () {
      builder.element('w:pPr', nest: () {
        builder.element('w:spacing', attributes: {
          'w:after': '$spaceAfter',
          'w:line': '360',
          'w:lineRule': 'auto',
        });
        if (center) {
          builder.element('w:jc', attributes: {'w:val': 'center'});
        }
        if (indentFirstLine) {
          builder.element('w:ind', attributes: {'w:firstLineChars': '200'});
        }
      });
      builder.element('w:r', nest: () {
        builder.element('w:rPr', nest: () {
          builder.element('w:rFonts', attributes: {
            'w:ascii': eastAsiaFont,
            'w:hAnsi': eastAsiaFont,
            'w:eastAsia': eastAsiaFont,
          });
          builder.element('w:sz', attributes: {'w:val': '$halfPt'});
          builder.element('w:color', attributes: {'w:val': colorHex});
        });
        builder.element(
          'w:t',
          attributes: {'xml:space': 'preserve'},
          nest: () => builder.text(text),
        );
      });
    });
  }

  static void _writePageBreak(XmlBuilder builder) {
    builder.element('w:p', nest: () {
      builder.element('w:r', nest: () {
        builder.element('w:br', attributes: {'w:type': 'page'});
      });
    });
  }

  static String _buildStylesXml(ExportOptions opts) {
    final ea = opts.fontFamily.docxEastAsiaFont;
    return '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:styles xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:docDefaults>
    <w:rPrDefault>
      <w:rPr>
        <w:rFonts w:ascii="$ea" w:hAnsi="$ea" w:eastAsia="$ea"/>
        <w:sz w:val="24"/>
      </w:rPr>
    </w:rPrDefault>
  </w:docDefaults>
  <w:style w:type="paragraph" w:default="1" w:styleId="Normal">
    <w:name w:val="Normal"/>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Title">
    <w:name w:val="Title"/>
    <w:basedOn w:val="Normal"/>
    <w:pPr><w:outlineLvl w:val="0"/></w:pPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading1">
    <w:name w:val="heading 1"/>
    <w:basedOn w:val="Normal"/>
    <w:pPr><w:outlineLvl w:val="0"/></w:pPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading2">
    <w:name w:val="heading 2"/>
    <w:basedOn w:val="Normal"/>
    <w:pPr><w:outlineLvl w:val="1"/></w:pPr>
  </w:style>
  <w:style w:type="paragraph" w:styleId="Heading3">
    <w:name w:val="heading 3"/>
    <w:basedOn w:val="Normal"/>
    <w:pPr><w:outlineLvl w:val="2"/></w:pPr>
  </w:style>
</w:styles>''';
  }

  static const String _contentTypesXml =
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
  <Override PartName="/word/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.styles+xml"/>
</Types>''';

  static const String _rootRelsXml =
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''';

  static const String _docRelsXml =
      '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>
</Relationships>''';
}
