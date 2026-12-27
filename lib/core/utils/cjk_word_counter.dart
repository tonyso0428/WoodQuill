class CjkWordCounter {
  static final RegExp _cjkRegex = RegExp(
    r'[\u4E00-\u9FFF\u3400-\u4DBF\uF900-\uFAFF\u3040-\u30FF\uAC00-\uD7AF]',
  );
  static final RegExp _latinWordRegex = RegExp(r'[A-Za-z0-9]+');
  static final RegExp _nonWhitespaceRegex = RegExp(r'\S');

  /// Counts words in a Chinese/English mixed novel text.
  /// If [includePunctuation] is true (Chinese publishing & web-novel convention),
  /// every non-whitespace CJK/punctuation char counts as 1 and Latin words count as 1.
  /// Otherwise only CJK characters + Latin alphanumeric words are counted.
  static int count(String text, {bool includePunctuation = true}) {
    if (text.trim().isEmpty) return 0;

    if (!includePunctuation) {
      final cjkCount = _cjkRegex.allMatches(text).length;
      final latinCount = _latinWordRegex.allMatches(text).length;
      return cjkCount + latinCount;
    }

    // Replace each Latin word sequence with a single placeholder so "hello" counts as 1 word,
    // while every Chinese character and visible punctuation counts as 1 character.
    final normalized = text.replaceAll(_latinWordRegex, 'W');
    return _nonWhitespaceRegex.allMatches(normalized).length;
  }

  /// Compact badge display for bookshelf cards (e.g. "4.2万字", "1,860字").
  static String formatCompact(int wordCount) {
    if (wordCount >= 10000) {
      final wan = wordCount / 10000.0;
      return '${wan.toStringAsFixed(1)}万字';
    }
    return '${_withCommas(wordCount)}字';
  }

  static String _withCommas(int number) {
    final str = number.toString();
    final buf = StringBuffer();
    for (var i = 0; i < str.length; i++) {
      final fromRight = str.length - i;
      if (i > 0 && fromRight % 3 == 0) {
        buf.write(',');
      }
      buf.write(str[i]);
    }
    return buf.toString();
  }

  /// Friendly relative timestamp for bookshelf pills (e.g. "刚刚", "2小时前", "昨天", "12月24日").
  static String formatRelativeTime(DateTime updatedAt, {DateTime? now}) {
    final current = now ?? DateTime.now();
    final diff = current.difference(updatedAt);
    if (diff.inMinutes < 2) return '刚刚';
    if (diff.inMinutes < 60) return '${diff.inMinutes}分钟前';
    if (diff.inHours < 24 && updatedAt.day == current.day) {
      return '${diff.inHours}小时前';
    }
    final yesterday = current.subtract(const Duration(days: 1));
    if (updatedAt.year == yesterday.year &&
        updatedAt.month == yesterday.month &&
        updatedAt.day == yesterday.day) {
      return '昨天';
    }
    if (diff.inDays < 7) return '${diff.inDays}天前';
    if (updatedAt.year == current.year) {
      return '${updatedAt.month}月${updatedAt.day}日';
    }
    return '${updatedAt.year}/${updatedAt.month}/${updatedAt.day}';
  }
}
