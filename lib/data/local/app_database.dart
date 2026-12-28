import 'dart:io';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

class AppDatabase {
  AppDatabase._();

  static final AppDatabase instance = AppDatabase._();

  static const int schemaVersion = 4;
  static const String dbFileName = 'woodquill.db';

  Database? _db;
  String? _customPath;

  /// Allows injecting an in-memory or temp path for automated unit tests.
  Future<void> configureForTest(String dbPath) async {
    await close();
    _customPath = dbPath;
  }

  Future<String> getDatabasePath() async {
    if (_customPath != null) return _customPath!;
    final dir = await getApplicationDocumentsDirectory();
    final dbDir = Directory(p.join(dir.path, 'woodquill_data'));
    if (!await dbDir.exists()) {
      await dbDir.create(recursive: true);
    }
    return p.join(dbDir.path, dbFileName);
  }

  Future<Database> get database async {
    if (_db != null && _db!.isOpen) return _db!;
    final path = await getDatabasePath();
    _db = await openDatabase(
      path,
      version: schemaVersion,
      onConfigure: (db) async {
        await db.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (db, version) async {
        await _createSchema(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createV2Tables(db);
        }
        if (oldVersion < 3) {
          await _upgradeToV3(db);
        }
        if (oldVersion < 4) {
          await _upgradeToV4(db);
        }
      },
    );
    return _db!;
  }

  Future<void> close() async {
    if (_db != null && _db!.isOpen) {
      await _db!.close();
    }
    _db = null;
  }

  /// Flushes SQLite WAL journal into the main database file before an in-app APK update.
  Future<void> flushWalCheckpoint() async {
    try {
      if (_db != null && _db!.isOpen) {
        await _db!.rawQuery('PRAGMA wal_checkpoint(FULL)');
      }
    } catch (_) {
      // Non-fatal if database is not yet opened or not in WAL mode
    }
  }

  Future<void> _createSchema(Database db) async {
    await db.execute('''
      CREATE TABLE books (
        id TEXT PRIMARY KEY,
        title TEXT NOT NULL,
        author_name TEXT NOT NULL DEFAULT '',
        synopsis TEXT NOT NULL DEFAULT '',
        serial_status TEXT NOT NULL DEFAULT 'ongoing',
        cover_color_hex TEXT NOT NULL DEFAULT '#94A8BA',
        cover_title_color_hex TEXT NOT NULL DEFAULT '#FAF6F0',
        show_title_on_cover INTEGER NOT NULL DEFAULT 1,
        full_cover_image_path TEXT,
        cover_layers_json TEXT NOT NULL DEFAULT '[]',
        cover_snapshot_path TEXT,
        cover_dominant_color_hex TEXT,
        spine_color_hex TEXT,
        spine_image_path TEXT,
        back_cover_color_hex TEXT,
        back_cover_image_path TEXT,
        default_font_family TEXT NOT NULL DEFAULT 'sans',
        default_font_size REAL NOT NULL DEFAULT 16.5,
        total_word_count INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_archived INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');

    await db.execute('''
      CREATE TABLE volumes (
        id TEXT PRIMARY KEY,
        book_id TEXT NOT NULL,
        title TEXT NOT NULL,
        summary TEXT NOT NULL DEFAULT '',
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (book_id) REFERENCES books(id) ON DELETE CASCADE
      );
    ''');

    await db.execute('''
      CREATE TABLE chapters (
        id TEXT PRIMARY KEY,
        book_id TEXT NOT NULL,
        volume_id TEXT,
        title TEXT NOT NULL,
        content_delta_json TEXT NOT NULL,
        plain_text TEXT NOT NULL DEFAULT '',
        word_count INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'draft',
        sort_order INTEGER NOT NULL DEFAULT 0,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY (book_id) REFERENCES books(id) ON DELETE CASCADE,
        FOREIGN KEY (volume_id) REFERENCES volumes(id) ON DELETE SET NULL
      );
    ''');

    await db.execute('''
      CREATE TABLE codex_entries (
        id TEXT PRIMARY KEY,
        book_id TEXT NOT NULL,
        category TEXT NOT NULL,
        title TEXT NOT NULL,
        subtitle TEXT NOT NULL DEFAULT '',
        attributes_json TEXT NOT NULL DEFAULT '[]',
        content_delta_json TEXT NOT NULL,
        plain_text TEXT NOT NULL DEFAULT '',
        is_pinned INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        parent_id TEXT,
        graph_x REAL,
        graph_y REAL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY (book_id) REFERENCES books(id) ON DELETE CASCADE,
        FOREIGN KEY (parent_id) REFERENCES codex_entries(id) ON DELETE SET NULL
      );
    ''');

    await db.execute('''
      CREATE TABLE chapter_snapshots (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        chapter_id TEXT NOT NULL,
        content_delta_json TEXT NOT NULL,
        plain_text TEXT NOT NULL DEFAULT '',
        word_count INTEGER NOT NULL DEFAULT 0,
        trigger_type TEXT NOT NULL DEFAULT 'auto',
        created_at INTEGER NOT NULL,
        FOREIGN KEY (chapter_id) REFERENCES chapters(id) ON DELETE CASCADE
      );
    ''');

    await db.execute('''
      CREATE TABLE writing_daily_stats (
        date_book_key TEXT PRIMARY KEY,
        book_id TEXT NOT NULL,
        date_str TEXT NOT NULL,
        net_words INTEGER NOT NULL DEFAULT 0,
        FOREIGN KEY (book_id) REFERENCES books(id) ON DELETE CASCADE
      );
    ''');

    await db.execute('''
      CREATE TABLE quick_notes (
        id TEXT PRIMARY KEY,
        content TEXT NOT NULL,
        tag TEXT NOT NULL DEFAULT '',
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      );
    ''');

    await db.execute(
      'CREATE INDEX idx_chapters_book_order ON chapters(book_id, is_deleted, sort_order);',
    );
    await db.execute(
      'CREATE INDEX idx_codex_book_cat ON codex_entries(book_id, category, is_pinned);',
    );
    await db.execute(
      'CREATE INDEX idx_snapshots_chapter ON chapter_snapshots(chapter_id, created_at DESC);',
    );

    await _createV2Tables(db);
    await _createV3Tables(db);
  }

  Future<void> _createV2Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS clipbox_items (
        id TEXT PRIMARY KEY,
        book_id TEXT NOT NULL,
        chapter_id TEXT,
        content_delta_json TEXT NOT NULL,
        plain_text TEXT NOT NULL DEFAULT '',
        is_pinned INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY (book_id) REFERENCES books(id) ON DELETE CASCADE,
        FOREIGN KEY (chapter_id) REFERENCES chapters(id) ON DELETE SET NULL
      );
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS chapter_versions (
        id TEXT PRIMARY KEY,
        chapter_id TEXT NOT NULL,
        name TEXT NOT NULL,
        content_delta_json TEXT NOT NULL,
        plain_text TEXT NOT NULL DEFAULT '',
        word_count INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL,
        FOREIGN KEY (chapter_id) REFERENCES chapters(id) ON DELETE CASCADE
      );
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_clipbox_book_ch ON clipbox_items(book_id, chapter_id, is_pinned DESC, updated_at DESC);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_versions_chapter ON chapter_versions(chapter_id, sort_order ASC);',
    );
  }

  Future<void> _upgradeToV3(Database db) async {
    final cols = await db.rawQuery('PRAGMA table_info(codex_entries)');
    final colNames = cols.map((c) => c['name'] as String).toSet();
    if (!colNames.contains('parent_id')) {
      await db.execute('ALTER TABLE codex_entries ADD COLUMN parent_id TEXT');
    }
    if (!colNames.contains('graph_x')) {
      await db.execute('ALTER TABLE codex_entries ADD COLUMN graph_x REAL');
    }
    if (!colNames.contains('graph_y')) {
      await db.execute('ALTER TABLE codex_entries ADD COLUMN graph_y REAL');
    }
    await _createV3Tables(db);
  }

  Future<void> _createV3Tables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS character_relations (
        id TEXT PRIMARY KEY,
        book_id TEXT NOT NULL,
        source_entry_id TEXT NOT NULL,
        target_entry_id TEXT NOT NULL,
        label TEXT NOT NULL,
        color_hex TEXT NOT NULL DEFAULT '#9C7A5B',
        is_bidirectional INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        FOREIGN KEY (book_id) REFERENCES books(id) ON DELETE CASCADE,
        FOREIGN KEY (source_entry_id) REFERENCES codex_entries(id) ON DELETE CASCADE,
        FOREIGN KEY (target_entry_id) REFERENCES codex_entries(id) ON DELETE CASCADE
      );
    ''');

    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_relations_book ON character_relations(book_id);',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_codex_parent ON codex_entries(book_id, parent_id);',
    );
  }

  Future<void> _upgradeToV4(Database db) async {
    final cols = await db.rawQuery('PRAGMA table_info(books)');
    final colNames = cols.map((c) => c['name'] as String).toSet();
    const newColumns = [
      'cover_dominant_color_hex',
      'spine_color_hex',
      'spine_image_path',
      'back_cover_color_hex',
      'back_cover_image_path',
    ];
    for (final col in newColumns) {
      if (!colNames.contains(col)) {
        await db.execute('ALTER TABLE books ADD COLUMN $col TEXT');
      }
    }
  }
}
