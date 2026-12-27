import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';
import 'package:woodquill/core/theme/wood_tokens.dart';
import 'package:woodquill/core/utils/cjk_word_counter.dart';
import 'package:woodquill/data/local/app_database.dart';
import 'package:woodquill/data/repositories/woodquill_repository.dart';
import 'package:woodquill/domain/export/docx_exporter.dart';
import 'package:woodquill/domain/export/export_models.dart';
import 'package:woodquill/domain/export/pdf_exporter.dart';
import 'package:woodquill/domain/export/txt_exporter.dart';
import 'package:woodquill/domain/models/entities.dart';
import 'package:woodquill/domain/models/rich_text_models.dart';

void main() {
  group('CjkWordCounter', () {
    test('counts Chinese, English words, and punctuation accurately', () {
      const sample = '雨停了，Hello world！';
      // 3 CJK chars + 2 punctuation + 2 English words = 7
      expect(CjkWordCounter.count(sample, includePunctuation: true), 7);
      // 3 CJK chars + 2 English words = 5
      expect(CjkWordCounter.count(sample, includePunctuation: false), 5);
      expect(CjkWordCounter.formatCompact(42300), '4.2万字');
      expect(CjkWordCounter.formatCompact(1860), '1,860字');
    });
  });

  group('WoodQuillRichController', () {
    test('applies span formatting, serializes Quill Delta JSON, and supports Undo/Redo', () {
      final ctrl = WoodQuillRichController(
        initialRuns: const [RichTextRun(text: '街角咖啡馆的风铃轻响了一声。')],
      );

      // Select "风铃轻响" (index 6..10)
      ctrl.selection = const TextSelection(baseOffset: 6, extentOffset: 10);
      ctrl.toggleBold();
      ctrl.setInkColor('#C96F53');
      ctrl.setSelectionFontSize(20.0);

      final jsonStr = ctrl.toDeltaJson();
      final roundtrip = RichDocument.fromDeltaJson(jsonStr);
      expect(roundtrip.plainText, '街角咖啡馆的风铃轻响了一声。');
      expect(roundtrip.runs.length, 3);
      expect(roundtrip.runs[1].text, '风铃轻响');
      expect(roundtrip.runs[1].style.bold, isTrue);
      expect(roundtrip.runs[1].style.colorHex, '#C96F53');
      expect(roundtrip.runs[1].style.fontSizePt, 20.0);

      // Insert paired corner quotes at end
      ctrl.selection = TextSelection.collapsed(offset: ctrl.text.length);
      ctrl.insertPairedQuotes('「', '」');
      expect(ctrl.text.endsWith('「」'), isTrue);
      expect(ctrl.selection.baseOffset, ctrl.text.length - 1);

      // Undo restores previous state cleanly
      expect(ctrl.canUndo, isTrue);
      ctrl.undo();
      expect(ctrl.text, '街角咖啡馆的风铃轻响了一声。');
      expect(ctrl.canRedo, isTrue);
      ctrl.redo();
      expect(ctrl.text.endsWith('「」'), isTrue);
    });

    test('autoFormatChineseParagraphs indents paragraphs while preserving rich styles', () {
      final ctrl = WoodQuillRichController(
        initialRuns: const [
          RichTextRun(text: '第一段'),
          RichTextRun(text: '重点', style: RichRunStyle(bold: true)),
          RichTextRun(text: '\n\n   第二段内容'),
        ],
      );
      ctrl.autoFormatChineseParagraphs();
      expect(ctrl.text, '　　第一段重点\n\n　　第二段内容');
      final boldRun = ctrl.runs.firstWhere((r) => r.text == '重点');
      expect(boldRun.style.bold, isTrue);
    });
  });

  group('CoverLayer PPT JSON persistence', () {
    test('encodes and decodes normalized position, scale, rotation, and zIndex', () {
      const layers = [
        CoverLayer(
          id: 'l2',
          imagePath: '/tmp/b.png',
          normX: 0.7,
          normY: 0.4,
          scale: 1.5,
          rotationRad: 0.35,
          zIndex: 2,
        ),
        CoverLayer(
          id: 'l1',
          imagePath: '/tmp/a.png',
          normX: 0.3,
          normY: 0.6,
          scale: 0.8,
          rotationRad: -0.25,
          zIndex: 0,
        ),
      ];
      final encoded = CoverLayer.encodeList(layers);
      final decoded = CoverLayer.decodeList(encoded);
      expect(decoded.length, 2);
      expect(decoded.first.id, 'l1'); // sorted by zIndex ascending
      expect(decoded.last.scale, 1.5);
      expect(decoded.last.rotationRad, 0.35);
    });
  });

  group('Offline Multi-Format Exporters (TXT / DOCX / PDF)', () {
    final now = DateTime(2026, 12, 27, 10, 0);
    final book = Book(
      id: 'b1',
      title: '海边邮局的信',
      authorName: '林夏',
      synopsis: '一座海滨小城里的慢递邮局故事。',
      totalWordCount: 48,
      createdAt: now,
      updatedAt: now,
    );
    final volumes = [
      Volume(id: 'v1', bookId: 'b1', title: 'Part 1 · 梅雨季', createdAt: now),
    ];
    final chDelta = RichDocument(const [
      RichTextRun(text: '推开木门，'),
      RichTextRun(
        text: '风铃轻响了一声',
        style: RichRunStyle(bold: true, colorHex: '#C96F53', fontSizePt: 18),
      ),
      RichTextRun(text: '。\n\n窗外雨丝细密。'),
    ]);
    final chapters = [
      Chapter(
        id: 'c1',
        bookId: 'b1',
        volumeId: 'v1',
        title: '第一章 · 雨停之后',
        contentDeltaJson: chDelta.toDeltaJson(),
        plainText: chDelta.plainText,
        wordCount: 22,
        createdAt: now,
        updatedAt: now,
      ),
    ];
    final codex = [
      CodexEntry(
        id: 'e1',
        bookId: 'b1',
        category: CodexCategory.character,
        title: '林夏',
        subtitle: '独立插画师',
        attributes: const [
          CodexAttribute(key: '年龄', value: '23岁'),
          CodexAttribute(key: '性格', value: '慢热温柔'),
        ],
        plainText: '随身带一本奶油纸速写本。',
        contentDeltaJson: RichDocument.fromPlainText('随身带一本奶油纸速写本。').toDeltaJson(),
        updatedAt: now,
      ),
    ];

    test('TXT exporter outputs structured story bible and indented prose', () {
      final payload = BookExportPayload(
        book: book,
        volumes: volumes,
        chapters: chapters,
        codexEntries: codex,
        options: const ExportOptions(format: ExportFormat.txt),
      );
      final text = TxtBookExporter.exportString(payload);
      expect(text, contains('《海边邮局的信》'));
      expect(text, contains('年龄：23岁'));
      expect(text, contains('Part 1 · 梅雨季'));
      expect(text, contains('　　推开木门，风铃轻响了一声。'));
    });

    test('DOCX exporter builds valid ECMA-376 OpenXML archive preserving bold, ink color, and Codex tables', () {
      final payload = BookExportPayload(
        book: book,
        volumes: volumes,
        chapters: chapters,
        codexEntries: codex,
        options: const ExportOptions(
          format: ExportFormat.docx,
          preserveRichStyles: true,
          fontFamily: EditorFontFamily.serif,
        ),
      );
      final bytes = DocxOoxmlExporter.exportBytes(payload);
      final archive = ZipDecoder().decodeBytes(bytes);
      final names = archive.map((f) => f.name).toSet();
      expect(names, contains('[Content_Types].xml'));
      expect(names, contains('word/document.xml'));
      expect(names, contains('word/styles.xml'));

      final docXml = utf8.decode(
        archive.firstWhere((f) => f.name == 'word/document.xml').content as List<int>,
      );
      expect(docXml, contains('海边邮局的信'));
      expect(docXml, contains('<w:b/>'));
      expect(docXml, contains('w:val="C96F53"'));
      expect(docXml, contains('<w:tbl>'));
      expect(docXml, contains('23岁'));

      // Clean submission mode strips custom ink color to 000000
      final cleanPayload = BookExportPayload(
        book: book,
        volumes: volumes,
        chapters: chapters,
        codexEntries: codex,
        options: const ExportOptions(
          format: ExportFormat.docx,
          preserveRichStyles: false,
        ),
      );
      final cleanBytes = DocxOoxmlExporter.exportBytes(cleanPayload);
      final cleanArchive = ZipDecoder().decodeBytes(cleanBytes);
      final cleanDocXml = utf8.decode(
        cleanArchive.firstWhere((f) => f.name == 'word/document.xml').content as List<int>,
      );
      expect(cleanDocXml.contains('C96F53'), isFalse);
    });

    test('PDF exporter embeds real Chinese TrueType fonts and generates valid PDF document', () async {
      final regBytes = await File('assets/fonts/LXGWWenKaiLite-Regular.ttf').readAsBytes();
      final boldBytes = await File('assets/fonts/LXGWWenKaiLite-Medium.ttf').readAsBytes();

      final payload = BookExportPayload(
        book: book,
        volumes: volumes,
        chapters: chapters,
        codexEntries: codex,
        options: const ExportOptions(
          format: ExportFormat.pdf,
          pdfWarmPaperBg: true,
        ),
      );

      final pdfBytes = await PdfBookExporter.exportBytes(
        payload,
        regularFontBytes: ByteData.sublistView(regBytes),
        boldFontBytes: ByteData.sublistView(boldBytes),
      );

      expect(pdfBytes.length, greaterThan(5000));
      expect(utf8.decode(pdfBytes.sublist(0, 5)), '%PDF-');
    });
  });

  group('SQLite WoodQuillRepository Integration', () {
    setUpAll(() {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    });

    test('persists books, chapters, codex, snapshots, word counts, and global search', () async {
      final tempDir = await Directory.systemTemp.createTemp('woodquill_db_test_');
      final dbPath = '${tempDir.path}/test.db';
      await AppDatabase.instance.configureForTest(dbPath);
      final repo = WoodQuillRepository(database: AppDatabase.instance);

      final book = await repo.createBook(
        title: '星期天的旧唱片',
        authorName: '测试作者',
        coverColorHex: '#DFD3C3',
      );
      final chapters = await repo.getChapters(book.id);
      expect(chapters.length, 1);

      await repo.saveChapterContent(
        chapterId: chapters.first.id,
        bookId: book.id,
        title: '第一章 · 唱片机',
        contentDeltaJson: RichDocument.fromPlainText('午后阳光洒在旧唱片上。').toDeltaJson(),
        plainText: '午后阳光洒在旧唱片上。',
      );

      final refreshedBook = await repo.getBookById(book.id);
      expect(refreshedBook!.totalWordCount, 11);

      await repo.createCodexEntry(
        bookId: book.id,
        category: CodexCategory.item,
        title: '黑胶唱片',
        attributes: const [CodexAttribute(key: '年代', value: '1998年')],
        plainText: '藏着一段神秘录音。',
      );

      final hits = await repo.globalSearch('唱片');
      expect(hits.length, 2); // 1 chapter + 1 codex

      await repo.createSnapshot(
        chapterId: chapters.first.id,
        contentDeltaJson: RichDocument.fromPlainText('快照内容').toDeltaJson(),
        plainText: '快照内容',
        wordCount: 4,
        triggerType: 'manual',
      );
      final snaps = await repo.getSnapshots(chapters.first.id);
      expect(snaps.length, 1);

      await AppDatabase.instance.close();
      await tempDir.delete(recursive: true);
    });
  });
}
