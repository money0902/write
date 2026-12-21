import '../database/app_database.dart';
import '../models/document.dart';
import '../models/user_version.dart';

/// 文稿仓库：CRUD、搜索、版本、统计
class DocumentRepository {
  final AppDatabase _db;
  DocumentRepository(this._db);

  Future<List<Document>> getDocuments(
    String userId, {
    bool favoriteOnly = false,
    bool includeDeleted = false,
    int? categoryId,
  }) async {
    final db = await _db.database;
    final where = StringBuffer('user_id = ?');
    final args = <Object?>[userId];
    if (!includeDeleted) where.write(' AND is_deleted = 0');
    if (favoriteOnly) where.write(' AND is_favorite = 1');
    if (categoryId != null) {
      where.write(' AND category_id = ?');
      args.add(categoryId);
    }
    final rows = await db.query('documents',
        where: where.toString(),
        whereArgs: args,
        orderBy: 'is_favorite DESC, updated_at DESC');
    return rows.map(Document.fromMap).toList();
  }

  Future<List<Document>> search(String userId, String keyword) async {
    final db = await _db.database;
    final like = '%$keyword%';
    final rows = await db.query('documents',
        where:
            'user_id = ? AND is_deleted = 0 AND (title LIKE ? OR content LIKE ? OR summary LIKE ?)',
        whereArgs: [userId, like, like, like],
        orderBy: 'updated_at DESC');
    return rows.map(Document.fromMap).toList();
  }

  /// 全文搜索：跨书章节正文命中，返回 章id/章标题/所属书id/书名/正文。
  Future<List<Map<String, Object?>>> searchChapters(
    String userId,
    String keyword, {
    int limit = 300,
  }) async {
    final db = await _db.database;
    final like = '%$keyword%';
    final rows = await db.rawQuery('''
      SELECT c.id AS chapter_id, c.title AS chapter_title, c.content AS content,
             d.id AS document_id, d.title AS document_title
      FROM chapters c JOIN documents d ON d.id = c.document_id
      WHERE d.user_id = ? AND d.is_deleted = 0
        AND (c.content LIKE ? OR c.title LIKE ?)
      ORDER BY d.updated_at DESC, c.sort_order ASC
      LIMIT ?
    ''', [userId, like, like, limit]);
    return rows.map((r) => Map<String, Object?>.from(r)).toList();
  }

