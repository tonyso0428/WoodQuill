import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import '../../core/utils/cjk_word_counter.dart';
import '../../domain/models/entities.dart';
import '../../domain/models/rich_text_models.dart';
import '../local/app_database.dart';

class WoodQuillRepository {
  WoodQuillRepository({AppDatabase? database})
      : _appDb = database ?? AppDatabase.instance;

  final AppDatabase _appDb;
  final _uuid = const Uuid();

  Future<Database> get _db => _appDb.database;

  // ---------------------------------------------------------------------------
  // Books
  // ---------------------------------------------------------------------------

  Future<List<Book>> getBooks({bool archived = false}) async {
    final db = await _db;
    final rows = await db.query(
      'books',
      where: 'is_archived = ?',
      whereArgs: [archived ? 1 : 0],
      orderBy: 'sort_order ASC, updated_at DESC',
    );
    return rows.map(Book.fromDbMap).toList();
  }

  Future<Book?> getBookById(String bookId) async {
    final db = await _db;
    final rows = await db.query(
      'books',
      where: 'id = ?',
      whereArgs: [bookId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Book.fromDbMap(rows.first);
  }

  Future<Book> createBook({
    required String title,
    String authorName = '',
    String synopsis = '',
    SerialStatus serialStatus = SerialStatus.ongoing,
    String coverColorHex = '#94A8BA',
    String coverTitleColorHex = '#FAF6F0',
  }) async {
    final now = DateTime.now();
    final book = Book(
      id: _uuid.v4(),
      title: title.trim().isEmpty ? '未命名故事' : title.trim(),
      authorName: authorName.trim(),
      synopsis: synopsis.trim(),
      serialStatus: serialStatus,
      coverColorHex: coverColorHex,
      coverTitleColorHex: coverTitleColorHex,
      createdAt: now,
      updatedAt: now,
    );
    final db = await _db;
    await db.insert('books', book.toDbMap());

    // Create a welcoming first chapter automatically so the author can write immediately
    await createChapter(
      bookId: book.id,
      title: '第一章',
    );
    return book;
  }

  Future<void> updateBook(Book book) async {
    final db = await _db;
    final updated = book.copyWith(updatedAt: DateTime.now());
    await db.update(
      'books',
      updated.toDbMap(),
      where: 'id = ?',
      whereArgs: [book.id],
    );
  }

  Future<void> setBookArchived(String bookId, bool archived) async {
    final db = await _db;
    await db.update(
      'books',
      {
        'is_archived': archived ? 1 : 0,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [bookId],
    );
  }

  Future<void> deleteBookPermanently(String bookId) async {
    final db = await _db;
    await db.delete('books', where: 'id = ?', whereArgs: [bookId]);
  }

  // ---------------------------------------------------------------------------
  // Volumes
  // ---------------------------------------------------------------------------

  Future<List<Volume>> getVolumes(String bookId) async {
    final db = await _db;
    final rows = await db.query(
      'volumes',
      where: 'book_id = ?',
      whereArgs: [bookId],
      orderBy: 'sort_order ASC, created_at ASC',
    );
    return rows.map(Volume.fromDbMap).toList();
  }

  Future<Volume> createVolume({
    required String bookId,
    required String title,
    String summary = '',
  }) async {
    final db = await _db;
    final countRow = await db.rawQuery(
      'SELECT COUNT(*) as c FROM volumes WHERE book_id = ?',
      [bookId],
    );
    final nextOrder = (countRow.first['c'] as num?)?.toInt() ?? 0;
    final vol = Volume(
      id: _uuid.v4(),
      bookId: bookId,
      title: title.trim().isEmpty ? '第${nextOrder + 1}卷' : title.trim(),
      summary: summary.trim(),
      sortOrder: nextOrder,
      createdAt: DateTime.now(),
    );
    await db.insert('volumes', vol.toDbMap());
    return vol;
  }

  Future<void> updateVolume(Volume volume) async {
    final db = await _db;
    await db.update(
      'volumes',
      volume.toDbMap(),
      where: 'id = ?',
      whereArgs: [volume.id],
    );
  }

  Future<void> deleteVolume(String volumeId) async {
    final db = await _db;
    await db.delete('volumes', where: 'id = ?', whereArgs: [volumeId]);
  }

  // ---------------------------------------------------------------------------
  // Chapters
  // ---------------------------------------------------------------------------

  Future<List<Chapter>> getChapters(String bookId, {bool deleted = false}) async {
    final db = await _db;
    final rows = await db.query(
      'chapters',
      where: 'book_id = ? AND is_deleted = ?',
      whereArgs: [bookId, deleted ? 1 : 0],
      orderBy: 'sort_order ASC, created_at ASC',
    );
    return rows.map(Chapter.fromDbMap).toList();
  }

  Future<Chapter?> getChapterById(String chapterId) async {
    final db = await _db;
    final rows = await db.query(
      'chapters',
      where: 'id = ?',
      whereArgs: [chapterId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return Chapter.fromDbMap(rows.first);
  }

  Future<Chapter> createChapter({
    required String bookId,
    String? volumeId,
    required String title,
    String? initialDeltaJson,
    String? initialPlainText,
  }) async {
    final db = await _db;
    final countRow = await db.rawQuery(
      'SELECT COUNT(*) as c FROM chapters WHERE book_id = ? AND is_deleted = 0',
      [bookId],
    );
    final nextOrder = (countRow.first['c'] as num?)?.toInt() ?? 0;
    final plain = initialPlainText ?? '';
    final delta = initialDeltaJson ??
        RichDocument.fromPlainText(plain).toDeltaJson();
    final wc = CjkWordCounter.count(plain);
    final now = DateTime.now();

    final chapter = Chapter(
      id: _uuid.v4(),
      bookId: bookId,
      volumeId: volumeId,
      title: title.trim().isEmpty ? '第${nextOrder + 1}章' : title.trim(),
      contentDeltaJson: delta,
      plainText: plain,
      wordCount: wc,
      sortOrder: nextOrder,
      createdAt: now,
      updatedAt: now,
    );
    await db.insert('chapters', chapter.toDbMap());
    await _recalculateBookWordCount(db, bookId);
    return chapter;
  }

  /// Atomically saves chapter text, updates book total word count, and records daily net words.
  Future<void> saveChapterContent({
    required String chapterId,
    required String bookId,
    required String title,
    required String contentDeltaJson,
    required String plainText,
    bool includePunctuation = true,
  }) async {
    final db = await _db;
    final newWc = CjkWordCounter.count(plainText, includePunctuation: includePunctuation);
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());

    await db.transaction((txn) async {
      final oldRows = await txn.query(
        'chapters',
        columns: ['word_count'],
        where: 'id = ?',
        whereArgs: [chapterId],
        limit: 1,
      );
      final oldWc = oldRows.isNotEmpty
          ? ((oldRows.first['word_count'] as num?)?.toInt() ?? 0)
          : 0;
      final deltaWords = newWc - oldWc;

      await txn.update(
        'chapters',
        {
          'title': title.trim().isEmpty ? '未命名章节' : title.trim(),
          'content_delta_json': contentDeltaJson,
          'plain_text': plainText,
          'word_count': newWc,
          'updated_at': nowMs,
        },
        where: 'id = ?',
        whereArgs: [chapterId],
      );

      await _recalculateBookWordCount(txn, bookId, touchUpdatedAtMs: nowMs);

      if (deltaWords != 0) {
        final statKey = '${todayStr}_$bookId';
        final existing = await txn.query(
          'writing_daily_stats',
          where: 'date_book_key = ?',
          whereArgs: [statKey],
          limit: 1,
        );
        if (existing.isEmpty) {
          await txn.insert('writing_daily_stats', {
            'date_book_key': statKey,
            'book_id': bookId,
            'date_str': todayStr,
            'net_words': deltaWords > 0 ? deltaWords : 0,
          });
        } else {
          final currentNet = (existing.first['net_words'] as num?)?.toInt() ?? 0;
          final nextNet = (currentNet + deltaWords).clamp(0, 10000000);
          await txn.update(
            'writing_daily_stats',
            {'net_words': nextNet},
            where: 'date_book_key = ?',
            whereArgs: [statKey],
          );
        }
      }
    });
  }

  Future<void> updateChapterMeta(Chapter chapter) async {
    final db = await _db;
    await db.update(
      'chapters',
      chapter.copyWith(updatedAt: DateTime.now()).toDbMap(),
      where: 'id = ?',
      whereArgs: [chapter.id],
    );
    await _recalculateBookWordCount(db, chapter.bookId);
  }

  Future<void> reorderChapters(String bookId, List<Chapter> orderedChapters) async {
    final db = await _db;
    await db.transaction((txn) async {
      for (var i = 0; i < orderedChapters.length; i++) {
        await txn.update(
          'chapters',
          {'sort_order': i},
          where: 'id = ?',
          whereArgs: [orderedChapters[i].id],
        );
      }
    });
  }

  Future<void> softDeleteChapter(String chapterId, String bookId) async {
    final db = await _db;
    await db.update(
      'chapters',
      {'is_deleted': 1, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [chapterId],
    );
    await _recalculateBookWordCount(db, bookId);
  }

  Future<void> restoreChapter(String chapterId, String bookId) async {
    final db = await _db;
    await db.update(
      'chapters',
      {'is_deleted': 0, 'updated_at': DateTime.now().millisecondsSinceEpoch},
      where: 'id = ?',
      whereArgs: [chapterId],
    );
    await _recalculateBookWordCount(db, bookId);
  }

  Future<void> deleteChapterPermanently(String chapterId, String bookId) async {
    final db = await _db;
    await db.delete('chapters', where: 'id = ?', whereArgs: [chapterId]);
    await _recalculateBookWordCount(db, bookId);
  }

  Future<void> _recalculateBookWordCount(
    DatabaseExecutor db,
    String bookId, {
    int? touchUpdatedAtMs,
  }) async {
    final sumRow = await db.rawQuery(
      'SELECT COALESCE(SUM(word_count), 0) as total FROM chapters WHERE book_id = ? AND is_deleted = 0',
      [bookId],
    );
    final total = (sumRow.first['total'] as num?)?.toInt() ?? 0;
    final values = <String, dynamic>{'total_word_count': total};
    if (touchUpdatedAtMs != null) {
      values['updated_at'] = touchUpdatedAtMs;
    }
    await db.update('books', values, where: 'id = ?', whereArgs: [bookId]);
  }

  // ---------------------------------------------------------------------------
  // Chapter Snapshots (Time Machine)
  // ---------------------------------------------------------------------------

  Future<List<ChapterSnapshot>> getSnapshots(String chapterId) async {
    final db = await _db;
    final rows = await db.query(
      'chapter_snapshots',
      where: 'chapter_id = ?',
      whereArgs: [chapterId],
      orderBy: 'created_at DESC',
      limit: 40,
    );
    return rows.map(ChapterSnapshot.fromDbMap).toList();
  }

  Future<void> createSnapshot({
    required String chapterId,
    required String contentDeltaJson,
    required String plainText,
    required int wordCount,
    String triggerType = 'auto',
  }) async {
    final db = await _db;
    await db.insert('chapter_snapshots', {
      'chapter_id': chapterId,
      'content_delta_json': contentDeltaJson,
      'plain_text': plainText,
      'word_count': wordCount,
      'trigger_type': triggerType,
      'created_at': DateTime.now().millisecondsSinceEpoch,
    });

    // Retain at most 30 rolling auto snapshots per chapter
    await db.rawDelete('''
      DELETE FROM chapter_snapshots
      WHERE chapter_id = ? AND trigger_type = 'auto' AND id NOT IN (
        SELECT id FROM chapter_snapshots
        WHERE chapter_id = ? AND trigger_type = 'auto'
        ORDER BY created_at DESC
        LIMIT 30
      )
    ''', [chapterId, chapterId]);
  }

  // ---------------------------------------------------------------------------
  // Codex (Story Bible: Characters, World, Locations, Items, Outlines)
  // ---------------------------------------------------------------------------

  Future<List<CodexEntry>> getCodexEntries(
    String bookId, {
    CodexCategory? category,
  }) async {
    final db = await _db;
    final where = category == null ? 'book_id = ?' : 'book_id = ? AND category = ?';
    final args = category == null ? [bookId] : [bookId, category.key];
    final rows = await db.query(
      'codex_entries',
      where: where,
      whereArgs: args,
      orderBy: 'is_pinned DESC, sort_order ASC, updated_at DESC',
    );
    return rows.map(CodexEntry.fromDbMap).toList();
  }

  Future<CodexEntry?> getCodexEntryById(String entryId) async {
    final db = await _db;
    final rows = await db.query(
      'codex_entries',
      where: 'id = ?',
      whereArgs: [entryId],
      limit: 1,
    );
    if (rows.isEmpty) return null;
    return CodexEntry.fromDbMap(rows.first);
  }

  Future<CodexEntry> createCodexEntry({
    required String bookId,
    required CodexCategory category,
    required String title,
    String subtitle = '',
    List<CodexAttribute> attributes = const [],
    String? contentDeltaJson,
    String plainText = '',
    bool isPinned = false,
  }) async {
    final db = await _db;
    final entry = CodexEntry(
      id: _uuid.v4(),
      bookId: bookId,
      category: category,
      title: title.trim().isEmpty ? '未命名${category.label}' : title.trim(),
      subtitle: subtitle.trim(),
      attributes: attributes,
      contentDeltaJson: contentDeltaJson ??
          RichDocument.fromPlainText(plainText).toDeltaJson(),
      plainText: plainText,
      isPinned: isPinned,
      updatedAt: DateTime.now(),
    );
    await db.insert('codex_entries', entry.toDbMap());
    return entry;
  }

  Future<void> updateCodexEntry(CodexEntry entry) async {
    final db = await _db;
    await db.update(
      'codex_entries',
      entry.copyWith(updatedAt: DateTime.now()).toDbMap(),
      where: 'id = ?',
      whereArgs: [entry.id],
    );
  }

  Future<void> deleteCodexEntry(String entryId) async {
    final db = await _db;
    await db.delete('codex_entries', where: 'id = ?', whereArgs: [entryId]);
  }

  // ---------------------------------------------------------------------------
  // Quick Inspiration Notes
  // ---------------------------------------------------------------------------

  Future<List<QuickNote>> getQuickNotes() async {
    final db = await _db;
    final rows = await db.query('quick_notes', orderBy: 'updated_at DESC');
    return rows.map(QuickNote.fromDbMap).toList();
  }

  Future<QuickNote> createQuickNote({
    required String content,
    String tag = '',
  }) async {
    final now = DateTime.now();
    final note = QuickNote(
      id: _uuid.v4(),
      content: content.trim(),
      tag: tag.trim(),
      createdAt: now,
      updatedAt: now,
    );
    final db = await _db;
    await db.insert('quick_notes', note.toDbMap());
    return note;
  }

  Future<void> updateQuickNote(QuickNote note) async {
    final db = await _db;
    await db.update(
      'quick_notes',
      {
        'content': note.content.trim(),
        'tag': note.tag.trim(),
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [note.id],
    );
  }

  Future<void> deleteQuickNote(String id) async {
    final db = await _db;
    await db.delete('quick_notes', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------------------------------------------------------------------
  // Stats & Global Search
  // ---------------------------------------------------------------------------

  Future<List<DailyStat>> getRecentDailyStats({int days = 14}) async {
    final db = await _db;
    final rows = await db.rawQuery('''
      SELECT date_str, SUM(net_words) as total
      FROM writing_daily_stats
      GROUP BY date_str
      ORDER BY date_str DESC
      LIMIT ?
    ''', [days]);
    return rows
        .map(
          (r) => DailyStat(
            dateStr: r['date_str'] as String,
            netWords: (r['total'] as num?)?.toInt() ?? 0,
          ),
        )
        .toList();
  }

  Future<int> getTodayWordsForBook(String bookId) async {
    final db = await _db;
    final todayStr = DateFormat('yyyy-MM-dd').format(DateTime.now());
    final rows = await db.query(
      'writing_daily_stats',
      columns: ['net_words'],
      where: 'date_book_key = ?',
      whereArgs: ['${todayStr}_$bookId'],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    return (rows.first['net_words'] as num?)?.toInt() ?? 0;
  }

  Future<List<SearchHit>> globalSearch(String query) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final db = await _db;
    final pattern = '%$q%';
    final hits = <SearchHit>[];

    final chapterRows = await db.rawQuery('''
      SELECT c.id, c.book_id, c.title, c.plain_text, b.title as book_title
      FROM chapters c
      JOIN books b ON b.id = c.book_id
      WHERE c.is_deleted = 0 AND b.is_archived = 0
        AND (c.title LIKE ? OR c.plain_text LIKE ?)
      ORDER BY c.updated_at DESC
      LIMIT 30
    ''', [pattern, pattern]);

    for (final row in chapterRows) {
      final text = row['plain_text'] as String? ?? '';
      hits.add(
        SearchHit(
          type: 'chapter',
          bookId: row['book_id'] as String,
          bookTitle: row['book_title'] as String? ?? '',
          targetId: row['id'] as String,
          title: row['title'] as String? ?? '',
          snippet: _extractSnippet(text, q),
        ),
      );
    }

    final codexRows = await db.rawQuery('''
      SELECT e.id, e.book_id, e.title, e.subtitle, e.category, e.plain_text, b.title as book_title
      FROM codex_entries e
      JOIN books b ON b.id = e.book_id
      WHERE b.is_archived = 0
        AND (e.title LIKE ? OR e.subtitle LIKE ? OR e.plain_text LIKE ? OR e.attributes_json LIKE ?)
      ORDER BY e.updated_at DESC
      LIMIT 30
    ''', [pattern, pattern, pattern, pattern]);

    for (final row in codexRows) {
      final cat = CodexCategory.fromKey(row['category'] as String?);
      final text = row['plain_text'] as String? ?? row['subtitle'] as String? ?? '';
      hits.add(
        SearchHit(
          type: 'codex',
          bookId: row['book_id'] as String,
          bookTitle: row['book_title'] as String? ?? '',
          targetId: row['id'] as String,
          title: row['title'] as String? ?? '',
          snippet: _extractSnippet(text, q),
          categoryLabel: cat.label,
        ),
      );
    }

    return hits;
  }

  String _extractSnippet(String text, String query) {
    final cleaned = text.replaceAll('\n', ' ').trim();
    if (cleaned.isEmpty) return '（暂无正文内容）';
    final idx = cleaned.toLowerCase().indexOf(query.toLowerCase());
    if (idx < 0) {
      return cleaned.length > 60 ? '${cleaned.substring(0, 60)}…' : cleaned;
    }
    final start = (idx - 18).clamp(0, cleaned.length);
    final end = (idx + query.length + 42).clamp(0, cleaned.length);
    final prefix = start > 0 ? '…' : '';
    final suffix = end < cleaned.length ? '…' : '';
    return '$prefix${cleaned.substring(start, end)}$suffix';
  }

  // ---------------------------------------------------------------------------
  // Optional Demo Story Seeder (Modern Cozy Sample)
  // ---------------------------------------------------------------------------

  Future<Book> seedSampleModernStory() async {
    final now = DateTime.now();
    final book = Book(
      id: _uuid.v4(),
      title: '海边邮局的信',
      authorName: '木简作者',
      synopsis: '一座靠海小城的老邮局里，存放着许多永远寄不到收件人手里的慢递信件。雨季来临前，插画师林夏在这里遇见了整理旧信的守馆人。',
      serialStatus: SerialStatus.ongoing,
      coverColorHex: '#94A8BA',
      coverTitleColorHex: '#FAF6F0',
      showTitleOnCover: true,
      defaultFontFamily: 'serif',
      defaultFontSize: 17.0,
      createdAt: now,
      updatedAt: now,
    );
    final db = await _db;
    await db.insert('books', book.toDbMap());

    final vol1 = await createVolume(
      bookId: book.id,
      title: 'Part 1 · 梅雨季的来信',
      summary: '初夏多雨，海风里带着潮湿的纸页气息。',
    );

    final ch1Doc = RichDocument([
      const RichTextRun(
        text: '　　雨是在黄昏前停的。积水倒映着湿漉漉的街景，空气里混杂着泥土与烘焙咖啡豆的香气。\n\n　　推开街角那扇有些年头的浅色木门，',
      ),
      const RichTextRun(
        text: '风铃轻响了一声',
        style: RichRunStyle(bold: true, colorHex: '#C96F53'),
      ),
      const RichTextRun(
        text: '。她习惯性地走向靠窗的位置，窗外仍有水滴顺着雨棚边缘断续滑落，打在泥土花坛里。\n\n　　「这封信的邮戳是七年前的。」柜台后的男生抬起头，把一只泛黄的牛皮纸信封推了过来，「收件人写的，正好是这个街区。」',
      ),
    ]);

    await createChapter(
      bookId: book.id,
      volumeId: vol1.id,
      title: '第一章 · 雨停之后的咖啡馆',
      initialDeltaJson: ch1Doc.toDeltaJson(),
      initialPlainText: ch1Doc.plainText,
    );

    await createCodexEntry(
      bookId: book.id,
      category: CodexCategory.character,
      title: '林夏',
      subtitle: '独立插画师 · 慢热温柔',
      attributes: const [
        CodexAttribute(key: '年龄', value: '23岁'),
        CodexAttribute(key: '职业', value: '独立插画师'),
        CodexAttribute(key: '性格', value: '慢热、敏锐、爱收集旧票根'),
        CodexAttribute(key: '常去的地方', value: '海边旧邮局与街角木质咖啡馆'),
      ],
      plainText: '习惯随身带一本微黄奶油纸速写本和木杆炭笔，喜欢在下雨天坐在靠窗的位置观察路人。',
      isPinned: true,
    );

    await createCodexEntry(
      bookId: book.id,
      category: CodexCategory.world,
      title: '青屿海边慢递邮局',
      subtitle: '故事主舞台 · 现代海滨小城',
      attributes: const [
        CodexAttribute(key: '气候', value: '初夏多雨，海风温润'),
        CodexAttribute(key: '氛围', value: '安静治愈、旧木与纸墨香'),
      ],
      plainText: '建于上世纪末的浅原木色海边小邮局，二楼设有「未来信箱」，允许路过的旅人寄给五年或十年后的自己。',
      isPinned: true,
    );

    await createQuickNote(
      content: '对话灵感：「有些信寄出的时候，其实并不指望收到回音，只是想让那一刻的心情有个去处。」',
      tag: '台词',
    );

    return (await getBookById(book.id))!;
  }
}
