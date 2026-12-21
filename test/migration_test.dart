import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:write/core/constants/app_constants.dart';
import 'package:write/core/utils/text_utils.dart';
import 'package:write/data/database/app_database.dart';
import 'package:write/data/models/library_entry.dart';
import 'package:write/data/models/volume_chapter.dart';
import 'package:write/data/repositories/document_repository.dart';
import 'package:write/data/repositories/library_repository.dart';

const _userId = 'test-user-uuid';

Future<String> _tempPath(String name) async {
  final dir = await Directory.systemTemp.createTemp('write_test_');
  return '${dir.path}${Platform.pathSeparator}$name';
}

/// 构造一个 v4 结构的旧库：
/// documents 缺 daily_goal / genre，chapters 缺 status，library_entries 缺 document_id，
/// 并写入一篇平铺(flat)小说，用于验证「只增不减」的增量迁移与数据迁移。
Future<void> _createLegacyDb(String path) async {
  final db = await databaseFactory.openDatabase(
    path,
    options: OpenDatabaseOptions(version: 4, onCreate: (db, v) async {
      await db.execute('''
        CREATE TABLE documents (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          uuid TEXT UNIQUE,
          user_id TEXT NOT NULL,
          title TEXT NOT NULL,
          structure TEXT NOT NULL DEFAULT 'flat',
          doc_type TEXT NOT NULL DEFAULT 'general',
          category_id INTEGER,
          cover TEXT,
          summary TEXT NOT NULL DEFAULT '',
          status TEXT NOT NULL DEFAULT 'draft',
          target_words INTEGER NOT NULL DEFAULT 0,
          content TEXT NOT NULL DEFAULT '',
          is_favorite INTEGER NOT NULL DEFAULT 0,
          is_deleted INTEGER NOT NULL DEFAULT 0,
          word_count INTEGER NOT NULL DEFAULT 0,
          sort_order INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )''');
      await db.execute('''
        CREATE TABLE chapters (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          uuid TEXT UNIQUE,
          user_id TEXT NOT NULL,
          document_id INTEGER NOT NULL,
          volume_id INTEGER,
          title TEXT NOT NULL,
          content TEXT NOT NULL DEFAULT '',
          word_count INTEGER NOT NULL DEFAULT 0,
          sort_order INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )''');
      await db.execute('''
        CREATE TABLE library_entries (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          uuid TEXT UNIQUE,
          user_id TEXT NOT NULL,
          type TEXT NOT NULL,
          title TEXT NOT NULL,
          content TEXT NOT NULL DEFAULT '',
          fields TEXT NOT NULL DEFAULT '{}',
          color INTEGER NOT NULL DEFAULT 1978480,
          is_favorite INTEGER NOT NULL DEFAULT 0,
          sort_order INTEGER NOT NULL DEFAULT 0,
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL
        )''');
    }),
  );
  await db.insert('documents', {
    'uuid': 'doc-uuid-1',
    'user_id': _userId,
    'title': '我知道',
    'structure': 'flat',
    'doc_type': 'novel',
    'summary': '旧版平铺小说',
    'content': '夜色渐深，少年推开了那扇门。他知道自己再也不会回到山下了。',
    'word_count': 0,
    'created_at': '2026-10-17T10:00:00.000',
    'updated_at': '2026-10-17T10:00:00.000',
  });
  await db.close();
}

