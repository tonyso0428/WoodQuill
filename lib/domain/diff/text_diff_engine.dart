import 'package:flutter/foundation.dart';

enum DiffSegmentKind { equal, added, removed }

@immutable
class InlineDiffSegment {
  const InlineDiffSegment({
    required this.kind,
    required this.text,
  });

  final DiffSegmentKind kind;
  final String text;
}

enum ParagraphDiffKind { equal, added, removed, modified }

@immutable
class ParagraphDiffBlock {
  const ParagraphDiffBlock({
    required this.kind,
    required this.segments,
    required this.rawTargetText,
  });

  final ParagraphDiffKind kind;
  final List<InlineDiffSegment> segments;
  /// Clean plain text of this paragraph from the target (or base if removed) version,
  /// ready for one-tap stashing into Clipbox.
  final String rawTargetText;
}

@immutable
class TextDiffResult {
  const TextDiffResult({
    required this.blocks,
    required this.addedChars,
    required this.removedChars,
    required this.changedBlockCount,
  });

  final List<ParagraphDiffBlock> blocks;
  final int addedChars;
  final int removedChars;
  final int changedBlockCount;
}

/// Offline paragraph + character-level LCS Diff Engine for comparing Chapter Versions.
class TextDiffEngine {
  static TextDiffResult compare(String baseText, String targetText) {
    final baseParas = _splitParagraphs(baseText);
    final targetParas = _splitParagraphs(targetText);

    final rawOps = _lcsDiff(baseParas, targetParas);

    // Pair adjacent removed + added paragraphs into rich inline-diff modified blocks
    final blocks = <ParagraphDiffBlock>[];
    var addedChars = 0;
    var removedChars = 0;
    var changedCount = 0;

    var i = 0;
    while (i < rawOps.length) {
      final op = rawOps[i];
      if (op.kind == DiffSegmentKind.equal) {
        blocks.add(
          ParagraphDiffBlock(
            kind: ParagraphDiffKind.equal,
            segments: [InlineDiffSegment(kind: DiffSegmentKind.equal, text: op.item)],
            rawTargetText: op.item,
          ),
        );
        i++;
        continue;
      }

      // Collect contiguous removed and added runs to pair 1-to-1 as inline diffs
      final removedGroup = <String>[];
      final addedGroup = <String>[];
      while (i < rawOps.length && rawOps[i].kind != DiffSegmentKind.equal) {
        if (rawOps[i].kind == DiffSegmentKind.removed) {
          removedGroup.add(rawOps[i].item);
        } else {
          addedGroup.add(rawOps[i].item);
        }
        i++;
      }

      final pairCount = removedGroup.length < addedGroup.length
          ? removedGroup.length
          : addedGroup.length;

      for (var p = 0; p < pairCount; p++) {
        final inlineSegs = _inlineDiff(removedGroup[p], addedGroup[p]);
        for (final s in inlineSegs) {
          if (s.kind == DiffSegmentKind.added) addedChars += s.text.length;
          if (s.kind == DiffSegmentKind.removed) removedChars += s.text.length;
        }
        changedCount++;
        blocks.add(
          ParagraphDiffBlock(
            kind: ParagraphDiffKind.modified,
            segments: inlineSegs,
            rawTargetText: addedGroup[p],
          ),
        );
      }

      for (var r = pairCount; r < removedGroup.length; r++) {
        removedChars += removedGroup[r].length;
        changedCount++;
        blocks.add(
          ParagraphDiffBlock(
            kind: ParagraphDiffKind.removed,
            segments: [
              InlineDiffSegment(kind: DiffSegmentKind.removed, text: removedGroup[r]),
            ],
            rawTargetText: removedGroup[r],
          ),
        );
      }

      for (var a = pairCount; a < addedGroup.length; a++) {
        addedChars += addedGroup[a].length;
        changedCount++;
        blocks.add(
          ParagraphDiffBlock(
            kind: ParagraphDiffKind.added,
            segments: [
              InlineDiffSegment(kind: DiffSegmentKind.added, text: addedGroup[a]),
            ],
            rawTargetText: addedGroup[a],
          ),
        );
      }
    }

    return TextDiffResult(
      blocks: blocks,
      addedChars: addedChars,
      removedChars: removedChars,
      changedBlockCount: changedCount,
    );
  }

  static List<String> _splitParagraphs(String text) {
    return text
        .replaceAll('\r\n', '\n')
        .replaceAll('\r', '\n')
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
  }

