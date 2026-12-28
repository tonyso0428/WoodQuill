import 'dart:convert';
import 'package:flutter/foundation.dart';

enum SerialStatus {
  ongoing('ongoing', '连载中'),
  completed('completed', '已完结'),
  draft('draft', '草稿箱');

  const SerialStatus(this.key, this.label);
  final String key;
  final String label;

  static SerialStatus fromKey(String? key) {
    return SerialStatus.values.firstWhere(
      (e) => e.key == key,
      orElse: () => SerialStatus.ongoing,
    );
  }
}

enum CodexCategory {
  character('character', '角色卡片', '人物小传、性格、关系与外貌细节'),
  world('world', '故事背景', '时代设定、社会规则、日常氛围与世界观'),
  location('location', '场景/地点', '重要城市、街角咖啡馆、房间陈设'),
  item('item', '物品/线索', '关键信物、伏笔道具、书信唱片'),
  outline('outline', '大纲/时间线', '分幕剧情节点、章节走向与伏笔表'),
  note('note', '灵感杂记', '对话片段、金句摘录与临时想法');

  const CodexCategory(this.key, this.label, this.hint);
  final String key;
  final String label;
  final String hint;

  static CodexCategory fromKey(String? key) {
    return CodexCategory.values.firstWhere(
      (e) => e.key == key,
      orElse: () => CodexCategory.note,
    );
  }

  /// Suggested lightweight pill keys when creating a fresh entry of this category.
  List<String> get suggestedAttributeKeys {
    switch (this) {
      case CodexCategory.character:
        return ['年龄', '职业/身份', '性格关键词', '常去的地方'];
      case CodexCategory.world:
        return ['时代/基调', '核心规则', '关键词'];
      case CodexCategory.location:
        return ['所属区域', '氛围特征', '出场章节'];
      case CodexCategory.item:
        return ['归属者', '外观特点', '伏笔作用'];
      case CodexCategory.outline:
        return ['阶段', '核心冲突', '目标字数'];
      case CodexCategory.note:
        return ['标签'];
    }
  }
}

/// Represents a single freely movable/scalable/rotatable image layer on the PPT-style cover canvas.
@immutable
class CoverLayer {
  const CoverLayer({
    required this.id,
    required this.imagePath,
    this.normX = 0.5,
    this.normY = 0.55,
    this.scale = 1.0,
    this.rotationRad = 0.0,
    this.zIndex = 0,
  });

  final String id;
  final String imagePath;
  final double normX;
  final double normY;
  final double scale;
  final double rotationRad;
  final int zIndex;

  CoverLayer copyWith({
    String? id,
    String? imagePath,
    double? normX,
    double? normY,
    double? scale,
    double? rotationRad,
    int? zIndex,
  }) {
    return CoverLayer(
      id: id ?? this.id,
      imagePath: imagePath ?? this.imagePath,
      normX: normX ?? this.normX,
      normY: normY ?? this.normY,
      scale: scale ?? this.scale,
      rotationRad: rotationRad ?? this.rotationRad,
      zIndex: zIndex ?? this.zIndex,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'imagePath': imagePath,
        'normX': normX,
        'normY': normY,
        'scale': scale,
        'rotationRad': rotationRad,
        'zIndex': zIndex,
      };

  factory CoverLayer.fromJson(Map<String, dynamic> json) {
    return CoverLayer(
      id: json['id'] as String? ?? '',
      imagePath: json['imagePath'] as String? ?? '',
      normX: (json['normX'] as num?)?.toDouble() ?? 0.5,
      normY: (json['normY'] as num?)?.toDouble() ?? 0.55,
      scale: (json['scale'] as num?)?.toDouble() ?? 1.0,
      rotationRad: (json['rotationRad'] as num?)?.toDouble() ?? 0.0,
      zIndex: (json['zIndex'] as num?)?.toInt() ?? 0,
    );
  }

  static List<CoverLayer> decodeList(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return const [];
    try {
      final list = jsonDecode(rawJson);
      if (list is! List) return const [];
      final parsed = list
          .whereType<Map<String, dynamic>>()
          .map(CoverLayer.fromJson)
          .toList();
      parsed.sort((a, b) => a.zIndex.compareTo(b.zIndex));
      return parsed;
    } catch (_) {
      return const [];
    }
  }

  static String encodeList(List<CoverLayer> layers) {
    return jsonEncode(layers.map((l) => l.toJson()).toList());
  }
}

@immutable
class CodexAttribute {
  const CodexAttribute({required this.key, required this.value});

