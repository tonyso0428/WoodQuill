import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../data/local/app_database.dart';
import '../data/repositories/woodquill_repository.dart';
import 'native_share_service.dart';

class BackupService {
  BackupService({
    AppDatabase? database,
    WoodQuillRepository? repository,
  })  : _appDb = database ?? AppDatabase.instance,
        _repo = repository ?? WoodQuillRepository();

  final AppDatabase _appDb;
  final WoodQuillRepository _repo;

  /// Builds a full .wqbackup ZIP containing:
  /// - woodquill.db (exact SQLite database)
  /// - covers/* (all custom cover & PPT layer images)
  /// - manifest.json & readable_books.json (human-readable fallback copy)
  Future<Uint8List> buildBackupArchiveBytes() async {
    final archive = Archive();

    // 1. Human-readable JSON export for long-term data sovereignty
    final books = await _repo.getBooks(archived: false);
    final archivedBooks = await _repo.getBooks(archived: true);
    final readableBooks = <Map<String, dynamic>>[];
    for (final b in [...books, ...archivedBooks]) {
      final chapters = await _repo.getChapters(b.id);
      final codex = await _repo.getCodexEntries(b.id);
      readableBooks.add({
        'book': b.toDbMap(),
        'chapters': chapters.map((c) => c.toDbMap()).toList(),
        'codex': codex.map((e) => e.toDbMap()).toList(),
      });
    }
    final readableBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert({
        'format': 'woodquill_backup_v1',
        'exportedAt': DateTime.now().toIso8601String(),
        'books': readableBooks,
      }),
    );
    archive.addFile(
      ArchiveFile('readable_books.json', readableBytes.length, readableBytes),
    );

    // 2. Raw SQLite database bytes
    final dbPath = await _appDb.getDatabasePath();
    final dbFile = File(dbPath);
    if (await dbFile.exists()) {
      final dbBytes = await dbFile.readAsBytes();
      archive.addFile(ArchiveFile('woodquill.db', dbBytes.length, dbBytes));
    }

    // 3. Cover images directory
    final appDir = await getApplicationDocumentsDirectory();
    final coversDir = Directory(p.join(appDir.path, 'woodquill_covers'));
    if (await coversDir.exists()) {
      await for (final entity in coversDir.list()) {
        if (entity is File) {
          final bytes = await entity.readAsBytes();
          final name = p.basename(entity.path);
          archive.addFile(ArchiveFile('covers/$name', bytes.length, bytes));
        }
      }
    }

    final encoded = ZipEncoder().encode(archive);
    return Uint8List.fromList(encoded);
  }

  /// Exports a local .wqbackup archive and triggers Android Share or Save.
  Future<String> exportLocalBackupAndShare() async {
    final bytes = await buildBackupArchiveBytes();
    final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    final fileName = 'WoodQuill_Backup_$stamp.wqbackup';
    final tempDir = await getTemporaryDirectory();
    final outFile = File(p.join(tempDir.path, fileName));
    await outFile.writeAsBytes(bytes, flush: true);

    await NativeShareService.shareFile(
      path: outFile.path,
      subject: fileName,
      mimeType: 'application/octet-stream',
    );
    return fileName;
  }

  Future<String?> saveLocalBackupToDevice() async {
    final bytes = await buildBackupArchiveBytes();
    final stamp = DateFormat('yyyyMMdd_HHmm').format(DateTime.now());
    final fileName = 'WoodQuill_Backup_$stamp.wqbackup';
    final saved = await FilePicker.saveFile(
      dialogTitle: '保存 WoodQuill 备份包',
      fileName: fileName,
      bytes: bytes,
    );
    return saved?.toString();
  }

  /// Restores SQLite database and cover assets from a .wqbackup ZIP bytes payload.
  Future<void> restoreFromArchiveBytes(Uint8List zipBytes) async {
    final archive = ZipDecoder().decodeBytes(zipBytes);
    ArchiveFile? dbEntry;
    final coverEntries = <ArchiveFile>[];

    for (final file in archive) {
      if (!file.isFile) continue;
      if (file.name == 'woodquill.db') {
        dbEntry = file;
      } else if (file.name.startsWith('covers/')) {
        coverEntries.add(file);
      }
    }

    if (dbEntry == null) {
      throw const FormatException('备份文件无效：未找到 woodquill.db 数据库');
    }

    // Close open DB handle before overwriting
    await _appDb.close();
    final dbPath = await _appDb.getDatabasePath();
    await File(dbPath).writeAsBytes(dbEntry.content as List<int>, flush: true);

    if (coverEntries.isNotEmpty) {
      final appDir = await getApplicationDocumentsDirectory();
      final coversDir = Directory(p.join(appDir.path, 'woodquill_covers'));
      if (!await coversDir.exists()) {
        await coversDir.create(recursive: true);
      }
      for (final entry in coverEntries) {
        final name = p.basename(entry.name);
        if (name.isEmpty) continue;
        await File(p.join(coversDir.path, name))
            .writeAsBytes(entry.content as List<int>, flush: true);
      }
    }

    // Reopen database cleanly to verify integrity
    await _appDb.database;
  }

  Future<bool> pickAndRestoreLocalBackup() async {
    final files = await FilePicker.pickFiles(
      dialogTitle: '选择 .wqbackup 备份包恢复',
      type: FileType.any,
    );
    if (files.isEmpty) return false;
    final bytes = await files.first.readAsBytes();
    if (bytes.isEmpty) return false;
    await restoreFromArchiveBytes(bytes);
    return true;
  }

  // ---------------------------------------------------------------------------
  // Optional Standards-Compliant WebDAV Sync (Jianguoyun / Nextcloud / Alist)
  // ---------------------------------------------------------------------------

  Map<String, String> _webdavAuthHeader(String username, String password) {
    final token = base64Encode(utf8.encode('$username:$password'));
    return {'Authorization': 'Basic $token'};
  }

  Uri _resolveWebDavTargetUri(String baseUrl) {
    var normalized = baseUrl.trim();
    if (!normalized.endsWith('/')) {
      normalized = '$normalized/';
    }
    return Uri.parse('${normalized}WoodQuill_Latest.wqbackup');
  }

  Future<void> uploadToWebDav({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    final bytes = await buildBackupArchiveBytes();
    final uri = _resolveWebDavTargetUri(baseUrl);
    final res = await http.put(
      uri,
      headers: {
        ..._webdavAuthHeader(username, password),
        'Content-Type': 'application/octet-stream',
      },
      body: bytes,
    );
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException(
        'WebDAV 上传失败 (HTTP ${res.statusCode})，请检查服务器地址、用户名与应用密码',
      );
    }
  }

  Future<void> downloadAndRestoreFromWebDav({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    final uri = _resolveWebDavTargetUri(baseUrl);
    final res = await http.get(
      uri,
      headers: _webdavAuthHeader(username, password),
    );
    if (res.statusCode == 404) {
      throw const HttpException('云端尚未找到 WoodQuill_Latest.wqbackup 备份文件');
    }
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw HttpException('WebDAV 下载失败 (HTTP ${res.statusCode})');
    }
    await restoreFromArchiveBytes(res.bodyBytes);
  }
}
