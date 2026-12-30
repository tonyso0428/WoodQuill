import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_common_ffi.dart';
import 'package:woodquill/core/theme/wood_tokens.dart';
import 'package:woodquill/core/utils/cjk_word_counter.dart';
import 'package:woodquill/core/utils/color_utils.dart';
import 'package:woodquill/core/utils/dominant_color_extractor.dart';
import 'package:woodquill/data/local/app_database.dart';
import 'package:woodquill/data/repositories/woodquill_repository.dart';
import 'package:woodquill/domain/diff/text_diff_engine.dart';
import 'package:woodquill/domain/export/docx_exporter.dart';
import 'package:woodquill/domain/export/export_models.dart';
import 'package:woodquill/domain/export/pdf_exporter.dart';
import 'package:woodquill/domain/export/txt_exporter.dart';
import 'package:woodquill/domain/import/chapter_splitter_service.dart';
import 'package:woodquill/domain/models/entities.dart';
import 'package:woodquill/domain/models/paragraph_block.dart';
import 'package:woodquill/domain/models/rich_text_models.dart';
import 'package:woodquill/features/bookshelf/widgets/book_3d_widget.dart';
import 'package:woodquill/services/app_preferences.dart';
import 'package:woodquill/services/app_update_service.dart';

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

      // Batch import auto-split chapters & book-scoped search
      final importedBook = await repo.createBookWithImportedChapters(
        title: '长篇测试小说',
        chapters: const [
          (title: '第一章 雨夜', content: '风声穿过长街。'),
          (title: '第二章 晴天', content: '咖啡馆门前放着黑胶唱片。'),
        ],
      );
      final importedChs = await repo.getChapters(importedBook.id);
      expect(importedChs.length, 2);
      final scopedHits = await repo.globalSearch('唱片', bookId: importedBook.id);
      expect(scopedHits.length, 1);
      expect(scopedHits.first.bookId, importedBook.id);

      await AppDatabase.instance.close();
      await tempDir.delete(recursive: true);
    });
  });

  group('ChapterSplitterService (Auto Chapter Splitting)', () {
    test('detects Chinese chapter headings with preface accurately', () {
      const longNovel = '''
这是写在最前面的简短引文。

第一章 雨停之后
街角的木门轻轻推开，风铃作响。

第二章 旧信封
柜台后面摆着一排泛黄的信封。

尾声
海风吹过邮局的窗台。
''';
      final drafts = ChapterSplitterService.split(
        longNovel,
        mode: SplitMode.smartHeading,
      );
      expect(drafts.length, 4);
      expect(drafts[0].title, '楔子 / 前言');
      expect(drafts[1].title, '第一章 雨停之后');
      expect(drafts[2].title, '第二章 旧信封');
      expect(drafts[3].title, '尾声');
      expect(drafts[1].content, contains('风铃作响'));
    });

    test('splits by fixed word count on paragraph boundaries and by custom delimiter', () {
      final para = List.filled(40, '窗外下着细密的春雨。').join();
      final longPlain = '$para\n\n$para\n\n$para';
      final byWords = ChapterSplitterService.split(
        longPlain,
        mode: SplitMode.fixedWordCount,
        wordsPerChapter: 500,
      );
      expect(byWords.length, 3);
      expect(byWords.first.title, '第1章');

      const delimited = '第一段标题\n内容A\n###\n第二段标题\n内容B';
      final byDelim = ChapterSplitterService.split(
        delimited,
        mode: SplitMode.customDelimiter,
        customDelimiter: '###',
      );
      expect(byDelim.length, 2);
      expect(byDelim[0].title, '第一段标题');
      expect(byDelim[1].content, '内容B');
    });

    test('extracts text from generated DOCX archive and splits chapters cleanly', () {
      final now = DateTime(2026, 12, 28);
      final book = Book(id: 'x', title: '长文', createdAt: now, updatedAt: now);
      final payload = BookExportPayload(
        book: book,
        volumes: const [],
        chapters: [
          Chapter(
            id: 'c1',
            bookId: 'x',
            title: '第一章 初遇',
            contentDeltaJson: RichDocument.fromPlainText('海风轻轻吹过。').toDeltaJson(),
            plainText: '海风轻轻吹过。',
            createdAt: now,
            updatedAt: now,
          ),
          Chapter(
            id: 'c2',
            bookId: 'x',
            title: '第二章 告别',
            contentDeltaJson: RichDocument.fromPlainText('电车缓缓驶离站台。').toDeltaJson(),
            plainText: '电车缓缓驶离站台。',
            createdAt: now,
            updatedAt: now,
          ),
        ],
        codexEntries: const [],
        options: const ExportOptions(
          format: ExportFormat.docx,
          includeCoverAndSynopsis: false,
          includeCodex: false,
        ),
      );
      final docxBytes = DocxOoxmlExporter.exportBytes(payload);
      final extracted =
          ChapterSplitterService.extractPlainTextFromFileBytes(docxBytes, 'novel.docx');
      final splitDrafts = ChapterSplitterService.split(extracted);
      expect(splitDrafts.length, 2);
      expect(splitDrafts[0].title, '第一章 初遇');
      expect(splitDrafts[1].title, '第二章 告别');
    });
  });

  group('v1.2 Craft Features (Paragraph Reorder, Diff, Clipbox, Versions)', () {
    test('ParagraphBlockConverter losslessly reorders rich-text paragraphs', () {
      final doc = RichDocument(const [
        RichTextRun(text: '第一段开场。\n\n'),
        RichTextRun(
          text: '第二段重点',
          style: RichRunStyle(bold: true, colorHex: '#C96F53', fontSizePt: 18),
        ),
        RichTextRun(text: '描写。\n\n第三段对话。'),
      ]);

      final blocks = ParagraphBlockConverter.slice(doc);
      expect(blocks.length, 3);

      // Drag paragraph 2 (index 1) below paragraph 3 (index 2)
      final moved = blocks.removeAt(1);
      blocks.insert(2, moved);

      final reassembled = ParagraphBlockConverter.reassemble(blocks);
      expect(reassembled.plainText, '第一段开场。\n\n第三段对话。\n\n第二段重点描写。');
      final styledRun = reassembled.runs.firstWhere((r) => r.text == '第二段重点');
      expect(styledRun.style.bold, isTrue);
      expect(styledRun.style.colorHex, '#C96F53');
      expect(styledRun.style.fontSizePt, 18);
    });

    test('TextDiffEngine computes paragraph and inline character diffs accurately', () {
      const v1 = '雨停了。\n\n她推开旧木门走了进去。\n\n旧段落。';
      const v2 = '雨停了。\n\n她轻轻推开咖啡馆木门走了进去。\n\n全新的结尾。';

      final diff = TextDiffEngine.compare(v1, v2);
      expect(diff.blocks.length, 3);
      expect(diff.blocks[0].kind, ParagraphDiffKind.equal);
      expect(diff.blocks[1].kind, ParagraphDiffKind.modified);
      expect(diff.addedChars, greaterThan(0));
      expect(diff.removedChars, greaterThan(0));
      expect(
        diff.blocks[1].segments.any(
          (s) => s.kind == DiffSegmentKind.added && s.text.contains('轻轻'),
        ),
        isTrue,
      );
    });

    test('Clipbox & Parallel ChapterVersions persist and sync active main draft cleanly', () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final tempDir = await Directory.systemTemp.createTemp('woodquill_v2_test_');
      await AppDatabase.instance.configureForTest('${tempDir.path}/v2.db');
      final repo = WoodQuillRepository(database: AppDatabase.instance);

      final book = await repo.createBook(title: '平行分支测试');
      final ch = (await repo.getChapters(book.id)).first;

      // Clipbox: chapter-scoped + book-wide
      final clip1 = await repo.createClipboxItem(
        bookId: book.id,
        chapterId: ch.id,
        contentDeltaJson: RichDocument.fromPlainText('备用好句一').toDeltaJson(),
        plainText: '备用好句一',
      );
      await repo.createClipboxItem(
        bookId: book.id,
        chapterId: null,
        contentDeltaJson: RichDocument.fromPlainText('全书通用伏笔').toDeltaJson(),
        plainText: '全书通用伏笔',
      );
      expect((await repo.getClipboxItems(book.id, chapterId: ch.id)).length, 1);
      expect((await repo.getClipboxItems(book.id)).length, 2);

      await repo.updateClipboxItem(clip1.copyWith(plainText: '修改后的好句'));
      expect(
        (await repo.getClipboxItems(book.id, chapterId: ch.id)).first.plainText,
        '修改后的好句',
      );

      // Parallel Versions: ensure main -> fork branch -> edit branch without changing main -> promote branch
      final initialVersions = await repo.ensureChapterVersions(ch);
      expect(initialVersions.length, 1);
      expect(initialVersions.first.isActive, isTrue);

      await repo.saveChapterVersionContent(
        versionId: initialVersions.first.id,
        chapterId: ch.id,
        bookId: book.id,
        chapterTitle: ch.title,
        contentDeltaJson: RichDocument.fromPlainText('主稿内容').toDeltaJson(),
        plainText: '主稿内容',
        isActiveVersion: true,
      );

      final branchB = await repo.createChapterVersion(
        chapterId: ch.id,
        name: '结局 B',
        contentDeltaJson: RichDocument.fromPlainText('主稿内容').toDeltaJson(),
        plainText: '主稿内容',
      );
      await repo.saveChapterVersionContent(
        versionId: branchB.id,
        chapterId: ch.id,
        bookId: book.id,
        chapterTitle: ch.title,
        contentDeltaJson: RichDocument.fromPlainText('完全不同的分支剧情内容测试').toDeltaJson(),
        plainText: '完全不同的分支剧情内容测试',
        isActiveVersion: false,
      );

      // Main chapter word count stays at 4 ("主稿内容") until branch B is promoted
      expect((await repo.getBookById(book.id))!.totalWordCount, 4);

      // Promote branch B to Main
      await repo.setActiveChapterVersion(
        bookId: book.id,
        chapterId: ch.id,
        versionId: branchB.id,
      );
      expect((await repo.getBookById(book.id))!.totalWordCount, 13);

      // Delete old branch A safely
      final deleted = await repo.deleteChapterVersion(
        bookId: book.id,
        chapterId: ch.id,
        versionId: initialVersions.first.id,
      );
      expect(deleted, isTrue);
      expect((await repo.getChapterVersions(ch.id)).length, 1);

      await AppDatabase.instance.close();
      await tempDir.delete(recursive: true);
    });
  });

  group('v1.3 Features (3-View Bookshelf, Chapter Merge, Character Graph, Lore Tree)', () {
    test('BookshelfViewMode parses keys and Book3DWidget scales spine thickness by word count', () {
      expect(BookshelfViewMode.fromKey('list'), BookshelfViewMode.list);
      expect(BookshelfViewMode.fromKey('grid'), BookshelfViewMode.grid);
      expect(BookshelfViewMode.fromKey('shelf3d'), BookshelfViewMode.shelf3d);
      expect(BookshelfViewMode.fromKey('unknown'), BookshelfViewMode.list);

      final thin = Book3DWidget.spineDepthForWordCount(1200);
      final mid = Book3DWidget.spineDepthForWordCount(25000);
      final thick = Book3DWidget.spineDepthForWordCount(150000);
      expect(thin, lessThan(mid));
      expect(mid, lessThan(thick));
      expect(thick, lessThanOrEqualTo(40.0));
    });

    test('mergeChapters losslessly merges rich text, trashes sources, and updates book word count', () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final tempDir = await Directory.systemTemp.createTemp('woodquill_v3_merge_');
      await AppDatabase.instance.configureForTest('${tempDir.path}/v3.db');
      final repo = WoodQuillRepository(database: AppDatabase.instance);

      final book = await repo.createBook(title: '合章测试');
      final ch1 = (await repo.getChapters(book.id)).first;
      final doc1 = RichDocument(const [
        RichTextRun(text: '第一章开场，'),
        RichTextRun(
          text: '重点伏笔',
          style: RichRunStyle(bold: true, colorHex: '#C96F53'),
        ),
        RichTextRun(text: '。'),
      ]);
      await repo.saveChapterContent(
        chapterId: ch1.id,
        bookId: book.id,
        title: '第一章 雨夜',
        contentDeltaJson: doc1.toDeltaJson(),
        plainText: doc1.plainText,
      );

      final ch2 = await repo.createChapter(
        bookId: book.id,
        title: '第二章 黎明',
        initialDeltaJson: RichDocument.fromPlainText('天亮了，雾气散去。').toDeltaJson(),
        initialPlainText: '天亮了，雾气散去。',
      );
      final freshCh1 = (await repo.getChapterById(ch1.id))!;

      final merged = await repo.mergeChapters(
        bookId: book.id,
        orderedChapters: [freshCh1, ch2],
        mergedTitle: '第一章 · 雨夜至黎明',
        includeSubHeadings: true,
        moveOriginalsToTrash: true,
      );

      final activeChapters = await repo.getChapters(book.id);
      final trashedChapters = await repo.getChapters(book.id, deleted: true);
      expect(activeChapters.length, 1);
      expect(trashedChapters.length, 2);
      expect(merged.title, '第一章 · 雨夜至黎明');
      expect(merged.plainText, contains('第一章 雨夜'));
      expect(merged.plainText, contains('重点伏笔'));
      expect(merged.plainText, contains('天亮了，雾气散去。'));

      // Rich style preserved losslessly
      final parsedMerged = RichDocument.fromDeltaJson(merged.contentDeltaJson);
      final styledRun = parsedMerged.runs.firstWhere((r) => r.text == '重点伏笔');
      expect(styledRun.style.bold, isTrue);
      expect(styledRun.style.colorHex, '#C96F53');

      final refreshedBook = await repo.getBookById(book.id);
      expect(refreshedBook!.totalWordCount, merged.wordCount);

      await AppDatabase.instance.close();
      await tempDir.delete(recursive: true);
    });

    test('CharacterRelation CRUD, graph coordinates, and Lore Tree parent hierarchy + cycle guard', () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final tempDir = await Directory.systemTemp.createTemp('woodquill_v3_graph_');
      await AppDatabase.instance.configureForTest('${tempDir.path}/v3g.db');
      final repo = WoodQuillRepository(database: AppDatabase.instance);

      final book = await repo.createBook(title: '人物与设定树测试');
      final charA = await repo.createCodexEntry(
        bookId: book.id,
        category: CodexCategory.character,
        title: '林夏',
      );
      final charB = await repo.createCodexEntry(
        bookId: book.id,
        category: CodexCategory.character,
        title: '陆沉',
      );

      // Character Relations CRUD & graph coords
      final rel = await repo.createCharacterRelation(
        bookId: book.id,
        sourceEntryId: charA.id,
        targetEntryId: charB.id,
        label: '旧友',
        colorHex: '#C96F53',
        isBidirectional: true,
      );
      expect((await repo.getCharacterRelations(book.id)).length, 1);
      expect((await repo.getRelationsForEntry(charB.id)).first.label, '旧友');

      await repo.updateCharacterRelation(rel.copyWith(label: '搭档'));
      expect((await repo.getCharacterRelations(book.id)).first.label, '搭档');

      await repo.updateCodexGraphPosition(charA.id, 420.5, 510.0);
      final freshA = await repo.getCodexEntryById(charA.id);
      expect(freshA!.graphX, 420.5);
      expect(freshA.graphY, 510.0);

      await repo.deleteCharacterRelation(rel.id);
      expect((await repo.getCharacterRelations(book.id)), isEmpty);

      // Lore Tree hierarchy (Company -> Dept -> Team) & cycle guard
      final ceo = await repo.createCodexEntry(
        bookId: book.id,
        category: CodexCategory.world,
        title: '总公司',
      );
      final dept = await repo.createCodexEntry(
        bookId: book.id,
        category: CodexCategory.world,
        title: '研发部',
        parentId: ceo.id,
      );
      final team = await repo.createCodexEntry(
        bookId: book.id,
        category: CodexCategory.world,
        title: '核心组',
        parentId: dept.id,
      );

      final all = await repo.getCodexEntries(book.id);
      // Setting ceo's parent to team would form a cycle -> must be rejected!
      expect(repo.wouldCreateCodexCycle(all, ceo.id, team.id), isTrue);
      expect(repo.wouldCreateCodexCycle(all, ceo.id, ceo.id), isTrue);
      expect(repo.wouldCreateCodexCycle(all, team.id, ceo.id), isFalse);

      final cyclicUpdate = await repo.updateCodexParent(
        bookId: book.id,
        entryId: ceo.id,
        newParentId: team.id,
      );
      expect(cyclicUpdate, isFalse);

      final validReparent = await repo.updateCodexParent(
        bookId: book.id,
        entryId: team.id,
        newParentId: ceo.id,
      );
      expect(validReparent, isTrue);
      expect((await repo.getCodexEntryById(team.id))!.parentId, ceo.id);

      await AppDatabase.instance.close();
      await tempDir.delete(recursive: true);
    });
  });

  group('v1.4 Features (Dominant Color Spine/Back, Multi-File Batch Import & Natural Sort)', () {
    test('DominantColorExtractor detects dark/black cover tone and Book cascades spine/back colors properly', () {
      // Simulate a 10x10 mostly-black cover image with a small bright accent
      final rgba = Uint8List(10 * 10 * 4);
      for (var i = 0; i < 100; i++) {
        final isAccent = i >= 90;
        rgba[i * 4] = isAccent ? 220 : 18;
        rgba[i * 4 + 1] = isAccent ? 180 : 20;
        rgba[i * 4 + 2] = isAccent ? 160 : 24;
        rgba[i * 4 + 3] = 255;
      }
      final dominant = DominantColorExtractor.extractDominantColorFromRgba(rgba, 10, 10);
      expect(dominant, isNotNull);
      final hex = ColorUtils.toHex(dominant!);
      expect(dominant.computeLuminance(), lessThan(0.1));

      final now = DateTime(2026, 12, 28);
      final autoBook = Book(
        id: 'b_dom',
        title: '暗夜行者',
        coverColorHex: '#94A8BA',
        coverDominantColorHex: hex,
        createdAt: now,
        updatedAt: now,
      );
      // Spine & back follow cover dominant dark color automatically
      expect(autoBook.effectiveSpineColorHex, hex);
      expect(autoBook.effectiveBackCoverColorHex, hex);

      // Explicit custom spine/back override takes precedence
      final customBook = autoBook.copyWith(
        spineColorHex: '#C96F53',
        backCoverColorHex: '#2F2A26',
      );
      expect(customBook.effectiveSpineColorHex, '#C96F53');
      expect(customBook.effectiveBackCoverColorHex, '#2F2A26');
    });

    test('SQLite v4 persists dominant, spine, and back cover customization fields', () async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      final tempDir = await Directory.systemTemp.createTemp('woodquill_v4_test_');
      await AppDatabase.instance.configureForTest('${tempDir.path}/v4.db');
      final repo = WoodQuillRepository(database: AppDatabase.instance);

      final book = await repo.createBook(title: '黑夜咖啡馆');
      await repo.updateBook(
        book.copyWith(
          coverDominantColorHex: '#15171A',
          spineColorHex: '#222222',
          spineImagePath: '/tmp/spine.png',
          backCoverColorHex: '#1B1D20',
          backCoverImagePath: '/tmp/back.png',
        ),
      );

      final loaded = await repo.getBookById(book.id);
      expect(loaded!.coverDominantColorHex, '#15171A');
      expect(loaded.spineColorHex, '#222222');
      expect(loaded.spineImagePath, '/tmp/spine.png');
      expect(loaded.backCoverColorHex, '#1B1D20');
      expect(loaded.backCoverImagePath, '/tmp/back.png');

      await AppDatabase.instance.close();
      await tempDir.delete(recursive: true);
    });

    test('ChapterSplitterService naturally sorts Chinese/Arabic multi-file uploads and builds chapters', () {
      final rawFiles = [
        const ImportedSourceFile(
          id: '1',
          fileName: '第十章 终局.txt',
          baseName: '第十章 终局',
          content: '第十章正文内容。',
          wordCount: 8,
        ),
        const ImportedSourceFile(
          id: '2',
          fileName: '第二章 邮局.txt',
          baseName: '第二章 邮局',
          content: '第二章正文内容。',
          wordCount: 8,
        ),
        const ImportedSourceFile(
          id: '3',
          fileName: '序章.txt',
          baseName: '序章',
          content: '故事的序幕。',
          wordCount: 6,
        ),
        const ImportedSourceFile(
          id: '4',
          fileName: '第一章 雨夜.txt',
          baseName: '第一章 雨夜',
          content: '第一章正文内容。',
          wordCount: 8,
        ),
        const ImportedSourceFile(
          id: '5',
          fileName: '尾声.txt',
          baseName: '尾声',
          content: '故事的尾声。',
          wordCount: 6,
        ),
      ];

      final sorted = ChapterSplitterService.sortFilesNaturally(rawFiles);
      expect(
        sorted.map((f) => f.baseName).toList(),
        ['序章', '第一章 雨夜', '第二章 邮局', '第十章 终局', '尾声'],
      );

      // Arabic numeric multi-file sort (2.txt before 10.txt) + auto numbering
      final numericFiles = [
        const ImportedSourceFile(
          id: 'a',
          fileName: '10_清晨.txt',
          baseName: '10_清晨',
          content: '第十节内容。',
          wordCount: 6,
        ),
        const ImportedSourceFile(
          id: 'b',
          fileName: '2_午后.txt',
          baseName: '2_午后',
          content: '第二节内容。',
          wordCount: 6,
        ),
        const ImportedSourceFile(
          id: 'c',
          fileName: '1_初见.txt',
          baseName: '1_初见',
          content: '第一节内容。',
          wordCount: 6,
        ),
      ];
      final sortedNumeric = ChapterSplitterService.sortFilesNaturally(numericFiles);
      expect(sortedNumeric.map((f) => f.baseName).toList(), ['1_初见', '2_午后', '10_清晨']);

      final onePerFile = ChapterSplitterService.buildDraftsFromFiles(
        sortedNumeric,
        multiMode: MultiFileImportMode.oneFilePerChapter,
        autoNumberChapters: true,
      );
      expect(onePerFile.length, 3);
      expect(onePerFile[0].title, '第1章 1_初见');
      expect(onePerFile[1].title, '第2章 2_午后');
      expect(onePerFile[2].title, '第3章 10_清晨');

      // Merge-and-auto-split mode splits multi-chapter content across multiple files
      final mergedSplit = ChapterSplitterService.buildDraftsFromFiles(
        [
          const ImportedSourceFile(
            id: 'm1',
            fileName: 'part1.txt',
            baseName: 'part1',
            content: '第一章 A\n正文A\n\n第二章 B\n正文B',
            wordCount: 16,
          ),
          const ImportedSourceFile(
            id: 'm2',
            fileName: 'part2.txt',
            baseName: 'part2',
            content: '第三章 C\n正文C',
            wordCount: 8,
          ),
        ],
        multiMode: MultiFileImportMode.mergeAndAutoSplit,
      );
      expect(mergedSplit.length, 3);
      expect(mergedSplit[2].title, '第三章 C');
    });
  });

  group('v1.5 Features (Edge-Weighted Cover Color & In-App OTA Updater)', () {
    test('DominantColorExtractor prioritizes black outer cover jacket over colorful center artwork', () {
      // 20x20 cover: outer border is deep black (#101114), inner 12x12 is bright pastel cream (#F0DFC8)
      const w = 20;
      const h = 20;
      final rgba = Uint8List(w * h * 4);
      for (var y = 0; y < h; y++) {
        for (var x = 0; x < w; x++) {
          final isCenter = x >= 4 && x < 16 && y >= 4 && y < 16;
          final idx = (y * w + x) * 4;
          rgba[idx] = isCenter ? 240 : 16;
          rgba[idx + 1] = isCenter ? 223 : 17;
          rgba[idx + 2] = isCenter ? 200 : 20;
          rgba[idx + 3] = 255;
        }
      }
      final dominant = DominantColorExtractor.extractDominantColorFromRgba(rgba, w, h);
      expect(dominant, isNotNull);
      // Must pick the dark jacket border so the 3D spine matches seamlessly
      expect(dominant!.computeLuminance(), lessThan(0.08));
    });

    test('AppUpdateService compares semantic versions and split-per-abi build codes accurately', () {
      expect(
        AppUpdateService.isNewerVersion(
          localVersionName: '1.4.0',
          localVersionCode: 2005,
          remoteVersionName: '1.5.0',
          remoteBuildNumber: 6,
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isNewerVersion(
          localVersionName: '1.5.0',
          localVersionCode: 2006,
          remoteVersionName: '1.5.0',
          remoteBuildNumber: 6,
        ),
        isFalse,
      );
      expect(
        AppUpdateService.isNewerVersion(
          localVersionName: '1.5.0',
          localVersionCode: 2006,
          remoteVersionName: '1.5.0',
          remoteBuildNumber: 7,
        ),
        isTrue,
      );
      expect(
        AppUpdateService.isNewerVersion(
          localVersionName: '1.6.0',
          localVersionCode: 2008,
          remoteVersionName: '1.5.0',
          remoteBuildNumber: 6,
        ),
        isFalse,
      );

      final manifest = AppReleaseManifest.fromJson({
        'versionName': '1.5.0',
        'buildNumber': 6,
        'releaseDate': '2026-12-28',
        'changelog': ['测试更新条目'],
        'apks': {
          'arm64-v8a': {
            'fileName': 'WoodQuill-v1.5.0-arm64-v8a.apk',
            'sizeBytes': 55000000,
            'sha256': 'abc123',
            'urls': ['https://example.com/a.apk', 'https://mirror.example.com/a.apk'],
          },
        },
      });
      final asset = manifest.pickAssetForAbis(const ['arm64-v8a', 'armeabi-v7a']);
      expect(asset, isNotNull);
      expect(asset!.urls.length, 2);
      expect(asset.sha256, 'abc123');
    });

    testWidgets('WoodQuillRichController highlights active and secondary search matches without mutating text or selection', (tester) async {
      final ctrl = WoodQuillRichController(
        initialRuns: const [RichTextRun(text: '今天晚上很安静，明天晚上也会下雨。')],
      );
      ctrl.selection = const TextSelection.collapsed(offset: 0);
      // Matches for "晚上" at offsets 2 and 10; active index = 1 (second match)
      ctrl.setSearchHighlights(const [2, 10], 2, 1);

      late TextSpan built;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) {
              built = ctrl.buildTextSpan(
                context: context,
                style: const TextStyle(fontSize: 16),
                withComposing: false,
              );
              return const SizedBox.shrink();
            },
          ),
        ),
      );

      expect(ctrl.text, '今天晚上很安静，明天晚上也会下雨。');
      expect(ctrl.selection, const TextSelection.collapsed(offset: 0));
      final spans = built.children!.cast<TextSpan>();
      final matchSpans = spans.where((s) => s.text == '晚上').toList();
      expect(matchSpans.length, 2);
      // First match uses soft amber tint, second (active) uses vivid terracotta + white text
      expect(matchSpans[0].style?.backgroundColor, isNotNull);
      expect(matchSpans[1].style?.backgroundColor, const Color(0xFFC96F53));
      expect(matchSpans[1].style?.color, Colors.white);

      ctrl.clearSearchHighlights();
      expect(ctrl.text, '今天晚上很安静，明天晚上也会下雨。');
      ctrl.dispose();
    });
  });
}

