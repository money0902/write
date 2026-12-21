import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/text_utils.dart';
import '../models/document.dart';

/// 本地 SQLite 数据库（桌面端通过 sqflite_common_ffi 运行）
/// user_id 使用账号 UUID 字符串；各业务表带 uuid 供云端同步。
///
/// 迁移原则：**只增不减**。版本升级通过 `ALTER TABLE ADD COLUMN` 增量迁移，
/// 绝不 DROP 业务表，避免用户数据丢失。
class AppDatabase {
  AppDatabase._() : _pathOverride = null;

  /// 测试用：指定库文件路径，跳过 path_provider（同一套建表/迁移逻辑）
  @visibleForTesting
  AppDatabase.forTest(String path) : _pathOverride = path;

  static final AppDatabase instance = AppDatabase._();

  static const _uuid = Uuid();

  final String? _pathOverride;

  Database? _db;

  Future<Database> get database async {
    if (_db != null) return _db!;
    _db = await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final String path;
    if (_pathOverride != null) {
      path = _pathOverride!;
    } else {
      final dir = await getApplicationSupportDirectory();
      path = p.join(dir.path, AppConstants.dbFileName);
    }
    return databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: AppConstants.dbVersion,
        onConfigure: (db) async {
          await db.execute('PRAGMA foreign_keys = ON');
        },
        onCreate: _onCreate,
        onUpgrade: _onUpgrade,
      ),
    );
  }

  Future<void> _onCreate(Database db, int version) async {
    await _createTablesIfNotExists(db);
    await _createIndexesIfNotExists(db);
    await _migrateData(db);
  }

  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    // 1) 兜底：确保所有表存在（应对极旧的库）
    await _createTablesIfNotExists(db);

    // 2) v5：小说工作台新增列（必须先于索引创建）
    if (oldVersion < 5) {
      await _ensureColumn(
          db, 'documents', 'daily_goal', 'INTEGER NOT NULL DEFAULT 0');
      await _ensureColumn(
          db, 'chapters', 'status', "TEXT NOT NULL DEFAULT 'draft'");
      await _ensureColumn(db, 'library_entries', 'document_id', 'INTEGER');
    }

    // 3) v6：小说题材
    if (oldVersion < 6) {
      await _ensureColumn(
          db, 'documents', 'genre', "TEXT NOT NULL DEFAULT ''");
    }

    // 4) 索引（依赖上面新增的列）
    await _createIndexesIfNotExists(db);

    // 5) 数据迁移（幂等）
    await _migrateData(db);
  }

  /// 若列不存在则新增（幂等）
  Future<void> _ensureColumn(
      Database db, String table, String column, String definition) async {
    final cols = await db.rawQuery('PRAGMA table_info($table)');
    final exists = cols.any((c) => c['name'] == column);
    if (!exists) {
      await db.execute('ALTER TABLE $table ADD COLUMN $column $definition');
    }
  }

  Future<void> _createTablesIfNotExists(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS users (
        id TEXT PRIMARY KEY,
        username TEXT NOT NULL UNIQUE,
        password_hash TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT UNIQUE,
        user_id TEXT NOT NULL,
        name TEXT NOT NULL,
        color INTEGER NOT NULL DEFAULT ${AppColors.defaultSeed},
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS tags (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT UNIQUE,
        user_id TEXT NOT NULL,
        name TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS documents (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT UNIQUE,
        user_id TEXT NOT NULL,
        title TEXT NOT NULL,
        structure TEXT NOT NULL DEFAULT 'flat',
        doc_type TEXT NOT NULL DEFAULT 'general',
        category_id INTEGER,
        cover TEXT,
        summary TEXT NOT NULL DEFAULT '',
        genre TEXT NOT NULL DEFAULT '',
        status TEXT NOT NULL DEFAULT 'draft',
        target_words INTEGER NOT NULL DEFAULT 0,
        daily_goal INTEGER NOT NULL DEFAULT 0,
        content TEXT NOT NULL DEFAULT '',
        is_favorite INTEGER NOT NULL DEFAULT 0,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        word_count INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS volumes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT UNIQUE,
        user_id TEXT NOT NULL,
        document_id INTEGER NOT NULL,
        title TEXT NOT NULL,
        sort_order INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS chapters (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT UNIQUE,
        user_id TEXT NOT NULL,
        document_id INTEGER NOT NULL,
        volume_id INTEGER,
        title TEXT NOT NULL,
        content TEXT NOT NULL DEFAULT '',
        word_count INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'draft',
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL,
        FOREIGN KEY (document_id) REFERENCES documents (id) ON DELETE CASCADE
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS document_versions (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT UNIQUE,
        user_id TEXT NOT NULL,
        document_id INTEGER NOT NULL,
        chapter_id INTEGER,
        title TEXT NOT NULL,
        content TEXT NOT NULL DEFAULT '',
        word_count INTEGER NOT NULL DEFAULT 0,
        reason TEXT NOT NULL DEFAULT '手动保存',
        created_at TEXT NOT NULL
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS document_tags (
        document_id INTEGER NOT NULL,
        tag_id INTEGER NOT NULL,
        user_id TEXT NOT NULL,
        PRIMARY KEY (document_id, tag_id)
      )
    ''');

    await db.execute('''
      CREATE TABLE IF NOT EXISTS library_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT UNIQUE,
        user_id TEXT NOT NULL,
        type TEXT NOT NULL,
        title TEXT NOT NULL,
        content TEXT NOT NULL DEFAULT '',
        fields TEXT NOT NULL DEFAULT '{}',
        color INTEGER NOT NULL DEFAULT ${AppColors.defaultSeed},
        is_favorite INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0,
        document_id INTEGER,
        created_at TEXT NOT NULL,
        updated_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createIndexesIfNotExists(Database db) async {
    await db.execute('CREATE INDEX IF NOT EXISTS idx_documents_user '
        'ON documents (user_id, is_deleted)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_chapters_document '
        'ON chapters (document_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_versions_document '
        'ON document_versions (document_id)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_library_user '
        'ON library_entries (user_id, type)');
    await db.execute('CREATE INDEX IF NOT EXISTS idx_library_document '
        'ON library_entries (document_id)');
  }

  /// 幂等数据迁移：把平铺(flat)的小说转成「单章」结构，内容原样搬进 chapters。
  Future<void> _migrateData(Database db) async {
    final rows = await db.query(
      'documents',
      where: 'doc_type = ? AND structure = ? AND is_deleted = 0',
      whereArgs: [AppConstants.docTypeNovel, AppConstants.structureFlat],
    );
    for (final row in rows) {
      final doc = Document.fromMap(row);
      final docId = doc.id;
      if (docId == null) continue;

      final countRows = await db.rawQuery(
        'SELECT COUNT(*) AS n FROM chapters WHERE document_id = ?',
        [docId],
      );
      final count = (countRows.first['n'] as num?)?.toInt() ?? 0;

      if (count > 0) {
        // 已有章节：仅校正结构标记
        await db.update(
          'documents',
          {'structure': AppConstants.structureChaptered},
          where: 'id = ?',
          whereArgs: [docId],
        );
        continue;
      }

      final now = DateTime.now().toIso8601String();
      final wordCount = doc.wordCount > 0
          ? doc.wordCount
          : TextUtils.countWords(doc.content);

      final volumeId = await db.insert('volumes', {
        'uuid': _uuid.v4(),
        'user_id': doc.userId,
        'document_id': docId,
        'title': '第一卷',
        'sort_order': 0,
        'created_at': now,
        'updated_at': now,
      });

      await db.insert('chapters', {
        'uuid': _uuid.v4(),
        'user_id': doc.userId,
        'document_id': docId,
        'volume_id': volumeId,
        'title': '正文',
        'content': doc.content,
        'word_count': wordCount,
        'sort_order': 0,
        'status': AppConstants.chapterDraft,
        'created_at': now,
        'updated_at': now,
      });

      await db.update(
        'documents',
        {
          'structure': AppConstants.structureChaptered,
          'content': '',
          'word_count': wordCount,
        },
        where: 'id = ?',
        whereArgs: [docId],
      );
    }
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  /// 清空全部本地业务数据（保留账号，用于重新从云端拉取）
  Future<void> clearAll() async {
    final db = await database;
    await db.delete('document_tags');
    await db.delete('document_versions');
    await db.delete('chapters');
    await db.delete('volumes');
    await db.delete('documents');
    await db.delete('tags');
    await db.delete('categories');
    await db.delete('library_entries');
  }

  /// 初始化 FFI（Windows / Linux / macOS 桌面端需要）
  static void initFfi() {
    if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
    }
  }
}