  static List<InlineDiffSegment> _inlineDiff(String oldStr, String newStr) {
    // Strip common prefix/suffix first to keep LCS DP matrix super fast even for long paragraphs
    var prefix = 0;
    final minLen = oldStr.length < newStr.length ? oldStr.length : newStr.length;
    while (prefix < minLen && oldStr.codeUnitAt(prefix) == newStr.codeUnitAt(prefix)) {
      prefix++;
    }

    var oldEnd = oldStr.length;
    var newEnd = newStr.length;
    while (oldEnd > prefix &&
        newEnd > prefix &&
        oldStr.codeUnitAt(oldEnd - 1) == newStr.codeUnitAt(newEnd - 1)) {
      oldEnd--;
      newEnd--;
    }

    final result = <InlineDiffSegment>[];
    if (prefix > 0) {
      result.add(
        InlineDiffSegment(
          kind: DiffSegmentKind.equal,
          text: oldStr.substring(0, prefix),
        ),
      );
    }

    final midOld = oldStr.substring(prefix, oldEnd);
    final midNew = newStr.substring(prefix, newEnd);

    if (midOld.isEmpty && midNew.isNotEmpty) {
      result.add(InlineDiffSegment(kind: DiffSegmentKind.added, text: midNew));
    } else if (midNew.isEmpty && midOld.isNotEmpty) {
      result.add(InlineDiffSegment(kind: DiffSegmentKind.removed, text: midOld));
    } else if (midOld.isNotEmpty && midNew.isNotEmpty) {
      // Bound DP cell count for extreme 2000+ char single-paragraph diffs
      if (midOld.length * midNew.length <= 160000) {
        final oldChars = midOld.split('');
        final newChars = midNew.split('');
        final charOps = _lcsDiff(oldChars, newChars);
        for (final op in charOps) {
          if (result.isNotEmpty && result.last.kind == op.kind) {
            result[result.length - 1] = InlineDiffSegment(
              kind: op.kind,
              text: result.last.text + op.item,
            );
          } else {
            result.add(InlineDiffSegment(kind: op.kind, text: op.item));
          }
        }
      } else {
        result.add(InlineDiffSegment(kind: DiffSegmentKind.removed, text: midOld));
        result.add(InlineDiffSegment(kind: DiffSegmentKind.added, text: midNew));
      }
    }

    if (oldEnd < oldStr.length) {
      result.add(
        InlineDiffSegment(
          kind: DiffSegmentKind.equal,
          text: oldStr.substring(oldEnd),
        ),
      );
    }

    return _coalesceSegments(result);
  }

  static List<InlineDiffSegment> _coalesceSegments(List<InlineDiffSegment> segs) {
    final out = <InlineDiffSegment>[];
    for (final s in segs) {
      if (s.text.isEmpty) continue;
      if (out.isNotEmpty && out.last.kind == s.kind) {
        out[out.length - 1] =
            InlineDiffSegment(kind: s.kind, text: out.last.text + s.text);
      } else {
        out.add(s);
      }
    }
    return out;
  }

  static List<({DiffSegmentKind kind, String item})> _lcsDiff(
    List<String> a,
    List<String> b,
  ) {
    final n = a.length;
    final m = b.length;
    final dp = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));

    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        if (a[i] == b[j]) {
          dp[i][j] = dp[i + 1][j + 1] + 1;
        } else {
          dp[i][j] = dp[i + 1][j] >= dp[i][j + 1] ? dp[i + 1][j] : dp[i][j + 1];
        }
      }
    }

    final ops = <({DiffSegmentKind kind, String item})>[];
    var i = 0;
    var j = 0;
    while (i < n && j < m) {
      if (a[i] == b[j]) {
        ops.add((kind: DiffSegmentKind.equal, item: a[i]));
        i++;
        j++;
      } else if (dp[i + 1][j] >= dp[i][j + 1]) {
        ops.add((kind: DiffSegmentKind.removed, item: a[i]));
        i++;
      } else {
        ops.add((kind: DiffSegmentKind.added, item: b[j]));
        j++;
      }
    }
    while (i < n) {
      ops.add((kind: DiffSegmentKind.removed, item: a[i++]));
    }
    while (j < m) {
      ops.add((kind: DiffSegmentKind.added, item: b[j++]));
    }
    return ops;
  }
}