  final String key;
  final String value;

  Map<String, dynamic> toJson() => {'key': key, 'value': value};

  factory CodexAttribute.fromJson(Map<String, dynamic> json) => CodexAttribute(
        key: json['key'] as String? ?? '',
        value: json['value'] as String? ?? '',
      );

  static List<CodexAttribute> decodeList(String? rawJson) {
    if (rawJson == null || rawJson.trim().isEmpty) return const [];
    try {
      final list = jsonDecode(rawJson);
      if (list is! List) return const [];
      return list
          .whereType<Map<String, dynamic>>()
          .map(CodexAttribute.fromJson)
          .where((e) => e.key.trim().isNotEmpty || e.value.trim().isNotEmpty)
          .toList();
    } catch (_) {
      return const [];
    }
  }

  static String encodeList(List<CodexAttribute> attrs) {
    return jsonEncode(attrs.map((e) => e.toJson()).toList());
  }
}

@immutable
class Book {
  const Book({
    required this.id,
    required this.title,
    this.authorName = '',
    this.synopsis = '',
    this.serialStatus = SerialStatus.ongoing,
    this.coverColorHex = '#94A8BA',
    this.coverTitleColorHex = '#FAF6F0',
    this.showTitleOnCover = true,
    this.fullCoverImagePath,
    this.coverLayers = const [],
    this.coverSnapshotPath,
    this.coverDominantColorHex,
    this.spineColorHex,
    this.spineImagePath,
    this.backCoverColorHex,
    this.backCoverImagePath,
    this.defaultFontFamily = 'sans',
    this.defaultFontSize = 16.5,
    this.totalWordCount = 0,
    this.sortOrder = 0,
    this.isArchived = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String title;
  final String authorName;
  final String synopsis;
  final SerialStatus serialStatus;
  final String coverColorHex;
  final String coverTitleColorHex;
  final bool showTitleOnCover;
  final String? fullCoverImagePath;
  final List<CoverLayer> coverLayers;
  final String? coverSnapshotPath;
  final String? coverDominantColorHex;
  final String? spineColorHex;
  final String? spineImagePath;
  final String? backCoverColorHex;
  final String? backCoverImagePath;
  final String defaultFontFamily;
  final double defaultFontSize;
  final int totalWordCount;
  final int sortOrder;
  final bool isArchived;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Effective base hex color for the 3D book spine:
  /// user custom spine color -> auto-extracted cover dominant color -> cover solid color.
  String get effectiveSpineColorHex =>
      spineColorHex ?? coverDominantColorHex ?? coverColorHex;

  /// Effective base hex color for the 3D back cover:
  /// user custom back cover color -> auto-extracted cover dominant color -> cover solid color.
  String get effectiveBackCoverColorHex =>
      backCoverColorHex ?? coverDominantColorHex ?? coverColorHex;

  Book copyWith({
    String? title,
    String? authorName,
    String? synopsis,
    SerialStatus? serialStatus,
    String? coverColorHex,
    String? coverTitleColorHex,
    bool? showTitleOnCover,
    String? fullCoverImagePath,
    bool clearFullCoverImage = false,
    List<CoverLayer>? coverLayers,
    String? coverSnapshotPath,
    bool clearCoverSnapshot = false,
    String? coverDominantColorHex,
    bool clearCoverDominantColor = false,
    String? spineColorHex,
    bool clearSpineColor = false,
    String? spineImagePath,
    bool clearSpineImage = false,
    String? backCoverColorHex,
    bool clearBackCoverColor = false,
    String? backCoverImagePath,
    bool clearBackCoverImage = false,
    String? defaultFontFamily,
    double? defaultFontSize,
    int? totalWordCount,
    int? sortOrder,
    bool? isArchived,
    DateTime? updatedAt,
  }) {
    return Book(
      id: id,
      title: title ?? this.title,
      authorName: authorName ?? this.authorName,
      synopsis: synopsis ?? this.synopsis,
      serialStatus: serialStatus ?? this.serialStatus,
      coverColorHex: coverColorHex ?? this.coverColorHex,
      coverTitleColorHex: coverTitleColorHex ?? this.coverTitleColorHex,
      showTitleOnCover: showTitleOnCover ?? this.showTitleOnCover,
      fullCoverImagePath: clearFullCoverImage
          ? null
          : (fullCoverImagePath ?? this.fullCoverImagePath),
      coverLayers: coverLayers ?? this.coverLayers,
      coverSnapshotPath: clearCoverSnapshot
          ? null
          : (coverSnapshotPath ?? this.coverSnapshotPath),
      coverDominantColorHex: clearCoverDominantColor
          ? null
          : (coverDominantColorHex ?? this.coverDominantColorHex),
      spineColorHex:
          clearSpineColor ? null : (spineColorHex ?? this.spineColorHex),
      spineImagePath:
          clearSpineImage ? null : (spineImagePath ?? this.spineImagePath),
      backCoverColorHex: clearBackCoverColor
          ? null
          : (backCoverColorHex ?? this.backCoverColorHex),
      backCoverImagePath: clearBackCoverImage
          ? null
          : (backCoverImagePath ?? this.backCoverImagePath),
      defaultFontFamily: defaultFontFamily ?? this.defaultFontFamily,
      defaultFontSize: defaultFontSize ?? this.defaultFontSize,
      totalWordCount: totalWordCount ?? this.totalWordCount,
      sortOrder: sortOrder ?? this.sortOrder,
      isArchived: isArchived ?? this.isArchived,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'title': title,
        'author_name': authorName,
        'synopsis': synopsis,
        'serial_status': serialStatus.key,
        'cover_color_hex': coverColorHex,
        'cover_title_color_hex': coverTitleColorHex,
        'show_title_on_cover': showTitleOnCover ? 1 : 0,
        'full_cover_image_path': fullCoverImagePath,
        'cover_layers_json': CoverLayer.encodeList(coverLayers),
        'cover_snapshot_path': coverSnapshotPath,
        'cover_dominant_color_hex': coverDominantColorHex,
        'spine_color_hex': spineColorHex,
        'spine_image_path': spineImagePath,
        'back_cover_color_hex': backCoverColorHex,
        'back_cover_image_path': backCoverImagePath,
        'default_font_family': defaultFontFamily,
        'default_font_size': defaultFontSize,
        'total_word_count': totalWordCount,
        'sort_order': sortOrder,
        'is_archived': isArchived ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory Book.fromDbMap(Map<String, dynamic> map) => Book(
        id: map['id'] as String,
        title: map['title'] as String? ?? '未命名故事',
        authorName: map['author_name'] as String? ?? '',
        synopsis: map['synopsis'] as String? ?? '',
        serialStatus: SerialStatus.fromKey(map['serial_status'] as String?),
        coverColorHex: map['cover_color_hex'] as String? ?? '#94A8BA',
        coverTitleColorHex: map['cover_title_color_hex'] as String? ?? '#FAF6F0',
        showTitleOnCover: (map['show_title_on_cover'] as int? ?? 1) == 1,
        fullCoverImagePath: map['full_cover_image_path'] as String?,
        coverLayers: CoverLayer.decodeList(map['cover_layers_json'] as String?),
        coverSnapshotPath: map['cover_snapshot_path'] as String?,
        coverDominantColorHex: map['cover_dominant_color_hex'] as String?,
        spineColorHex: map['spine_color_hex'] as String?,
        spineImagePath: map['spine_image_path'] as String?,
        backCoverColorHex: map['back_cover_color_hex'] as String?,
        backCoverImagePath: map['back_cover_image_path'] as String?,
        defaultFontFamily: map['default_font_family'] as String? ?? 'sans',
        defaultFontSize: (map['default_font_size'] as num?)?.toDouble() ?? 16.5,
        totalWordCount: (map['total_word_count'] as num?)?.toInt() ?? 0,
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
        isArchived: (map['is_archived'] as int? ?? 0) == 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as num?)?.toInt() ?? 0,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (map['updated_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

@immutable
class Volume {
  const Volume({
    required this.id,
    required this.bookId,
    required this.title,
    this.summary = '',
    this.sortOrder = 0,
    required this.createdAt,
  });

  final String id;
  final String bookId;
  final String title;
  final String summary;
  final int sortOrder;
  final DateTime createdAt;

  Volume copyWith({String? title, String? summary, int? sortOrder}) => Volume(
        id: id,
        bookId: bookId,
        title: title ?? this.title,
        summary: summary ?? this.summary,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt,
      );

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'book_id': bookId,
        'title': title,
        'summary': summary,
        'sort_order': sortOrder,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory Volume.fromDbMap(Map<String, dynamic> map) => Volume(
        id: map['id'] as String,
        bookId: map['book_id'] as String,
        title: map['title'] as String? ?? '第一卷',
        summary: map['summary'] as String? ?? '',
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

@immutable
class Chapter {
  const Chapter({
    required this.id,
    required this.bookId,
    this.volumeId,
    required this.title,
    this.contentDeltaJson = '[{"insert":"\\n"}]',
    this.plainText = '',
    this.wordCount = 0,
    this.isCompleted = false,
    this.sortOrder = 0,
    this.isDeleted = false,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String bookId;
  final String? volumeId;
  final String title;
  final String contentDeltaJson;
  final String plainText;
  final int wordCount;
  final bool isCompleted;
  final int sortOrder;
  final bool isDeleted;
  final DateTime createdAt;
  final DateTime updatedAt;

  Chapter copyWith({
    String? volumeId,
    bool clearVolumeId = false,
    String? title,
    String? contentDeltaJson,
    String? plainText,
    int? wordCount,
    bool? isCompleted,
    int? sortOrder,
    bool? isDeleted,
    DateTime? updatedAt,
  }) =>
      Chapter(
        id: id,
        bookId: bookId,
        volumeId: clearVolumeId ? null : (volumeId ?? this.volumeId),
        title: title ?? this.title,
        contentDeltaJson: contentDeltaJson ?? this.contentDeltaJson,
        plainText: plainText ?? this.plainText,
        wordCount: wordCount ?? this.wordCount,
        isCompleted: isCompleted ?? this.isCompleted,
        sortOrder: sortOrder ?? this.sortOrder,
        isDeleted: isDeleted ?? this.isDeleted,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'book_id': bookId,
        'volume_id': volumeId,
        'title': title,
        'content_delta_json': contentDeltaJson,
        'plain_text': plainText,
        'word_count': wordCount,
        'status': isCompleted ? 'completed' : 'draft',
        'sort_order': sortOrder,
        'is_deleted': isDeleted ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory Chapter.fromDbMap(Map<String, dynamic> map) => Chapter(
        id: map['id'] as String,
        bookId: map['book_id'] as String,
        volumeId: map['volume_id'] as String?,
        title: map['title'] as String? ?? '未命名章节',
        contentDeltaJson:
            map['content_delta_json'] as String? ?? '[{"insert":"\\n"}]',
        plainText: map['plain_text'] as String? ?? '',
        wordCount: (map['word_count'] as num?)?.toInt() ?? 0,
        isCompleted: (map['status'] as String?) == 'completed',
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
        isDeleted: (map['is_deleted'] as int? ?? 0) == 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as num?)?.toInt() ?? 0,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (map['updated_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

@immutable
class CodexEntry {
  const CodexEntry({
    required this.id,
    required this.bookId,
    required this.category,
    required this.title,
    this.subtitle = '',
    this.attributes = const [],
    this.contentDeltaJson = '[{"insert":"\\n"}]',
    this.plainText = '',
    this.isPinned = false,
    this.sortOrder = 0,
    this.parentId,
    this.graphX,
    this.graphY,
    required this.updatedAt,
  });

  final String id;
  final String bookId;
  final CodexCategory category;
  final String title;
  final String subtitle;
  final List<CodexAttribute> attributes;
  final String contentDeltaJson;
  final String plainText;
  final bool isPinned;
  final int sortOrder;
  final String? parentId;
  final double? graphX;
  final double? graphY;
  final DateTime updatedAt;

  CodexEntry copyWith({
    CodexCategory? category,
    String? title,
    String? subtitle,
    List<CodexAttribute>? attributes,
    String? contentDeltaJson,
    String? plainText,
    bool? isPinned,
    int? sortOrder,
    String? parentId,
    bool clearParentId = false,
    double? graphX,
    double? graphY,
    bool clearGraphPosition = false,
    DateTime? updatedAt,
  }) =>
      CodexEntry(
        id: id,
        bookId: bookId,
        category: category ?? this.category,
        title: title ?? this.title,
        subtitle: subtitle ?? this.subtitle,
        attributes: attributes ?? this.attributes,
        contentDeltaJson: contentDeltaJson ?? this.contentDeltaJson,
        plainText: plainText ?? this.plainText,
        isPinned: isPinned ?? this.isPinned,
        sortOrder: sortOrder ?? this.sortOrder,
        parentId: clearParentId ? null : (parentId ?? this.parentId),
        graphX: clearGraphPosition ? null : (graphX ?? this.graphX),
        graphY: clearGraphPosition ? null : (graphY ?? this.graphY),
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'book_id': bookId,
        'category': category.key,
        'title': title,
        'subtitle': subtitle,
        'attributes_json': CodexAttribute.encodeList(attributes),
        'content_delta_json': contentDeltaJson,
        'plain_text': plainText,
        'is_pinned': isPinned ? 1 : 0,
        'sort_order': sortOrder,
        'parent_id': parentId,
        'graph_x': graphX,
        'graph_y': graphY,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory CodexEntry.fromDbMap(Map<String, dynamic> map) => CodexEntry(
        id: map['id'] as String,
        bookId: map['book_id'] as String,
        category: CodexCategory.fromKey(map['category'] as String?),
        title: map['title'] as String? ?? '未命名设定',
        subtitle: map['subtitle'] as String? ?? '',
        attributes: CodexAttribute.decodeList(map['attributes_json'] as String?),
        contentDeltaJson:
            map['content_delta_json'] as String? ?? '[{"insert":"\\n"}]',
        plainText: map['plain_text'] as String? ?? '',
        isPinned: (map['is_pinned'] as int? ?? 0) == 1,
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
        parentId: map['parent_id'] as String?,
        graphX: (map['graph_x'] as num?)?.toDouble(),
        graphY: (map['graph_y'] as num?)?.toDouble(),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (map['updated_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

@immutable
class CharacterRelation {
  const CharacterRelation({
    required this.id,
    required this.bookId,
    required this.sourceEntryId,
    required this.targetEntryId,
    required this.label,
    this.colorHex = '#9C7A5B',
    this.isBidirectional = false,
    required this.createdAt,
  });

  final String id;
  final String bookId;
  final String sourceEntryId;
  final String targetEntryId;
  final String label;
  final String colorHex;
  final bool isBidirectional;
  final DateTime createdAt;

  CharacterRelation copyWith({
    String? sourceEntryId,
    String? targetEntryId,
    String? label,
    String? colorHex,
    bool? isBidirectional,
  }) =>
      CharacterRelation(
        id: id,
        bookId: bookId,
        sourceEntryId: sourceEntryId ?? this.sourceEntryId,
        targetEntryId: targetEntryId ?? this.targetEntryId,
        label: label ?? this.label,
        colorHex: colorHex ?? this.colorHex,
        isBidirectional: isBidirectional ?? this.isBidirectional,
        createdAt: createdAt,
      );

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'book_id': bookId,
        'source_entry_id': sourceEntryId,
        'target_entry_id': targetEntryId,
        'label': label,
        'color_hex': colorHex,
        'is_bidirectional': isBidirectional ? 1 : 0,
        'created_at': createdAt.millisecondsSinceEpoch,
      };

  factory CharacterRelation.fromDbMap(Map<String, dynamic> map) =>
      CharacterRelation(
        id: map['id'] as String,
        bookId: map['book_id'] as String,
        sourceEntryId: map['source_entry_id'] as String,
        targetEntryId: map['target_entry_id'] as String,
        label: map['label'] as String? ?? '相关',
        colorHex: map['color_hex'] as String? ?? '#9C7A5B',
        isBidirectional: (map['is_bidirectional'] as int? ?? 0) == 1,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

@immutable
class ChapterSnapshot {
  const ChapterSnapshot({
    required this.id,
    required this.chapterId,
    required this.contentDeltaJson,
    required this.plainText,
    required this.wordCount,
    required this.triggerType,
    required this.createdAt,
  });

  final int id;
  final String chapterId;
  final String contentDeltaJson;
  final String plainText;
  final int wordCount;
  final String triggerType;
  final DateTime createdAt;

  factory ChapterSnapshot.fromDbMap(Map<String, dynamic> map) => ChapterSnapshot(
        id: (map['id'] as num).toInt(),
        chapterId: map['chapter_id'] as String,
        contentDeltaJson: map['content_delta_json'] as String? ?? '',
        plainText: map['plain_text'] as String? ?? '',
        wordCount: (map['word_count'] as num?)?.toInt() ?? 0,
        triggerType: map['trigger_type'] as String? ?? 'auto',
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

@immutable
class QuickNote {
  const QuickNote({
    required this.id,
    required this.content,
    this.tag = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String content;
  final String tag;
  final DateTime createdAt;
  final DateTime updatedAt;

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'content': content,
        'tag': tag,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory QuickNote.fromDbMap(Map<String, dynamic> map) => QuickNote(
        id: map['id'] as String,
        content: map['content'] as String? ?? '',
        tag: map['tag'] as String? ?? '',
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as num?)?.toInt() ?? 0,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (map['updated_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

@immutable
class DailyStat {
  const DailyStat({
    required this.dateStr,
    required this.netWords,
  });

  final String dateStr;
  final int netWords;
}

@immutable
class SearchHit {
  const SearchHit({
    required this.type, // 'chapter' | 'codex'
    required this.bookId,
    required this.bookTitle,
    required this.targetId,
    required this.title,
    required this.snippet,
    this.categoryLabel,
  });

  final String type;
  final String bookId;
  final String bookTitle;
  final String targetId;
  final String title;
  final String snippet;
  final String? categoryLabel;
}

@immutable
class ClipboxItem {
  const ClipboxItem({
    required this.id,
    required this.bookId,
    this.chapterId,
    required this.contentDeltaJson,
    required this.plainText,
    this.isPinned = false,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String bookId;
  final String? chapterId;
  final String contentDeltaJson;
  final String plainText;
  final bool isPinned;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;

  ClipboxItem copyWith({
    String? chapterId,
    bool clearChapterId = false,
    String? contentDeltaJson,
    String? plainText,
    bool? isPinned,
    int? sortOrder,
    DateTime? updatedAt,
  }) =>
      ClipboxItem(
        id: id,
        bookId: bookId,
        chapterId: clearChapterId ? null : (chapterId ?? this.chapterId),
        contentDeltaJson: contentDeltaJson ?? this.contentDeltaJson,
        plainText: plainText ?? this.plainText,
        isPinned: isPinned ?? this.isPinned,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'book_id': bookId,
        'chapter_id': chapterId,
        'content_delta_json': contentDeltaJson,
        'plain_text': plainText,
        'is_pinned': isPinned ? 1 : 0,
        'sort_order': sortOrder,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory ClipboxItem.fromDbMap(Map<String, dynamic> map) => ClipboxItem(
        id: map['id'] as String,
        bookId: map['book_id'] as String,
        chapterId: map['chapter_id'] as String?,
        contentDeltaJson:
            map['content_delta_json'] as String? ?? '[{"insert":"\\n"}]',
        plainText: map['plain_text'] as String? ?? '',
        isPinned: (map['is_pinned'] as int? ?? 0) == 1,
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as num?)?.toInt() ?? 0,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (map['updated_at'] as num?)?.toInt() ?? 0,
        ),
      );
}

@immutable
class ChapterVersion {
  const ChapterVersion({
    required this.id,
    required this.chapterId,
    required this.name,
    required this.contentDeltaJson,
    required this.plainText,
    this.wordCount = 0,
    this.isActive = false,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String chapterId;
  final String name;
  final String contentDeltaJson;
  final String plainText;
  final int wordCount;
  final bool isActive;
  final int sortOrder;
  final DateTime createdAt;
  final DateTime updatedAt;

  ChapterVersion copyWith({
    String? name,
    String? contentDeltaJson,
    String? plainText,
    int? wordCount,
    bool? isActive,
    int? sortOrder,
    DateTime? updatedAt,
  }) =>
      ChapterVersion(
        id: id,
        chapterId: chapterId,
        name: name ?? this.name,
        contentDeltaJson: contentDeltaJson ?? this.contentDeltaJson,
        plainText: plainText ?? this.plainText,
        wordCount: wordCount ?? this.wordCount,
        isActive: isActive ?? this.isActive,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toDbMap() => {
        'id': id,
        'chapter_id': chapterId,
        'name': name,
        'content_delta_json': contentDeltaJson,
        'plain_text': plainText,
        'word_count': wordCount,
        'is_active': isActive ? 1 : 0,
        'sort_order': sortOrder,
        'created_at': createdAt.millisecondsSinceEpoch,
        'updated_at': updatedAt.millisecondsSinceEpoch,
      };

  factory ChapterVersion.fromDbMap(Map<String, dynamic> map) => ChapterVersion(
        id: map['id'] as String,
        chapterId: map['chapter_id'] as String,
        name: map['name'] as String? ?? '版本',
        contentDeltaJson:
            map['content_delta_json'] as String? ?? '[{"insert":"\\n"}]',
        plainText: map['plain_text'] as String? ?? '',
        wordCount: (map['word_count'] as num?)?.toInt() ?? 0,
        isActive: (map['is_active'] as int? ?? 0) == 1,
        sortOrder: (map['sort_order'] as num?)?.toInt() ?? 0,
        createdAt: DateTime.fromMillisecondsSinceEpoch(
          (map['created_at'] as num?)?.toInt() ?? 0,
        ),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(
          (map['updated_at'] as num?)?.toInt() ?? 0,
        ),
      );
}
