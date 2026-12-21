import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../database/app_database.dart';

/// 云端同步：以 uuid 为主键，本地 SQLite 作为离线缓存。
/// 策略：pull（远端较新则覆盖本地）→ push（本地全量 upsert 到远端），
/// 采用「最后同步者为准」的合并方式，适合个人多设备低频冲突场景。
class SyncService {
  final AppDatabase _db;
  SyncService(this._db);

  SupabaseClient get _client => Supabase.instance.client;
  bool _available = true;
  bool get available => _available;

  /// 上次成功同步时间（书架显示用）
  static const String lastSyncKey = 'last_sync_at';

  static Future<DateTime?> lastSyncAt() async {
    try {
      final sp = await SharedPreferences.getInstance();
      return DateTime.tryParse(sp.getString(lastSyncKey) ?? '');
    } catch (_) {
      return null;
    }
  }

  static Future<void> _markSynced() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(lastSyncKey, DateTime.now().toIso8601String());
    } catch (_) {}
  }

  /// 完整同步：先拉取合并，再推送
  Future<void> fullSync(String userId) async {
    await pullAll(userId);
    await pushAll(userId);
    await _markSynced();
  }

  // ==================== 推送 ====================

  bool? _remoteGenre;

  /// 探测云端 documents 是否已有 genre 列。
  /// 若用户尚未执行 supabase_migration_v6.sql，推送时自动跳过该字段，
  /// 保证其余字段同步不受影响；执行 SQL 后重启应用即会带上。
  Future<bool> _supportsRemoteGenre() async {
    final cached = _remoteGenre;
    if (cached != null) return cached;
    try {
      await _client.from('documents').select('genre').limit(1);
      _remoteGenre = true;
    } catch (_) {
      _remoteGenre = false;
    }
    return _remoteGenre!;
  }

  Future<void> pushAll(String userId) async {
    try {
      final db = await _db.database;

      final catRows = await db.query('categories', where: 'user_id = ?', whereArgs: [userId]);
      final tagRows = await db.query('tags', where: 'user_id = ?', whereArgs: [userId]);
      final docRows = await db.query('documents', where: 'user_id = ?', whereArgs: [userId]);
      final volRows = await db.query('volumes', where: 'user_id = ?', whereArgs: [userId]);
      final chapRows = await db.query('chapters', where: 'user_id = ?', whereArgs: [userId]);
      final verRows = await db.query('document_versions', where: 'user_id = ?', whereArgs: [userId]);
      final dtRows = await db.query('document_tags', where: 'user_id = ?', whereArgs: [userId]);
      final libRows = await db.query('library_entries', where: 'user_id = ?', whereArgs: [userId]);

      final catIdToUuid = {for (final r in catRows) r['id'] as int: r['uuid'] as String?};
      final tagIdToUuid = {for (final r in tagRows) r['id'] as int: r['uuid'] as String?};
      final docIdToUuid = {for (final r in docRows) r['id'] as int: r['uuid'] as String?};
      final volIdToUuid = {for (final r in volRows) r['id'] as int: r['uuid'] as String?};
      final chapIdToUuid = {for (final r in chapRows) r['id'] as int: r['uuid'] as String?};

      if (catRows.isNotEmpty) {
        await _client.from('categories').upsert(
              catRows.map((r) {
                final id = r['id'] as int;
                return {
                  'id': catIdToUuid[id],
                  'user_id': userId,
                  'name': r['name'],
                  'color': r['color'],
                  'sort_order': r['sort_order'],
                  'created_at': r['created_at'],
                  'updated_at': r['updated_at'],
                };
              }).toList(),
            );
      }

      if (tagRows.isNotEmpty) {
        await _client.from('tags').upsert(
              tagRows.map((r) {
                final id = r['id'] as int;
                return {
                  'id': tagIdToUuid[id],
                  'user_id': userId,
                  'name': r['name'],
                  'created_at': r['created_at'],
                };
              }).toList(),
            );
      }

      if (docRows.isNotEmpty) {
        final hasGenre = await _supportsRemoteGenre();
        await _client.from('documents').upsert(
              docRows.map((r) {
                final id = r['id'] as int;
                return {
                  'id': docIdToUuid[id],
                  'user_id': userId,
                  'title': r['title'],
                  'structure': r['structure'],
                  'doc_type': r['doc_type'],
                  'category_id': catIdToUuid[r['category_id']],
                  'cover': r['cover'],
                  'summary': r['summary'],
                  if (hasGenre) 'genre': r['genre'] ?? '',
                  'status': r['status'],
                  'target_words': r['target_words'],
                  'daily_goal': r['daily_goal'] ?? 0,
                  'content': r['content'],
                  'is_favorite': (r['is_favorite'] as int? ?? 0) == 1,
                  'is_deleted': (r['is_deleted'] as int? ?? 0) == 1,
                  'word_count': r['word_count'],
                  'sort_order': r['sort_order'],
                  'created_at': r['created_at'],
                  'updated_at': r['updated_at'],
                };
              }).toList(),
            );
      }

      if (volRows.isNotEmpty) {
        await _client.from('volumes').upsert(
              volRows.map((r) {
                final id = r['id'] as int;
                return {
                  'id': volIdToUuid[id],
                  'user_id': userId,
                  'document_id': docIdToUuid[r['document_id']],
                  'title': r['title'],
                  'sort_order': r['sort_order'],
                  'created_at': r['created_at'],
                  'updated_at': r['updated_at'],
                };
              }).toList(),
            );
      }

      if (chapRows.isNotEmpty) {
        await _client.from('chapters').upsert(
              chapRows.map((r) {
                final id = r['id'] as int;
                return {
                  'id': chapIdToUuid[id],
                  'user_id': userId,
                  'document_id': docIdToUuid[r['document_id']],
                  'volume_id': volIdToUuid[r['volume_id']],
                  'title': r['title'],
                  'content': r['content'],
                  'word_count': r['word_count'],
                  'sort_order': r['sort_order'],
                  'status': r['status'] ?? 'draft',
                  'created_at': r['created_at'],
                  'updated_at': r['updated_at'],
                };
              }).toList(),
            );
      }

      if (verRows.isNotEmpty) {
        await _client.from('document_versions').upsert(
              verRows.map((r) {
                return {
                  'id': r['uuid'],
                  'user_id': userId,
                  'document_id': docIdToUuid[r['document_id']],
                  'chapter_id': chapIdToUuid[r['chapter_id']],
                  'title': r['title'],
                  'content': r['content'],
                  'word_count': r['word_count'],
                  'reason': r['reason'],
                  'created_at': r['created_at'],
                };
              }).toList(),
            );
      }

      if (dtRows.isNotEmpty) {
        await _client.from('document_tags').upsert(
              dtRows.map((r) {
                return {
                  'document_id': docIdToUuid[r['document_id']],
                  'tag_id': tagIdToUuid[r['tag_id']],
                  'user_id': userId,
                };
              }).toList(),
            );
      }

      if (libRows.isNotEmpty) {
        await _client.from('library_entries').upsert(
              libRows.map((r) {
                Map<String, dynamic> fields = {};
                final raw = r['fields'];
                if (raw is String && raw.trim().isNotEmpty) {
                  try {
                    final d = jsonDecode(raw);
                    if (d is Map) fields = Map<String, dynamic>.from(d);
                  } catch (_) {}
                }
                return {
                  'id': r['uuid'],
                  'user_id': userId,
                  'type': r['type'],
                  'title': r['title'],
                  'content': r['content'],
                  'fields': fields,
                  'color': r['color'],
                  'is_favorite': (r['is_favorite'] as int? ?? 0) == 1,
                  'sort_order': r['sort_order'],
                  'document_id': docIdToUuid[r['document_id']],
                  'created_at': r['created_at'],
                  'updated_at': r['updated_at'],
                };
              }).toList(),
            );
      }
      await _markSynced();
    } catch (_) {
      _available = false;
      rethrow;
    }
  }

  // ==================== 拉取 ====================
  Future<void> pullAll(String userId) async {
    final db = await _db.database;

    // 顺序：分类 -> 标签 -> 文档 -> 卷 -> 章节 -> 版本 -> 文档标签
    await _pullCategories(db, userId);
    await _pullTags(db, userId);
    await _pullDocuments(db, userId);
    await _pullVolumes(db, userId);
    await _pullChapters(db, userId);
    await _pullVersions(db, userId);
    await _pullDocumentTags(db, userId);
    await _pullLibraryEntries(db, userId);
    _available = true;
  }

  Future<void> _pullCategories(Database db, String userId) async {
    final remote = await _client.from('categories').select().eq('user_id', userId);
    for (final r in remote) {
      final uuid = r['id'] as String;
      final existing = await db.query('categories',
          where: 'uuid = ?', whereArgs: [uuid], limit: 1);
      final map = {
        'uuid': uuid,
        'user_id': userId,
        'name': r['name'],
        'color': r['color'],
        'sort_order': r['sort_order'] ?? 0,
        'created_at': r['created_at'],
        'updated_at': r['updated_at'] ?? r['created_at'],
      };
      if (existing.isEmpty) {
        await db.insert('categories', map);
      } else if (_newer(r['updated_at'], existing.first['updated_at'])) {
        await db.update('categories', map,
            where: 'id = ?', whereArgs: [existing.first['id']]);
      }
    }
  }

  Future<void> _pullTags(Database db, String userId) async {
    final remote = await _client.from('tags').select().eq('user_id', userId);
    for (final r in remote) {
      final uuid = r['id'] as String;
      final existing = await db.query('tags',
          where: 'uuid = ?', whereArgs: [uuid], limit: 1);
      final map = {
        'uuid': uuid,
        'user_id': userId,
        'name': r['name'],
        'created_at': r['created_at'],
      };
      if (existing.isEmpty) {
        await db.insert('tags', map);
      } else {
        await db.update('tags', map,
            where: 'id = ?', whereArgs: [existing.first['id']]);
      }
    }
  }

  Future<void> _pullDocuments(Database db, String userId) async {
    final remote = await _client.from('documents').select().eq('user_id', userId);
    for (final r in remote) {
      final uuid = r['id'] as String;
      final catUuid = r['category_id'] as String?;
      final catId = catUuid == null ? null : await _localIdByUuid(db, 'categories', catUuid);
      final existing = await db.query('documents',
          where: 'uuid = ?', whereArgs: [uuid], limit: 1);
      final map = {
        'uuid': uuid,
        'user_id': userId,
        'title': r['title'],
        'structure': r['structure'] ?? 'flat',
        'doc_type': r['doc_type'] ?? 'general',
        'category_id': catId,
        'cover': r['cover'],
        'summary': r['summary'] ?? '',
        'genre': r['genre'] ?? '',
        'status': r['status'] ?? 'draft',
        'target_words': r['target_words'] ?? 0,
        'daily_goal': r['daily_goal'] ?? 0,
        'content': r['content'] ?? '',
        'is_favorite': (r['is_favorite'] == true) ? 1 : 0,
        'is_deleted': (r['is_deleted'] == true) ? 1 : 0,
        'word_count': r['word_count'] ?? 0,
        'sort_order': r['sort_order'] ?? 0,
        'created_at': r['created_at'],
        'updated_at': r['updated_at'] ?? r['created_at'],
      };
      if (existing.isEmpty) {
        await db.insert('documents', map);
      } else if (_newer(r['updated_at'], existing.first['updated_at'])) {
        await db.update('documents', map,
            where: 'id = ?', whereArgs: [existing.first['id']]);
      }
    }
  }

  Future<void> _pullVolumes(Database db, String userId) async {
    final remote = await _client.from('volumes').select().eq('user_id', userId);
    for (final r in remote) {
      final uuid = r['id'] as String;
      final docUuid = r['document_id'] as String?;
      final docId = docUuid == null ? null : await _localIdByUuid(db, 'documents', docUuid);
      if (docId == null) continue;
      final existing = await db.query('volumes',
          where: 'uuid = ?', whereArgs: [uuid], limit: 1);
      final map = {
        'uuid': uuid,
        'user_id': userId,
        'document_id': docId,
        'title': r['title'],
        'sort_order': r['sort_order'] ?? 0,
        'created_at': r['created_at'],
        'updated_at': r['updated_at'] ?? r['created_at'],
      };
      if (existing.isEmpty) {
        await db.insert('volumes', map);
      } else if (_newer(r['updated_at'], existing.first['updated_at'])) {
        await db.update('volumes', map,
            where: 'id = ?', whereArgs: [existing.first['id']]);
      }
    }
  }

  Future<void> _pullChapters(Database db, String userId) async {
    final remote = await _client.from('chapters').select().eq('user_id', userId);
    for (final r in remote) {
      final uuid = r['id'] as String;
      final docUuid = r['document_id'] as String?;
      final docId = docUuid == null ? null : await _localIdByUuid(db, 'documents', docUuid);
      if (docId == null) continue;
      final volUuid = r['volume_id'] as String?;
      final volId = volUuid == null ? null : await _localIdByUuid(db, 'volumes', volUuid);
      final existing = await db.query('chapters',
          where: 'uuid = ?', whereArgs: [uuid], limit: 1);
      final map = {
        'uuid': uuid,
        'user_id': userId,
        'document_id': docId,
        'volume_id': volId,
        'title': r['title'],
        'content': r['content'] ?? '',
        'word_count': r['word_count'] ?? 0,
        'sort_order': r['sort_order'] ?? 0,
        'status': r['status'] ?? 'draft',
        'created_at': r['created_at'],
        'updated_at': r['updated_at'] ?? r['created_at'],
      };
      if (existing.isEmpty) {
        await db.insert('chapters', map);
      } else if (_newer(r['updated_at'], existing.first['updated_at'])) {
        await db.update('chapters', map,
            where: 'id = ?', whereArgs: [existing.first['id']]);
      }
    }
  }

  Future<void> _pullVersions(Database db, String userId) async {
    final remote =
        await _client.from('document_versions').select().eq('user_id', userId);
    for (final r in remote) {
      final uuid = r['id'] as String;
      final existing = await db.query('document_versions',
          where: 'uuid = ?', whereArgs: [uuid], limit: 1);
      if (existing.isNotEmpty) continue;
      final docUuid = r['document_id'] as String?;
      final docId = docUuid == null ? null : await _localIdByUuid(db, 'documents', docUuid);
      if (docId == null) continue;
      final chapUuid = r['chapter_id'] as String?;
      final chapId = chapUuid == null ? null : await _localIdByUuid(db, 'chapters', chapUuid);
      await db.insert('document_versions', {
        'uuid': uuid,
        'user_id': userId,
        'document_id': docId,
        'chapter_id': chapId,
        'title': r['title'],
        'content': r['content'] ?? '',
        'word_count': r['word_count'] ?? 0,
        'reason': r['reason'] ?? '手动保存',
        'created_at': r['created_at'],
      });
    }
  }

  Future<void> _pullDocumentTags(Database db, String userId) async {
    final remote =
        await _client.from('document_tags').select().eq('user_id', userId);
    for (final r in remote) {
      final docUuid = r['document_id'] as String?;
      final tagUuid = r['tag_id'] as String?;
      if (docUuid == null || tagUuid == null) continue;
      final docId = await _localIdByUuid(db, 'documents', docUuid);
      final tagId = await _localIdByUuid(db, 'tags', tagUuid);
      if (docId == null || tagId == null) continue;
      final existing = await db.query('document_tags',
          where: 'document_id = ? AND tag_id = ?',
          whereArgs: [docId, tagId],
          limit: 1);
      if (existing.isEmpty) {
        await db.insert('document_tags',
            {'document_id': docId, 'tag_id': tagId, 'user_id': userId});
      }
    }
  }

  Future<void> _pullLibraryEntries(Database db, String userId) async {
    final remote =
        await _client.from('library_entries').select().eq('user_id', userId);
    for (final r in remote) {
      final uuid = r['id'] as String;
      final existing = await db.query('library_entries',
          where: 'uuid = ?', whereArgs: [uuid], limit: 1);
      final docUuid = r['document_id'] as String?;
      final docId =
          docUuid == null ? null : await _localIdByUuid(db, 'documents', docUuid);
      String fieldsJson = '{}';
      final f = r['fields'];
      if (f is Map) {
        fieldsJson = jsonEncode(f);
      } else if (f is String && f.trim().isNotEmpty) {
        fieldsJson = f;
      }
      final map = {
        'uuid': uuid,
        'user_id': userId,
        'type': r['type'],
        'title': r['title'],
        'content': r['content'] ?? '',
        'fields': fieldsJson,
        'color': r['color'] ?? 0xFF2F5D50,
        'is_favorite': (r['is_favorite'] == true) ? 1 : 0,
        'sort_order': r['sort_order'] ?? 0,
        'document_id': docId,
        'created_at': r['created_at'],
        'updated_at': r['updated_at'] ?? r['created_at'],
      };
      if (existing.isEmpty) {
        await db.insert('library_entries', map);
      } else if (_newer(r['updated_at'], existing.first['updated_at'])) {
        await db.update('library_entries', map,
            where: 'id = ?', whereArgs: [existing.first['id']]);
      }
    }
  }

  // ==================== 删除 ====================
  Future<void> deleteRemote(String table, String uuid) async {
    try {
      await _client.from(table).delete().eq('id', uuid);
      _available = true;
    } catch (_) {
      _available = false;
    }
  }

  // ==================== 工具 ====================
  Future<int?> _localIdByUuid(Database db, String table, String uuid) async {
    final rows =
        await db.query(table, columns: ['id'], where: 'uuid = ?', whereArgs: [uuid], limit: 1);
    if (rows.isEmpty) return null;
    return rows.first['id'] as int;
  }

  bool _newer(dynamic remoteIso, dynamic localIso) {
    final r = DateTime.tryParse(remoteIso?.toString() ?? '');
    final l = DateTime.tryParse(localIso?.toString() ?? '');
    if (r == null) return false;
    if (l == null) return true;
    return r.isAfter(l);
  }
}
