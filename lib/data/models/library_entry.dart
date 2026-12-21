import 'dart:convert';

/// 设定资料库条目（人物角色卡 / 世界观设定 / 灵感素材 / 剧情时间线）
///
/// [fields] 存放类型专属的结构化字段（JSON 序列化到数据库）。
/// 例如：
///   人物：role / gender / age / appearance / personality / relationships
///   世界观：category
///   时间线：time / location / characters
class LibraryEntry {
  final int? id;
  final String? uuid;
  final String userId;
  final String type;
  final String title;
  final String content;
  final Map<String, dynamic> fields;
  final int color;
  final bool isFavorite;
  final int sortOrder;
  final int? documentId; // 归属的书（null = 全局资料库）
  final String createdAt;
  final String updatedAt;

  LibraryEntry({
    this.id,
    this.uuid,
    required this.userId,
    required this.type,
    required this.title,
    this.content = '',
    Map<String, dynamic>? fields,
    this.color = 0xFF2F5D50,
    this.isFavorite = false,
    this.sortOrder = 0,
    this.documentId,
    required this.createdAt,
    required this.updatedAt,
  }) : fields = fields ?? <String, dynamic>{};

  String field(String key) => (fields[key] ?? '').toString();

  LibraryEntry copyWith({
    int? id,
    String? uuid,
    String? userId,
    String? type,
    String? title,
    String? content,
    Map<String, dynamic>? fields,
    int? color,
    bool? isFavorite,
    int? sortOrder,
    int? documentId,
    bool clearDocument = false,
    String? createdAt,
    String? updatedAt,
  }) =>
      LibraryEntry(
        id: id ?? this.id,
        uuid: uuid ?? this.uuid,
        userId: userId ?? this.userId,
        type: type ?? this.type,
        title: title ?? this.title,
        content: content ?? this.content,
        fields: fields ?? this.fields,
        color: color ?? this.color,
        isFavorite: isFavorite ?? this.isFavorite,
        sortOrder: sortOrder ?? this.sortOrder,
        documentId: clearDocument ? null : (documentId ?? this.documentId),
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'uuid': uuid,
        'user_id': userId,
        'type': type,
        'title': title,
        'content': content,
        'fields': jsonEncode(fields),
        'color': color,
        'is_favorite': isFavorite ? 1 : 0,
        'sort_order': sortOrder,
        'document_id': documentId,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory LibraryEntry.fromMap(Map<String, dynamic> m) {
    Map<String, dynamic> parsed = <String, dynamic>{};
    final raw = m['fields'];
    if (raw is String && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is Map) parsed = Map<String, dynamic>.from(decoded);
      } catch (_) {}
    } else if (raw is Map) {
      parsed = Map<String, dynamic>.from(raw);
    }
    return LibraryEntry(
      id: m['id'] as int?,
      uuid: m['uuid'] as String?,
      userId: m['user_id'] as String,
      type: m['type'] as String,
      title: m['title'] as String,
      content: (m['content'] as String?) ?? '',
      fields: parsed,
      color: m['color'] as int? ?? 0xFF2F5D50,
      isFavorite: (m['is_favorite'] as int? ?? 0) == 1,
      sortOrder: m['sort_order'] as int? ?? 0,
      documentId: m['document_id'] as int?,
      createdAt: m['created_at'] as String,
      updatedAt: (m['updated_at'] as String?) ?? m['created_at'] as String,
    );
  }

  Map<String, dynamic> toRemote({String? documentUuid}) => {
        'id': uuid,
        'user_id': userId,
        'type': type,
        'title': title,
        'content': content,
        'fields': fields,
        'color': color,
        'is_favorite': isFavorite,
        'sort_order': sortOrder,
        'document_id': documentUuid,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };
}