  Future<Document?> getById(int id) async {
    final db = await _db.database;
    final rows =
        await db.query('documents', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    return Document.fromMap(rows.first);
  }

  Future<Document> create(Document d) async {
    final db = await _db.database;
    final id = await db.insert('documents', d.toMap());
    return d.copyWith(id: id);
  }

  Future<void> update(Document d) async {
    final db = await _db.database;
    await db.update('documents', d.toMap(),
        where: 'id = ?', whereArgs: [d.id]);
  }

  /// 软删除
  Future<void> softDelete(int id) async {
    final db = await _db.database;
    await db.update(
        'documents',
        {
          'is_deleted': 1,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id]);
  }

  Future<void> restore(int id) async {
    final db = await _db.database;
    await db.update(
        'documents',
        {
          'is_deleted': 0,
          'updated_at': DateTime.now().toIso8601String(),
        },
        where: 'id = ?',
        whereArgs: [id]);
  }

  Future<void> deleteForever(int id) async {
    final db = await _db.database;
    await db.delete('documents', where: 'id = ?', whereArgs: [id]);
    await db.delete('chapters', where: 'document_id = ?', whereArgs: [id]);
    await db.delete('volumes', where: 'document_id = ?', whereArgs: [id]);
    await db.delete('document_versions',
        where: 'document_id = ?', whereArgs: [id]);
    await db.delete('document_tags', where: 'document_id = ?', whereArgs: [id]);
  }

  /// 清空回收站：彻底删除所有已软删除的文档（§20 功能 9A）。
  /// 返回被删除文档的 uuid 列表，供调用方同步删除云端数据。
  Future<List<String>> emptyTrash() async {
    final db = await _db.database;
    final rows = await db.query('documents',
        columns: ['id', 'uuid'], where: 'is_deleted = 1');
    final uuids = <String>[];
    for (final r in rows) {
      final id = r['id'] as int;
      final uuid = r['uuid'] as String?;
      if (uuid != null && uuid.isNotEmpty) uuids.add(uuid);
      await db.delete('documents', where: 'id = ?', whereArgs: [id]);
      await db.delete('chapters', where: 'document_id = ?', whereArgs: [id]);
      await db.delete('volumes', where: 'document_id = ?', whereArgs: [id]);
      await db.delete('document_versions',
          where: 'document_id = ?', whereArgs: [id]);
      await db.delete('document_tags',
          where: 'document_id = ?', whereArgs: [id]);
    }
    return uuids;
  }

  // ---------------- 版本 ----------------
  Future<List<DocumentVersion>> getVersions(int documentId,
      {int? chapterId}) async {
    final db = await _db.database;
    final rows = await db.query('document_versions',
        where: chapterId == null
            ? 'document_id = ?'
            : 'document_id = ? AND chapter_id = ?',
        whereArgs: chapterId == null ? [documentId] : [documentId, chapterId],
        orderBy: 'created_at DESC');
    return rows.map(DocumentVersion.fromMap).toList();
  }

  Future<void> deleteVersion(int id) async {
    final db = await _db.database;
    await db.delete('document_versions', where: 'id = ?', whereArgs: [id]);
  }

  Future<DocumentVersion> addVersion(DocumentVersion v) async {
    final db = await _db.database;
    final id = await db.insert('document_versions', v.toMap());
    return DocumentVersion(
      id: id,
      uuid: v.uuid,
      userId: v.userId,
      documentId: v.documentId,
      chapterId: v.chapterId,
      title: v.title,
      content: v.content,
      wordCount: v.wordCount,
      reason: v.reason,
      createdAt: v.createdAt,
    );
  }

  // ---------------- 统计 ----------------
  /// 返回 [日期(yyyy-MM-dd), 当日新增字数]
  Future<Map<String, int>> getWritingStats(String userId) async {
    final db = await _db.database;
    final rows = await db.rawQuery('''
      SELECT substr(created_at, 1, 10) AS day, SUM(word_count) AS total
      FROM document_versions
      WHERE document_id IN (SELECT id FROM documents WHERE user_id = ?)
      GROUP BY day
    ''', [userId]);
    final map = <String, int>{};
    for (final r in rows) {
      map[r['day'] as String] = (r['total'] as num?)?.toInt() ?? 0;
    }
    return map;
  }

  // ---------------- 注册后数据迁移（数据安全） ----------------

  /// 本机归属于其它账号的本地数据（注册新账号后调用，避免旧文稿因换 UUID 而孤立）。
  /// 返回：其它账号的 user_id 列表、文稿数、资料库条目数。
  Future<({List<String> userIds, int documents, int libraryEntries})>
      foreignUserData(String newUserId) async {
    final db = await _db.database;
    final ids = <String>{};
    final docRows = await db.rawQuery(
        'SELECT DISTINCT user_id FROM documents WHERE user_id IS NOT NULL AND user_id != ?',
        [newUserId]);
    for (final r in docRows) {
      final v = r['user_id'];
      if (v is String) ids.add(v);
    }
    Future<int> count(String table) async {
      if (ids.isEmpty) return 0;
      final placeholders = List.filled(ids.length, '?').join(',');
      final rows = await db.rawQuery(
          'SELECT COUNT(*) AS c FROM $table WHERE user_id IN ($placeholders)',
          ids.toList());
      return (rows.first['c'] as num?)?.toInt() ?? 0;
    }

    return (
      userIds: ids.toList(),
      documents: await count('documents'),
      libraryEntries: await count('library_entries'),
    );
  }

  /// 把 [fromUserIds] 名下的本地业务数据全部迁移到 [toUserId]。
  Future<void> transferUserData({
    required List<String> fromUserIds,
    required String toUserId,
  }) async {
    if (fromUserIds.isEmpty) return;
    final db = await _db.database;
    final placeholders = List.filled(fromUserIds.length, '?').join(',');
    for (final table in [
      'categories',
      'tags',
      'documents',
      'volumes',
      'chapters',
      'document_versions',
      'document_tags',
      'library_entries',
    ]) {
      await db.update(table, {'user_id': toUserId},
          where: 'user_id IN ($placeholders)', whereArgs: fromUserIds);
    }
  }
}
