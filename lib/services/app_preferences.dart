import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/theme/wood_tokens.dart';

enum BookshelfViewMode {
  list('list', '列表'),
  grid('grid', '网格'),
  shelf3d('shelf3d', '3D 书架');

  const BookshelfViewMode(this.key, this.label);
  final String key;
  final String label;

  static BookshelfViewMode fromKey(String? key) {
    return BookshelfViewMode.values.firstWhere(
      (e) => e.key == key,
      orElse: () => BookshelfViewMode.list,
    );
  }
}

@immutable
class AppSettings {
  const AppSettings({
    this.paperSkin = PaperSkin.cream,
    this.bookshelfViewMode = BookshelfViewMode.list,
    this.preferCornerQuotes = true, // 「」 vs “”
    this.autoIndentOnEnter = true,
    this.includePunctuationInWordCount = true,
    this.editorLineHeight = 1.8,
    this.webdavUrl = '',
    this.webdavUsername = '',
    this.webdavPassword = '',
  });

  final PaperSkin paperSkin;
  final BookshelfViewMode bookshelfViewMode;
  final bool preferCornerQuotes;
  final bool autoIndentOnEnter;
  final bool includePunctuationInWordCount;
  final double editorLineHeight;
  final String webdavUrl;
  final String webdavUsername;
  final String webdavPassword;

  bool get hasWebDavConfigured =>
      webdavUrl.trim().isNotEmpty && webdavUsername.trim().isNotEmpty;

  AppSettings copyWith({
    PaperSkin? paperSkin,
    BookshelfViewMode? bookshelfViewMode,
    bool? preferCornerQuotes,
    bool? autoIndentOnEnter,
    bool? includePunctuationInWordCount,
    double? editorLineHeight,
    String? webdavUrl,
    String? webdavUsername,
    String? webdavPassword,
  }) {
    return AppSettings(
      paperSkin: paperSkin ?? this.paperSkin,
      bookshelfViewMode: bookshelfViewMode ?? this.bookshelfViewMode,
      preferCornerQuotes: preferCornerQuotes ?? this.preferCornerQuotes,
      autoIndentOnEnter: autoIndentOnEnter ?? this.autoIndentOnEnter,
      includePunctuationInWordCount:
          includePunctuationInWordCount ?? this.includePunctuationInWordCount,
      editorLineHeight: editorLineHeight ?? this.editorLineHeight,
      webdavUrl: webdavUrl ?? this.webdavUrl,
      webdavUsername: webdavUsername ?? this.webdavUsername,
      webdavPassword: webdavPassword ?? this.webdavPassword,
    );
  }
}

class AppPreferencesService {
  static const _kPaperSkin = 'paper_skin';
  static const _kBookshelfView = 'bookshelf_view_mode';
  static const _kCornerQuotes = 'prefer_corner_quotes';
  static const _kAutoIndent = 'auto_indent_on_enter';
  static const _kIncludePunct = 'include_punctuation_wc';
  static const _kLineHeight = 'editor_line_height';
  static const _kWebdavUrl = 'webdav_url';
  static const _kWebdavUser = 'webdav_user';
  static const _kWebdavPass = 'webdav_pass';

  Future<AppSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final skinName = prefs.getString(_kPaperSkin);
    final skin = PaperSkin.values.firstWhere(
      (e) => e.name == skinName,
      orElse: () => PaperSkin.cream,
    );
    return AppSettings(
      paperSkin: skin,
      bookshelfViewMode: BookshelfViewMode.fromKey(prefs.getString(_kBookshelfView)),
      preferCornerQuotes: prefs.getBool(_kCornerQuotes) ?? true,
      autoIndentOnEnter: prefs.getBool(_kAutoIndent) ?? true,
      includePunctuationInWordCount: prefs.getBool(_kIncludePunct) ?? true,
      editorLineHeight: prefs.getDouble(_kLineHeight) ?? 1.8,
      webdavUrl: prefs.getString(_kWebdavUrl) ?? '',
      webdavUsername: prefs.getString(_kWebdavUser) ?? '',
      webdavPassword: prefs.getString(_kWebdavPass) ?? '',
    );
  }

  Future<void> save(AppSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kPaperSkin, settings.paperSkin.name);
    await prefs.setString(_kBookshelfView, settings.bookshelfViewMode.key);
    await prefs.setBool(_kCornerQuotes, settings.preferCornerQuotes);
    await prefs.setBool(_kAutoIndent, settings.autoIndentOnEnter);
    await prefs.setBool(_kIncludePunct, settings.includePunctuationInWordCount);
    await prefs.setDouble(_kLineHeight, settings.editorLineHeight);
    await prefs.setString(_kWebdavUrl, settings.webdavUrl);
    await prefs.setString(_kWebdavUser, settings.webdavUsername);
    await prefs.setString(_kWebdavPass, settings.webdavPassword);
  }
}