Future<List<String>> _columns(Database db, String table) async {
  final rows = await db.rawQuery('PRAGMA table_info($table)');
  return [for (final r in rows) r['name'] as String];
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('v4 → v6 增量迁移', () {
    test('补齐新列且不丢旧数据（daily_goal/status/document_id/genre）', () async {
      final path = await _tempPath('legacy.db');
      await _createLegacyDb(path);

      final app = AppDatabase.forTest(path);
      final db = await app.database;

      expect(await _columns(db, 'documents'), containsAll(['daily_goal', 'genre']));
      expect(await _columns(db, 'chapters'), contains('status'));
      expect(await _columns(db, 'library_entries'), contains('document_id'));

      final version =
          (await db.rawQuery('PRAGMA user_version')).first.values.first as int;
      expect(version, AppConstants.dbVersion);

      await db.close();
    });

    test('平铺小说迁移成「第一卷 + 正文」，内容一字不丢', () async {
      final path = await _tempPath('legacy_data.db');
      await _createLegacyDb(path);

      final app = AppDatabase.forTest(path);
      final db = await app.database;

      final docs = await db.query('documents');
      expect(docs, hasLength(1));
      expect(docs.first['structure'], AppConstants.structureChaptered);
      expect(docs.first['content'], '');

      final volumes = await db.query('volumes');
      expect(volumes, hasLength(1));
      expect(volumes.first['title'], '第一卷');

      final chapters = await db.query('chapters');
      expect(chapters, hasLength(1));
      expect(chapters.first['title'], '正文');
      expect(chapters.first['content'],
          '夜色渐深，少年推开了那扇门。他知道自己再也不会回到山下了。');
      expect(
          chapters.first['word_count'],
          TextUtils.countWords(
              '夜色渐深，少年推开了那扇门。他知道自己再也不会回到山下了。'));
      expect(chapters.first['status'], AppConstants.chapterDraft);

      // 幂等：再次打开不会重复造章
      final app2 = AppDatabase.forTest(path);
      final db2 = await app2.database;
      expect(await db2.query('volumes'), hasLength(1));
      expect(await db2.query('chapters'), hasLength(1));

      await db.close();
      await db2.close();
    });
  });

  group('章节排序 / 字数', () {
    late AppDatabase app;
    late LibraryRepository repo;
    late int docId;
    late Chapter c1;
    late Chapter c2;
    late Chapter c3;

    setUp(() async {
      final path = await _tempPath('chapters.db');
      app = AppDatabase.forTest(path);
      repo = LibraryRepository(app);
      final db = await app.database;
      docId = await db.insert('documents', {
        'uuid': 'book-uuid',
        'user_id': _userId,
        'title': '测试书',
        'structure': 'chaptered',
        'doc_type': 'novel',
        'content': '',
        'created_at': '2026-10-17T10:00:00.000',
        'updated_at': '2026-10-17T10:00:00.000',
      });
      const now = '2026-10-17T10:00:00.000';
      c1 = await repo.addChapter(Chapter(
          uuid: 'c1',
          userId: _userId,
          documentId: docId,
          title: '第一章',
          content: '春',
          wordCount: 1,
          sortOrder: 0,
          createdAt: now,
          updatedAt: now));
      c2 = await repo.addChapter(Chapter(
          uuid: 'c2',
          userId: _userId,
          documentId: docId,
          title: '第二章',
          content: '春风又绿江南岸',
          wordCount: 7,
          sortOrder: 1,
          createdAt: now,
          updatedAt: now));
      c3 = await repo.addChapter(Chapter(
          uuid: 'c3',
          userId: _userId,
          documentId: docId,
          title: '第三章',
          content: '明月何时照我还',
          wordCount: 7,
          sortOrder: 2,
          createdAt: now,
          updatedAt: now));
    });

    test('reorderChapters 按给定顺序写回 sort_order', () async {
      await repo.reorderChapters([c3.id!, c1.id!, c2.id!]);
      final list = await repo.getChapters(docId);
      expect([for (final c in list) c.title],
          ['第三章', '第一章', '第二章']);
      expect([for (final c in list) c.sortOrder], [0, 1, 2]);
    });

    test('recomputeDocumentStats 汇总各章字数', () async {
      await repo.recomputeDocumentStats(docId);
      final db = await app.database;
      final rows =
          await db.query('documents', where: 'id = ?', whereArgs: [docId]);
      expect(rows.first['word_count'], 1 + 7 + 7);
    });

    test('mergeChapters 合并内容并删除后一章', () async {
      await repo.mergeChapters(c1.id!, c2.id!);
      final list = await repo.getChapters(docId);
      expect(list, hasLength(2));
      expect(list.first.content, '春\n\n春风又绿江南岸');
      expect(list.first.wordCount,
          TextUtils.countWords('春\n\n春风又绿江南岸'));
      expect(list.map((e) => e.title), contains('第三章'));
    });

    test('setChapterStatus 写回章节状态', () async {
      await repo.setChapterStatus(c2.id!, AppConstants.chapterDone);
      final list = await repo.getChapters(docId);
      expect(list[1].status, AppConstants.chapterDone);
    });
  });

  group('大纲 JSON（library_entries.fields）', () {
    test('fields 以 JSON 存库、解析后结构不变', () async {
      final path = await _tempPath('lib.db');
      final app = AppDatabase.forTest(path);
      final repo = LibraryRepository(app);
      final db = await app.database;

      const raw = '第一卷：少年下山\n第二卷：初入江湖';
      final src = LibraryEntry(
        uuid: 'outline-1',
        userId: _userId,
        type: AppConstants.libOutline,
        title: '全书大纲',
        content: '',
        fields: {
          'raw': raw,
          'chapters': [
            {'no': 1, 'title': '第一章'}
          ],
        },
        documentId: null,
        createdAt: '2026-10-17T10:00:00.000',
        updatedAt: '2026-10-17T10:00:00.000',
      );
      final saved = await repo.addEntry(src);
      expect(saved.id, isNotNull);

      final list = await repo.getEntries(_userId, type: AppConstants.libOutline);
      expect(list, hasLength(1));
      final back = list.first;
      expect(back.field('raw'), raw);
      expect(back.fields['chapters'], isA<List<dynamic>>());
      expect((back.fields['chapters'] as List).first['no'], 1);

      // 远端结构里 fields 是对象而非 JSON 字符串
      final remote = back.toRemote();
      expect(remote['fields'], isA<Map<String, dynamic>>());
      expect(remote['document_id'], isNull);

      await db.close();
    });

    test('getEntries 支持按书 / 只看全局过滤', () async {
      final path = await _tempPath('lib_scope.db');
      final app = AppDatabase.forTest(path);
      final repo = LibraryRepository(app);
      final db = await app.database;
      const now = '2026-10-17T10:00:00.000';

      await repo.addEntry(LibraryEntry(
          uuid: 'g1',
          userId: _userId,
          type: AppConstants.libCharacter,
          title: '全局人物',
          createdAt: now,
          updatedAt: now));
      await repo.addEntry(LibraryEntry(
          uuid: 'b1',
          userId: _userId,
          type: AppConstants.libCharacter,
          title: '书中人物',
          documentId: 1,
          createdAt: now,
          updatedAt: now));

      final globals =
          await repo.getEntries(_userId, type: AppConstants.libCharacter, globalOnly: true);
      expect([for (final e in globals) e.title], ['全局人物']);

      final inBook = await repo.getEntries(_userId,
          type: AppConstants.libCharacter, documentId: 1);
      expect([for (final e in inBook) e.title], ['书中人物']);

      await db.close();
    });
  });

  group('注册后旧数据迁移（数据安全）', () {
    test('foreignUserData 只统计其它账号，transferUserData 搬迁业务数据', () async {
      final path = await _tempPath('transfer.db');
      final app = AppDatabase.forTest(path);
      final repo = DocumentRepository(app);
      final db = await app.database;
      const now = '2026-10-17T10:00:00.000';

      await db.insert('documents', {
        'uuid': 'd-old',
        'user_id': 'old-user',
        'title': '旧文稿',
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('library_entries', {
        'uuid': 'e-old',
        'user_id': 'old-user',
        'type': 'character',
        'title': '旧人物',
        'created_at': now,
        'updated_at': now,
      });
      await db.insert('documents', {
        'uuid': 'd-new',
        'user_id': 'new-user',
        'title': '新账号文稿',
        'created_at': now,
        'updated_at': now,
      });

      final foreign = await repo.foreignUserData('new-user');
      expect(foreign.userIds, ['old-user']);
      expect(foreign.documents, 1);
      expect(foreign.libraryEntries, 1);

      await repo.transferUserData(
          fromUserIds: foreign.userIds, toUserId: 'new-user');

      final after = await repo.foreignUserData('new-user');
      expect(after.userIds, isEmpty);
      expect(after.documents, 0);
      final rows =
          await db.query('documents', orderBy: 'id ASC');
      expect([for (final r in rows) r['user_id']],
          ['new-user', 'new-user']);
      expect(rows.first['uuid'], 'd-old', reason: '迁移只改归属，不丢数据');

      await db.close();
    });
  });
}
