import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../data/repositories/woodquill_repository.dart';
import '../domain/models/entities.dart';
import '../services/app_preferences.dart';

final repositoryProvider = Provider<WoodQuillRepository>((ref) {
  return WoodQuillRepository();
});

final preferencesServiceProvider = Provider<AppPreferencesService>((ref) {
  return AppPreferencesService();
});

class AppSettingsNotifier extends StateNotifier<AppSettings> {
  AppSettingsNotifier(this._service) : super(const AppSettings()) {
    _load();
  }

  final AppPreferencesService _service;

  Future<void> _load() async {
    state = await _service.load();
  }

  Future<void> update(AppSettings next) async {
    state = next;
    await _service.save(next);
  }
}

final appSettingsProvider =
    StateNotifierProvider<AppSettingsNotifier, AppSettings>((ref) {
  return AppSettingsNotifier(ref.watch(preferencesServiceProvider));
});

/// Active bookshelf filter (null means All active books).
final bookshelfFilterProvider = StateProvider<SerialStatus?>((ref) => null);

/// Triggers reactive refreshes across screens whenever DB mutates.
final dataRefreshTickProvider = StateProvider<int>((ref) => 0);

void triggerDataRefresh(WidgetRef ref) {
  ref.read(dataRefreshTickProvider.notifier).state++;
}

final booksProvider = FutureProvider<List<Book>>((ref) async {
  ref.watch(dataRefreshTickProvider);
  final repo = ref.watch(repositoryProvider);
  return repo.getBooks(archived: false);
});

final archivedBooksProvider = FutureProvider<List<Book>>((ref) async {
  ref.watch(dataRefreshTickProvider);
  final repo = ref.watch(repositoryProvider);
  return repo.getBooks(archived: true);
});

final bookDetailProvider = FutureProvider.family<Book?, String>((ref, bookId) async {
  ref.watch(dataRefreshTickProvider);
  return ref.watch(repositoryProvider).getBookById(bookId);
});

final volumesProvider =
    FutureProvider.family<List<Volume>, String>((ref, bookId) async {
  ref.watch(dataRefreshTickProvider);
  return ref.watch(repositoryProvider).getVolumes(bookId);
});

final chaptersProvider =
    FutureProvider.family<List<Chapter>, String>((ref, bookId) async {
  ref.watch(dataRefreshTickProvider);
  return ref.watch(repositoryProvider).getChapters(bookId, deleted: false);
});

final deletedChaptersProvider =
    FutureProvider.family<List<Chapter>, String>((ref, bookId) async {
  ref.watch(dataRefreshTickProvider);
  return ref.watch(repositoryProvider).getChapters(bookId, deleted: true);
});

final codexEntriesProvider =
    FutureProvider.family<List<CodexEntry>, String>((ref, bookId) async {
  ref.watch(dataRefreshTickProvider);
  return ref.watch(repositoryProvider).getCodexEntries(bookId);
});

final quickNotesProvider = FutureProvider<List<QuickNote>>((ref) async {
  ref.watch(dataRefreshTickProvider);
  return ref.watch(repositoryProvider).getQuickNotes();
});

final dailyStatsProvider = FutureProvider<List<DailyStat>>((ref) async {
  ref.watch(dataRefreshTickProvider);
  return ref.watch(repositoryProvider).getRecentDailyStats(days: 14);
});

final clipboxBookProvider =
    FutureProvider.family<List<ClipboxItem>, String>((ref, bookId) async {
  ref.watch(dataRefreshTickProvider);
  return ref.watch(repositoryProvider).getClipboxItems(bookId);
});

final clipboxChapterProvider =
    FutureProvider.family<List<ClipboxItem>, ({String bookId, String chapterId})>(
        (ref, key) async {
  ref.watch(dataRefreshTickProvider);
  return ref
      .watch(repositoryProvider)
      .getClipboxItems(key.bookId, chapterId: key.chapterId);
});

final chapterVersionsProvider =
    FutureProvider.family<List<ChapterVersion>, String>((ref, chapterId) async {
  ref.watch(dataRefreshTickProvider);
  return ref.watch(repositoryProvider).getChapterVersions(chapterId);
});

final characterRelationsProvider =
    FutureProvider.family<List<CharacterRelation>, String>((ref, bookId) async {
  ref.watch(dataRefreshTickProvider);
  return ref.watch(repositoryProvider).getCharacterRelations(bookId);
});

final entryRelationsProvider =
    FutureProvider.family<List<CharacterRelation>, String>((ref, entryId) async {
  ref.watch(dataRefreshTickProvider);
  return ref.watch(repositoryProvider).getRelationsForEntry(entryId);
});
