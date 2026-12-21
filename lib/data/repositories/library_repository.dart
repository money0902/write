import 'package:uuid/uuid.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/text_utils.dart';
import '../database/app_database.dart';
import '../models/category.dart';
import '../models/library_entry.dart';
import '../models/volume_chapter.dart';

/// 分类 / 标签 / 卷 / 章节 仓库
class LibraryRepository {
  final AppDatabase _db;
  LibraryRepository(this._db);

  static const _uuid = Uuid();

  static String get _now => DateTime.now().toIso8601String();

  // ---------------- 分类 ----------------
  Future<List<Category>> getCategories(String userId) async {
    final db = await _db.database;
    final rows = await db.query('categories',
        where: 'user_id = ?', whereArgs: [userId], orderBy: 'sort_order ASC, id ASC');
    return rows.map(Category.fromMap).toList();
  }

  Future<Category> addCategory(Category c) async {
    final db = await _db.database;
    final id = await db.insert('categories', c.toMap());
    return c.copyWith(id: id);
  }

  Future<void> updateCategory(Category c) async {
    final db = await _db.database;
    await db.update('categories', c.toMap(),
        where: 'id = ?', whereArgs: [c.id]);
  }

  Future<void> deleteCategory(int id) async {
    final db = await _db.database;
    await db.delete('categories', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------- 标签 ----------------
  Future<List<Tag>> getTags(String userId) async {
    final db = await _db.database;
    final rows = await db.query('tags',
        where: 'user_id = ?', whereArgs: [userId], orderBy: 'id ASC');
    return rows.map(Tag.fromMap).toList();
  }

  Future<Tag> addTag(Tag t) async {
    final db = await _db.database;
    final id = await db.insert('tags', t.toMap());
    return t.copyWith(id: id);
  }

  Future<void> deleteTag(int id) async {
    final db = await _db.database;
    await db.delete('tags', where: 'id = ?', whereArgs: [id]);
    await db.delete('document_tags', where: 'tag_id = ?', whereArgs: [id]);
  }

  Future<List<int>> getTagIds(int documentId) async {
    final db = await _db.database;
    final rows = await db.query('document_tags',
        where: 'document_id = ?', whereArgs: [documentId]);
    return rows.map((e) => e['tag_id'] as int).toList();
  }

  Future<void> setDocumentTags(
      int documentId, List<int> tagIds, String userId) async {
    final db = await _db.database;
    await db.delete('document_tags',
        where: 'document_id = ?', whereArgs: [documentId]);
    for (final t in tagIds) {
      await db.insert('document_tags', {
        'document_id': documentId,
        'tag_id': t,
        'user_id': userId,
      });
    }
  }

  // ---------------- 卷 ----------------
  Future<List<Volume>> getVolumes(int documentId) async {
    final db = await _db.database;
    final rows = await db.query('volumes',
        where: 'document_id = ?', whereArgs: [documentId], orderBy: 'sort_order ASC, id ASC');
    return rows.map(Volume.fromMap).toList();
  }

  Future<Volume> addVolume(Volume v) async {
    final db = await _db.database;
    final id = await db.insert('volumes', v.toMap());
    return v.copyWith(id: id);
  }

  Future<void> updateVolume(Volume v) async {
    final db = await _db.database;
    await db.update('volumes', v.toMap(), where: 'id = ?', whereArgs: [v.id]);
  }

  Future<void> deleteVolume(int id) async {
    final db = await _db.database;
    await db.update('chapters', {'volume_id': null},
        where: 'volume_id = ?', whereArgs: [id]);
    await db.delete('volumes', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------- 章节 ----------------
  Future<List<Chapter>> getChapters(int documentId) async {
    final db = await _db.database;
    final rows = await db.query('chapters',
        where: 'document_id = ?', whereArgs: [documentId], orderBy: 'sort_order ASC, id ASC');
    return rows.map(Chapter.fromMap).toList();
  }

  Future<Chapter> addChapter(Chapter c) async {
    final db = await _db.database;
    final id = await db.insert('chapters', c.toMap());
    return c.copyWith(id: id);
  }

  Future<void> updateChapter(Chapter c) async {
    final db = await _db.database;
    await db.update('chapters', c.toMap(), where: 'id = ?', whereArgs: [c.id]);
  }

  Future<void> deleteChapter(int id) async {
    final db = await _db.database;
    await db.delete('chapters', where: 'id = ?', whereArgs: [id]);
  }

  // ---------------- 章节管理（小说工作台） ----------------

  /// 在指定位置新建一章（自动生成 uuid）
  Future<Chapter> createChapter({
    required String userId,
    required int documentId,
    int? volumeId,
    String title = '新章节',
    String content = '',
    int sortOrder = 0,
  }) async {
    final chapter = Chapter(
      uuid: _uuid.v4(),
      userId: userId,
      documentId: documentId,
      volumeId: volumeId,
      title: title,
      content: content,
      wordCount: TextUtils.countWords(content),
      sortOrder: sortOrder,
      status: AppConstants.chapterDraft,
      createdAt: _now,
      updatedAt: _now,
    );
    return addChapter(chapter);
  }

  Future<void> renameChapter(int id, String title) async {
    final db = await _db.database;
    await db.update('chapters', {'title': title, 'updated_at': _now},
        where: 'id = ?', whereArgs: [id]);
  }

  Future<void> setChapterStatus(int id, String status) async {
    final db = await _db.database;
    await db.update('chapters', {'status': status, 'updated_at': _now},
        where: 'id = ?', whereArgs: [id]);
  }

  /// 保存正文并同步字数
  Future<void> saveChapterContent(int id, String content) async {
    final db = await _db.database;
    await db.update(
        'chapters',
        {
          'content': content,
          'word_count': TextUtils.countWords(content),
          'updated_at': _now,
        },
        where: 'id = ?',
        whereArgs: [id]);
  }

  /// 按给定顺序重排章节（写回 sort_order）
  Future<void> reorderChapters(List<int> orderedIds) async {
    final db = await _db.database;
    final batch = db.batch();
    for (var i = 0; i < orderedIds.length; i++) {
      batch.update('chapters', {'sort_order': i, 'updated_at': _now},
          where: 'id = ?', whereArgs: [orderedIds[i]]);
    }
    await batch.commit(noResult: true);
  }

  /// 把章节移动到某卷（volumeId = null 表示无卷）
  Future<void> moveChapterToVolume(int id, int? volumeId) async {
    final db = await _db.database;
    await db.update('chapters', {'volume_id': volumeId, 'updated_at': _now},
        where: 'id = ?', whereArgs: [id]);
  }

  /// 复制一章（插在原章之后）
  Future<Chapter?> duplicateChapter(int id) async {
    final db = await _db.database;
    final rows = await db
        .query('chapters', where: 'id = ?', whereArgs: [id], limit: 1);
    if (rows.isEmpty) return null;
    final src = Chapter.fromMap(rows.first);
    await db.rawUpdate(
        'UPDATE chapters SET sort_order = sort_order + 1 '
        'WHERE document_id = ? AND sort_order > ?',
        [src.documentId, src.sortOrder]);
    final copy = Chapter(
      uuid: _uuid.v4(),
      userId: src.userId,
      documentId: src.documentId,
      volumeId: src.volumeId,
      title: '${src.title} 副本',
      content: src.content,
      wordCount: src.wordCount,
      sortOrder: src.sortOrder + 1,
      status: AppConstants.chapterDraft,
      createdAt: _now,
      updatedAt: _now,
    );
    return addChapter(copy);
  }

  /// 把 [secondId] 合并进 [firstId]（内容追加），并删除后者
  Future<void> mergeChapters(int firstId, int secondId) async {
    final db = await _db.database;
    final rows = await db.query('chapters',
        where: 'id IN (?, ?)', whereArgs: [firstId, secondId]);
    if (rows.length < 2) return;
    Chapter? first;
    Chapter? second;
    for (final r in rows) {
      final c = Chapter.fromMap(r);
      if (c.id == firstId) first = c;
      if (c.id == secondId) second = c;
    }
    if (first == null || second == null) return;
    final merged = second.content.trim().isEmpty
        ? first.content
        : '${first.content}\n\n${second.content}';
    await db.update(
        'chapters',
        {
          'content': merged,
          'word_count': TextUtils.countWords(merged),
          'updated_at': _now,
        },
        where: 'id = ?',
        whereArgs: [firstId]);
    await db.delete('chapters', where: 'id = ?', whereArgs: [secondId]);
  }

  /// 重算一本书的总字数（= 各章字数之和），写回 documents.word_count
  Future<void> recomputeDocumentStats(int documentId) async {
    final db = await _db.database;
    final rows = await db.rawQuery(
        'SELECT COALESCE(SUM(word_count), 0) AS total '
        'FROM chapters WHERE document_id = ?',
        [documentId]);
    final total = (rows.first['total'] as num?)?.toInt() ?? 0;
    await db.update(
        'documents',
        {'word_count': total, 'updated_at': _now},
        where: 'id = ?',
        whereArgs: [documentId]);
  }

  /// 每个文稿的章节数：documentId -> 章节数
  Future<Map<int, int>> chapterCounts(String userId) async {
    final db = await _db.database;
    final rows = await db.rawQuery('''
      SELECT c.document_id AS doc_id, COUNT(*) AS n
      FROM chapters c
      JOIN documents d ON d.id = c.document_id
      WHERE d.user_id = ?
      GROUP BY c.document_id
    ''', [userId]);
    final map = <int, int>{};
    for (final r in rows) {
      map[(r['doc_id'] as num).toInt()] = (r['n'] as num).toInt();
    }
    return map;
  }

  // ---------------- 设定资料库条目 ----------------
  /// [type] 条目类型；[documentId] 归属的书；[globalOnly] 仅全局库（不属于任何书）
  Future<List<LibraryEntry>> getEntries(
    String userId, {
    String? type,
    int? documentId,
    bool globalOnly = false,
  }) async {
    final db = await _db.database;
    final where = StringBuffer('user_id = ?');
    final args = <Object?>[userId];
    if (type != null) {
      where.write(' AND type = ?');
      args.add(type);
    }
    if (globalOnly) {
      where.write(' AND document_id IS NULL');
    } else if (documentId != null) {
      where.write(' AND document_id = ?');
      args.add(documentId);
    }
    final rows = await db.query(
      'library_entries',
      where: where.toString(),
      whereArgs: args,
      orderBy: 'sort_order ASC, updated_at DESC, id DESC',
    );
    return rows.map(LibraryEntry.fromMap).toList();
  }

  Future<LibraryEntry> addEntry(LibraryEntry e) async {
    final db = await _db.database;
    final id = await db.insert('library_entries', e.toMap());
    return e.copyWith(id: id);
  }

  Future<void> updateEntry(LibraryEntry e) async {
    final db = await _db.database;
    await db.update('library_entries', e.toMap(),
        where: 'id = ?', whereArgs: [e.id]);
  }

  Future<void> deleteEntry(int id) async {
    final db = await _db.database;
    await db.delete('library_entries', where: 'id = ?', whereArgs: [id]);
  }
}