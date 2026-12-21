import '../../core/constants/app_constants.dart';

/// 文稿 / 作品 模型
class Document {
  final int? id;
  final String? uuid;
  final String userId;
  final String title;
  final String structure; // flat | chaptered
  final String docType; // novel | essay | general
  final int? categoryId;
  final String? cover;
  final String summary;
  final String genre; // 题材（玄幻 / 仙侠 / …）
  final String status; // draft | serial | completed
  final int targetWords;
  final int dailyGoal; // 每日码字目标（0 = 不设）
  final String content; // flat 结构的正文
  final bool isFavorite;
  final bool isDeleted;
  final int wordCount;
  final int sortOrder;
  final String createdAt;
  final String updatedAt;

  Document({
    this.id,
    this.uuid,
    required this.userId,
    required this.title,
    this.structure = AppConstants.structureFlat,
    this.docType = AppConstants.docTypeGeneral,
    this.categoryId,
    this.cover,
    this.summary = '',
    this.genre = '',
    this.status = AppConstants.statusDraft,
    this.targetWords = 0,
    this.dailyGoal = 0,
    this.content = '',
    this.isFavorite = false,
    this.isDeleted = false,
    this.wordCount = 0,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  bool get isChaptered => structure == AppConstants.structureChaptered;

  Document copyWith({
    int? id,
    String? uuid,
    String? userId,
    String? title,
    String? structure,
    String? docType,
    int? categoryId,
    bool clearCategory = false,
    String? cover,
    String? summary,
    String? genre,
    String? status,
    int? targetWords,
    int? dailyGoal,
    String? content,
    bool? isFavorite,
    bool? isDeleted,
    int? wordCount,
    int? sortOrder,
    String? createdAt,
    String? updatedAt,
  }) {
    return Document(
      id: id ?? this.id,
      uuid: uuid ?? this.uuid,
      userId: userId ?? this.userId,
      title: title ?? this.title,
      structure: structure ?? this.structure,
      docType: docType ?? this.docType,
      categoryId: clearCategory ? null : (categoryId ?? this.categoryId),
      cover: cover ?? this.cover,
      summary: summary ?? this.summary,
      genre: genre ?? this.genre,
      status: status ?? this.status,
      targetWords: targetWords ?? this.targetWords,
      dailyGoal: dailyGoal ?? this.dailyGoal,
      content: content ?? this.content,
      isFavorite: isFavorite ?? this.isFavorite,
      isDeleted: isDeleted ?? this.isDeleted,
      wordCount: wordCount ?? this.wordCount,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'uuid': uuid,
        'user_id': userId,
        'title': title,
        'structure': structure,
        'doc_type': docType,
        'category_id': categoryId,
        'cover': cover,
        'summary': summary,
        'genre': genre,
        'status': status,
        'target_words': targetWords,
        'daily_goal': dailyGoal,
        'content': content,
        'is_favorite': isFavorite ? 1 : 0,
        'is_deleted': isDeleted ? 1 : 0,
        'word_count': wordCount,
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory Document.fromMap(Map<String, dynamic> m) => Document(
        id: m['id'] as int?,
        uuid: m['uuid'] as String?,
        userId: m['user_id'] as String,
        title: m['title'] as String,
        structure: m['structure'] as String? ?? AppConstants.structureFlat,
        docType: m['doc_type'] as String? ?? AppConstants.docTypeGeneral,
        categoryId: m['category_id'] as int?,
        cover: m['cover'] as String?,
        summary: m['summary'] as String? ?? '',
        genre: m['genre'] as String? ?? '',
        status: m['status'] as String? ?? AppConstants.statusDraft,
        targetWords: m['target_words'] as int? ?? 0,
        dailyGoal: m['daily_goal'] as int? ?? 0,
        content: m['content'] as String? ?? '',
        isFavorite: (m['is_favorite'] as int? ?? 0) == 1,
        isDeleted: (m['is_deleted'] as int? ?? 0) == 1,
        wordCount: m['word_count'] as int? ?? 0,
        sortOrder: m['sort_order'] as int? ?? 0,
        createdAt: m['created_at'] as String,
        updatedAt: m['updated_at'] as String,
      );

  /// 转换为 Supabase 远端结构（uuid 作主键，外键用父级 uuid）
  Map<String, dynamic> toRemote({String? categoryUuid}) => {
        'id': uuid,
        'user_id': userId,
        'title': title,
        'structure': structure,
        'doc_type': docType,
        'category_id': categoryUuid,
        'cover': cover,
        'summary': summary,
        'genre': genre,
        'status': status,
        'target_words': targetWords,
        'daily_goal': dailyGoal,
        'content': content,
        'is_favorite': isFavorite,
        'is_deleted': isDeleted,
        'word_count': wordCount,
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };
}
