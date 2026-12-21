import '../../core/constants/app_constants.dart';

/// 卷
class Volume {
  final int? id;
  final String? uuid;
  final String userId;
  final int documentId;
  final String title;
  final int sortOrder;
  final String createdAt;
  final String updatedAt;

  Volume({
    this.id,
    this.uuid,
    required this.userId,
    required this.documentId,
    required this.title,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  Volume copyWith({
    int? id,
    String? uuid,
    String? userId,
    int? documentId,
    String? title,
    int? sortOrder,
    String? createdAt,
    String? updatedAt,
  }) =>
      Volume(
        id: id ?? this.id,
        uuid: uuid ?? this.uuid,
        userId: userId ?? this.userId,
        documentId: documentId ?? this.documentId,
        title: title ?? this.title,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'uuid': uuid,
        'user_id': userId,
        'document_id': documentId,
        'title': title,
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory Volume.fromMap(Map<String, dynamic> m) => Volume(
        id: m['id'] as int?,
        uuid: m['uuid'] as String?,
        userId: m['user_id'] as String,
        documentId: m['document_id'] as int,
        title: m['title'] as String,
        sortOrder: m['sort_order'] as int? ?? 0,
        createdAt: m['created_at'] as String,
        updatedAt: m['updated_at'] as String? ?? m['created_at'] as String,
      );

  Map<String, dynamic> toRemote({required String documentUuid}) => {
        'id': uuid,
        'user_id': userId,
        'document_id': documentUuid,
        'title': title,
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };
}

/// 章节
class Chapter {
  final int? id;
  final String? uuid;
  final String userId;
  final int documentId;
  final int? volumeId;
  final String title;
  final String content;
  final int wordCount;
  final int sortOrder;
  final String status; // draft | done | published
  final String createdAt;
  final String updatedAt;

  Chapter({
    this.id,
    this.uuid,
    required this.userId,
    required this.documentId,
    this.volumeId,
    required this.title,
    this.content = '',
    this.wordCount = 0,
    this.sortOrder = 0,
    this.status = AppConstants.chapterDraft,
    required this.createdAt,
    required this.updatedAt,
  });

  Chapter copyWith({
    int? id,
    String? uuid,
    String? userId,
    int? documentId,
    int? volumeId,
    bool clearVolume = false,
    String? title,
    String? content,
    int? wordCount,
    int? sortOrder,
    String? status,
    String? createdAt,
    String? updatedAt,
  }) =>
      Chapter(
        id: id ?? this.id,
        uuid: uuid ?? this.uuid,
        userId: userId ?? this.userId,
        documentId: documentId ?? this.documentId,
        volumeId: clearVolume ? null : (volumeId ?? this.volumeId),
        title: title ?? this.title,
        content: content ?? this.content,
        wordCount: wordCount ?? this.wordCount,
        sortOrder: sortOrder ?? this.sortOrder,
        status: status ?? this.status,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'uuid': uuid,
        'user_id': userId,
        'document_id': documentId,
        'volume_id': volumeId,
        'title': title,
        'content': content,
        'word_count': wordCount,
        'sort_order': sortOrder,
        'status': status,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory Chapter.fromMap(Map<String, dynamic> m) => Chapter(
        id: m['id'] as int?,
        uuid: m['uuid'] as String?,
        userId: m['user_id'] as String,
        documentId: m['document_id'] as int,
        volumeId: m['volume_id'] as int?,
        title: m['title'] as String,
        content: m['content'] as String? ?? '',
        wordCount: m['word_count'] as int? ?? 0,
        sortOrder: m['sort_order'] as int? ?? 0,
        status: m['status'] as String? ?? AppConstants.chapterDraft,
        createdAt: m['created_at'] as String,
        updatedAt: m['updated_at'] as String? ?? m['created_at'] as String,
      );

  Map<String, dynamic> toRemote(
          {required String documentUuid, String? volumeUuid}) =>
      {
        'id': uuid,
        'user_id': userId,
        'document_id': documentUuid,
        'volume_id': volumeUuid,
        'title': title,
        'content': content,
        'word_count': wordCount,
        'sort_order': sortOrder,
        'status': status,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };
}
