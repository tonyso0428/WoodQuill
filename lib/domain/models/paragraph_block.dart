import 'package:flutter/foundation.dart';
import 'rich_text_models.dart';

/// Represents a single movable paragraph card preserving every character's exact [RichRunStyle].
@immutable
class ParagraphBlock {
  const ParagraphBlock({
    required this.id,
    required this.runs,
  });

  final String id;
  final List<RichTextRun> runs;

  String get plainText => runs.map((r) => r.text).join();

  ParagraphBlock copyWith({
    String? id,
    List<RichTextRun>? runs,
  }) {
    return ParagraphBlock(
      id: id ?? this.id,
      runs: runs ?? this.runs,
    );
  }
}

class ParagraphBlockConverter {
  /// Splits a [RichDocument] into discrete non-empty [ParagraphBlock]s while
  /// losslessly preserving bold, italic, underline, colors, highlights, font family, and font size.
  static List<ParagraphBlock> slice(RichDocument doc) {
    final blocks = <ParagraphBlock>[];
    var currentRuns = <RichTextRun>[];
    var seq = 0;

    void flush() {
      final coalesced = RichDocument.coalesce(currentRuns);
      final plain = coalesced.map((e) => e.text).join();
      if (plain.trim().isNotEmpty) {
        blocks.add(ParagraphBlock(id: 'p_${seq++}', runs: coalesced));
      }
      currentRuns = <RichTextRun>[];
    }

    for (final run in doc.runs) {
      final parts = run.text.split('\n');
      for (var i = 0; i < parts.length; i++) {
        final seg = parts[i];
        if (seg.isNotEmpty) {
          currentRuns.add(RichTextRun(text: seg, style: run.style));
        }
        if (i < parts.length - 1) {
          flush();
        }
      }
    }
    flush();

    return blocks;
  }

  /// Reassembles reordered [ParagraphBlock]s back into a clean continuous [RichDocument].
  static RichDocument reassemble(
    List<ParagraphBlock> blocks, {
    String separator = '\n\n',
  }) {
    final allRuns = <RichTextRun>[];
    for (var i = 0; i < blocks.length; i++) {
      if (i > 0) {
        allRuns.add(RichTextRun(text: separator));
      }
      allRuns.addAll(blocks[i].runs);
    }
    return RichDocument(allRuns);
  }
}
