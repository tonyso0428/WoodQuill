import 'package:flutter/material.dart';
import '../../../core/theme/wood_tokens.dart';
import '../../../core/utils/cjk_word_counter.dart';
import '../../../domain/models/entities.dart';
import '../../cover/book_cover_view.dart';

/// Clean horizontal compact bookshelf row (cover thumbnail, title, status, word count, updated time).
class BookListTile extends StatelessWidget {
  const BookListTile({
    super.key,
    required this.book,
    required this.skin,
    required this.onTap,
    required this.onLongPress,
  });

  final Book book;
  final PaperSkin skin;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final border = WoodTokens.dividerFor(skin);

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
        decoration: BoxDecoration(
          border: Border(
            bottom: BorderSide(color: border.withValues(alpha: 0.75), width: 0.8),
          ),
        ),
        child: Row(
          children: [
            SizedBox(
              width: 52,
              child: BookCoverView(
                book: book,
                borderRadius: 7,
                elevation: 2.5,
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    book.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: book.serialStatus == SerialStatus.ongoing
                              ? WoodTokens.statusMatcha.withValues(alpha: 0.16)
                              : WoodTokens.surfaceFor(skin),
                          borderRadius: BorderRadius.circular(6),
                        ),
                        child: Text(
                          book.serialStatus.label,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                            color: book.serialStatus == SerialStatus.ongoing
                                ? WoodTokens.statusMatcha
                                : WoodTokens.subtleInkFor(skin),
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '${CjkWordCounter.formatCompact(book.totalWordCount)} · ${CjkWordCounter.formatRelativeTime(book.updatedAt)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            Icon(
              Icons.chevron_right_rounded,
              size: 19,
              color: WoodTokens.subtleInkFor(skin).withValues(alpha: 0.6),
            ),
          ],
        ),
      ),
    );
  }
}
