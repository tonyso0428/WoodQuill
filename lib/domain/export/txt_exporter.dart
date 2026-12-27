import 'dart:convert';
import 'dart:typed_data';
import '../models/entities.dart';
import 'export_models.dart';

class TxtBookExporter {
  static Uint8List exportBytes(BookExportPayload payload) {
    final content = exportString(payload);
    // Include UTF-8 BOM so Windows Notepad / WPS detect Chinese encoding cleanly
    final bom = [0xEF, 0xBB, 0xBF];
    return Uint8List.fromList([...bom, ...utf8.encode(content)]);
  }

  static String exportString(BookExportPayload payload) {
    final buf = StringBuffer();
    final book = payload.book;
    final opts = payload.options;

    if (opts.includeCoverAndSynopsis) {
      buf.writeln('《${book.title}》');
      if (book.authorName.trim().isNotEmpty) {
        buf.writeln('作者：${book.authorName.trim()}');
      }
      buf.writeln('总字数：${book.totalWordCount} 字');
      if (book.synopsis.trim().isNotEmpty) {
        buf.writeln('\n【作品简介】');
        buf.writeln('　　${book.synopsis.trim()}');
      }
      buf.writeln('\n========================================\n');
    }

    final codex = payload.includedCodex;
    if (codex.isNotEmpty) {
      buf.writeln('【故事设定本】\n');
      for (final cat in CodexCategory.values) {
        final items = codex.where((e) => e.category == cat).toList();
        if (items.isEmpty) continue;
        buf.writeln('── ${cat.label} ──\n');
        for (final entry in items) {
          buf.write('■ ${entry.title}');
          if (entry.subtitle.trim().isNotEmpty) {
            buf.write('（${entry.subtitle.trim()}）');
          }
          buf.writeln();
          for (final attr in entry.attributes) {
            if (attr.key.trim().isEmpty && attr.value.trim().isEmpty) continue;
            buf.writeln('  · ${attr.key}：${attr.value}');
          }
          if (entry.plainText.trim().isNotEmpty) {
            for (final line in entry.plainText.split('\n')) {
              final trimmed = line.trim();
              if (trimmed.isEmpty) continue;
              buf.writeln('　　$trimmed');
            }
          }
          buf.writeln();
        }
      }
      buf.writeln('========================================\n');
    }

    final chapters = payload.includedChapters;
    final volumeMap = {for (final v in payload.volumes) v.id: v};
    String? lastVolumeId;

    for (final ch in chapters) {
      if (ch.volumeId != null && ch.volumeId != lastVolumeId) {
        final vol = volumeMap[ch.volumeId];
        if (vol != null) {
          buf.writeln('\n========== ${vol.title} ==========');
          if (vol.summary.trim().isNotEmpty) {
            buf.writeln('（${vol.summary.trim()}）');
          }
          buf.writeln();
        }
        lastVolumeId = ch.volumeId;
      }

      buf.writeln(ch.title);
      buf.writeln();
      for (final line in ch.plainText.split('\n')) {
        final trimmed = line.trim();
        if (trimmed.isEmpty) continue;
        final needsIndent = !trimmed.startsWith('　　');
        buf.writeln(needsIndent ? '　　$trimmed' : trimmed);
        buf.writeln();
      }
      buf.writeln();
    }

    return buf.toString();
  }
}
