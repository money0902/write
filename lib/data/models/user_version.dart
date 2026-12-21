/// 版本快照
class DocumentVersion {
  final int? id;
  final String? uuid;
  final String userId;
  final int documentId;
  final int? chapterId;
  final String title;
  final String content;
  final int wordCount;
  final String reason;
  final String createdAt;

  DocumentVersion({
    this.id,
    this.uuid,
    required this.userId,
    required this.documentId,
    this.chapterId,
    required this.title,
    required this.content,
    this.wordCount = 0,
    this.reason = '手动保存',
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'uuid': uuid,
        'user_id': userId,
        'document_id': documentId,
        'chapter_id': chapterId,
        'title': title,
        'content': content,
        'word_count': wordCount,
        'reason': reason,
        'created_at': createdAt,
      };

  factory DocumentVersion.fromMap(Map<String, dynamic> m) => DocumentVersion(
        id: m['id'] as int?,
        uuid: m['uuid'] as String?,
        userId: m['user_id'] as String,
        documentId: m['document_id'] as int,
        chapterId: m['chapter_id'] as int?,
        title: m['title'] as String,
        content: m['content'] as String? ?? '',
        wordCount: m['word_count'] as int? ?? 0,
        reason: m['reason'] as String? ?? '手动保存',
        createdAt: m['created_at'] as String,
      );

  Map<String, dynamic> toRemote(
          {required String documentUuid, String? chapterUuid}) =>
      {
        'id': uuid,
        'user_id': userId,
        'document_id': documentUuid,
        'chapter_id': chapterUuid,
        'title': title,
        'content': content,
        'word_count': wordCount,
        'reason': reason,
        'created_at': createdAt,
      };
}
