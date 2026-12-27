import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/theme/paper_background.dart';
import '../../core/theme/wood_tokens.dart';
import '../../domain/models/entities.dart';
import '../../providers/app_providers.dart';
import '../codex/codex_editor_screen.dart';
import '../editor/paper_editor_screen.dart';

class GlobalSearchScreen extends ConsumerStatefulWidget {
  const GlobalSearchScreen({super.key});

  @override
  ConsumerState<GlobalSearchScreen> createState() => _GlobalSearchScreenState();
}

class _GlobalSearchScreenState extends ConsumerState<GlobalSearchScreen> {
  final TextEditingController _ctrl = TextEditingController();
  List<SearchHit> _hits = const [];
  bool _searching = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Future<void> _search(String q) async {
    if (q.trim().isEmpty) {
      setState(() => _hits = const []);
      return;
    }
    setState(() => _searching = true);
    final res = await ref.read(repositoryProvider).globalSearch(q);
    if (mounted) {
      setState(() {
        _hits = res;
        _searching = false;
      });
    }
  }

  Future<void> _openHit(SearchHit hit) async {
    final repo = ref.read(repositoryProvider);
    final book = await repo.getBookById(hit.bookId);
    if (book == null || !mounted) return;

    if (hit.type == 'chapter') {
      final chapter = await repo.getChapterById(hit.targetId);
      if (chapter != null && mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => PaperEditorScreen(book: book, chapter: chapter),
          ),
        );
      }
    } else {
      final entry = await repo.getCodexEntryById(hit.targetId);
      if (entry != null && mounted) {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => CodexEditorScreen(
              bookId: book.id,
              existingEntry: entry,
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final skin = ref.watch(appSettingsProvider).paperSkin;
    final theme = Theme.of(context);

    return PaperBackground(
      skin: skin,
      child: Scaffold(
        backgroundColor: Colors.transparent,
        appBar: AppBar(
          titleSpacing: 0,
          title: Padding(
            padding: const EdgeInsets.only(right: 16),
            child: TextField(
              controller: _ctrl,
              autofocus: true,
              onChanged: _search,
              decoration: const InputDecoration(
                hintText: '跨全书搜索章节内容、角色名、设定…',
                prefixIcon: Icon(Icons.search_rounded, size: 20),
                isDense: true,
              ),
            ),
          ),
        ),
        body: _searching
            ? const Center(child: CircularProgressIndicator())
            : _hits.isEmpty
                ? Center(
                    child: Text(
                      _ctrl.text.trim().isEmpty
                          ? '输入关键词，即时检索所有作品的正文与设定本'
                          : '没有找到包含「${_ctrl.text.trim()}」的内容',
                      style: theme.textTheme.bodySmall,
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _hits.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, i) {
                      final hit = _hits[i];
                      return InkWell(
                        borderRadius: BorderRadius.circular(15),
                        onTap: () => _openHit(hit),
                        child: Container(
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: WoodTokens.cardFor(skin),
                            borderRadius: BorderRadius.circular(15),
                            border: Border.all(color: WoodTokens.dividerFor(skin)),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 2,
                                    ),
                                    decoration: BoxDecoration(
                                      color: hit.type == 'chapter'
                                          ? WoodTokens.surfaceFor(skin)
                                          : WoodTokens.accentTerracottaSoft,
                                      borderRadius: BorderRadius.circular(8),
                                    ),
                                    child: Text(
                                      hit.type == 'chapter'
                                          ? '正文'
                                          : (hit.categoryLabel ?? '设定'),
                                      style: TextStyle(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: hit.type == 'chapter'
                                            ? WoodTokens.woodOakWarm
                                            : WoodTokens.accentTerracotta,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      hit.title,
                                      style: theme.textTheme.titleMedium,
                                    ),
                                  ),
                                  Text(
                                    '《${hit.bookTitle}》',
                                    style: theme.textTheme.bodySmall,
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                hit.snippet,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}
