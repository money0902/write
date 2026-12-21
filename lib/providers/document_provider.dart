import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../core/constants/app_constants.dart';
import '../core/utils/text_utils.dart';
import '../data/models/category.dart';
import '../data/models/document.dart';
import '../data/models/library_entry.dart';
import '../data/models/user_version.dart';
import '../data/models/volume_chapter.dart';
import '../data/repositories/document_repository.dart';
import '../data/repositories/library_repository.dart';
import '../data/services/sync_service.dart';

enum DocFilter { all, favorite, recent, trash }

const _uuid = Uuid();

class DocumentProvider extends ChangeNotifier {
  final DocumentRepository _docs;
  final LibraryRepository _lib;
  DocumentProvider(this._docs, this._lib);

  String _userId = '';
  String get userId => _userId;

  SyncService? _sync;
  void attachSync(SyncService sync) => _sync = sync;

  List<Document> _documents = [];
  List<Category> _categories = [];
  List<Tag> _tags = [];
  bool _loading = false;

  DocFilter _filter = DocFilter.all;
  int? _categoryFilter;
  String _keyword = '';

  // 当前编辑
  Document? _current;
  int? _currentChapterId;
  List<Volume> _volumes = [];
  List<Chapter> _chapters = [];

  // 自动保存
  Timer? _autosaveTimer;
  Timer? _pushTimer;
  bool _dirty = false;
  String _saveStateText = '';

  // getters
  bool get loading => _loading;
  List<Category> get categories => _categories;
  List<Tag> get tags => _tags;
  DocFilter get filter => _filter;
  int? get categoryFilter => _categoryFilter;
  String get keyword => _keyword;
  Document? get current => _current;
  int? get currentChapterId => _currentChapterId;
  List<Volume> get volumes => _volumes;
  List<Chapter> get chapters => _chapters;
  bool get dirty => _dirty;
  String get saveStateText => _saveStateText;

  List<Document> get documents => _documents;
  List<Document> get favorites => _documents.where((d) => d.isFavorite).toList();
  List<Document> get trash => _documents.where((d) => d.isDeleted).toList();

  int get totalWords => _documents.fold(0, (sum, d) => sum + d.wordCount);
  int get totalCount => _documents.where((d) => !d.isDeleted).length;

  Future<void> init(String userId) async {
    _userId = userId;
    await loadAll();
    await loadCategories();
    await loadTags();
  }

  /// 同步完成后重新载入本地数据
  Future<void> refreshFromLocal() async {
    await loadAll();
    await loadCategories();
    await loadTags();
  }

  Future<void> loadAll() async {
    _loading = true;
    notifyListeners();
    try {
      _documents = await _docs.getDocuments(_userId, includeDeleted: true);
    } finally {
      // 出错也必须复位，否则书架 loading 永远为 true → 转圈卡死
      _loading = false;
      notifyListeners();
    }
  }

  Future<void> loadCategories() async {
    _categories = await _lib.getCategories(_userId);
    notifyListeners();
  }

  Future<void> loadTags() async {
    _tags = await _lib.getTags(_userId);
    notifyListeners();
  }

  /// 触发云端推送（防抖）
  void _schedulePush() {
    if (_sync == null || _userId.isEmpty) return;
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(milliseconds: 1500), () {
      _sync!.pushAll(_userId).catchError((_) {});
    });
  }

  // ---------------- 过滤 / 搜索 ----------------
  List<Document> get visibleDocuments {
    List<Document> list;
    if (_filter == DocFilter.trash) {
      list = _documents.where((d) => d.isDeleted).toList();
    } else {
      list = _documents.where((d) => !d.isDeleted).toList();
      if (_filter == DocFilter.favorite) {
        list = list.where((d) => d.isFavorite).toList();
      }
    }
    if (_categoryFilter != null) {
      list = list.where((d) => d.categoryId == _categoryFilter).toList();
    }
    if (_keyword.trim().isNotEmpty) {
      final k = _keyword.trim().toLowerCase();
      list = list
          .where((d) =>
              d.title.toLowerCase().contains(k) ||
              d.content.toLowerCase().contains(k) ||
              d.summary.toLowerCase().contains(k))
          .toList();
    }
    if (_filter == DocFilter.recent) {
      list.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    }
    return list;
  }

  void setFilter(DocFilter f) {
    _filter = f;
    _categoryFilter = null;
    notifyListeners();
  }

  void setCategoryFilter(int? categoryId) {
    _categoryFilter = categoryId;
    _filter = DocFilter.all;
    notifyListeners();
  }

  void setKeyword(String k) {
    _keyword = k;
    notifyListeners();
  }

  // ---------------- 文稿 CRUD ----------------
  Future<Document> createDocument({
    required String title,
    String structure = AppConstants.structureFlat,
    String docType = AppConstants.docTypeGeneral,
    int? categoryId,
  }) async {
    final now = DateUtils2.now();
    final doc = Document(
      uuid: _uuid.v4(),
      userId: _userId,
      title: title.trim().isEmpty ? '未命名文稿' : title.trim(),
      structure: structure,
      docType: docType,
      categoryId: categoryId,
      createdAt: now,
      updatedAt: now,
    );
    final saved = await _docs.create(doc);
    if (structure == AppConstants.structureChaptered) {
      final volume = await _lib.addVolume(Volume(
        uuid: _uuid.v4(),
        userId: _userId,
        documentId: saved.id!,
        title: '第一卷',
        sortOrder: 0,
        createdAt: now,
        updatedAt: now,
      ));
      await _lib.addChapter(Chapter(
        uuid: _uuid.v4(),
        userId: _userId,
        documentId: saved.id!,
        volumeId: volume.id,
        title: '第一章',
        content: '',
        wordCount: 0,
        sortOrder: 0,
        status: AppConstants.chapterDraft,
        createdAt: now,
        updatedAt: now,
      ));
    }
    await loadAll();
    _schedulePush();
    return saved;
  }

  Future<void> updateMeta(Document doc) async {
    final updated = doc.copyWith(updatedAt: DateUtils2.now());
    await _docs.update(updated);
    final idx = _documents.indexWhere((d) => d.id == updated.id);
    if (idx != -1) _documents[idx] = updated;
    if (_current?.id == updated.id) _current = updated;
    notifyListeners();
    _schedulePush();
  }

  Future<void> toggleFavorite(Document doc) async {
    final updated = doc.copyWith(
        isFavorite: !doc.isFavorite, updatedAt: DateUtils2.now());
    await _docs.update(updated);
    final idx = _documents.indexWhere((d) => d.id == doc.id);
    if (idx != -1) _documents[idx] = updated;
    if (_current?.id == doc.id) _current = updated;
    notifyListeners();
    _schedulePush();
  }

  Future<void> softDelete(Document doc) async {
    await _docs.softDelete(doc.id!);
    await loadAll();
    _schedulePush();
  }

  Future<void> restore(Document doc) async {
    await _docs.restore(doc.id!);
    await loadAll();
    _schedulePush();
  }

  Future<void> deleteForever(Document doc) async {
    final uuid = doc.uuid;
    await _docs.deleteForever(doc.id!);
    if (_current?.id == doc.id) _current = null;
    await loadAll();
    if (uuid != null) await _sync?.deleteRemote('documents', uuid);
    _schedulePush();
  }

  /// 清空回收站：彻底删除所有回收站中的文档（§20 功能 9A）。
  /// 返回删除数量。
  Future<int> emptyTrash() async {
    final uuids = await _docs.emptyTrash();
    if (_current != null && _current!.isDeleted) _current = null;
    await loadAll();
    for (final u in uuids) {
      await _sync?.deleteRemote('documents', u);
    }
    _schedulePush();
    return uuids.length;
  }

  // ---------------- 打开 / 编辑 ----------------
  Future<void> openDocument(Document doc) async {
    _current = doc;
    _currentChapterId = null;
    _volumes = [];
    _chapters = [];
    if (doc.isChaptered) {
      _volumes = await _lib.getVolumes(doc.id!);
      _chapters = await _lib.getChapters(doc.id!);
      if (_chapters.isNotEmpty) _currentChapterId = _chapters.first.id;
    }
    notifyListeners();
  }

  /// 只读获取某本书的全部章节（不改变当前打开的书）。
  Future<List<Chapter>> chaptersOf(int documentId) =>
      _lib.getChapters(documentId);

  /// 全书搜索入口（见全文搜索页）
  Future<List<Document>> searchDocuments(String keyword) =>
      _docs.search(_userId, keyword);

  Future<List<Map<String, Object?>>> searchChapters(String keyword) =>
      _docs.searchChapters(_userId, keyword);

  /// 汇总一本书的完整正文：
  /// 分卷章节结构时按顺序拼接各章内容，扁平结构直接取 content。
  Future<String> fullTextOf(Document doc) async {
    if (!doc.isChaptered) return doc.content;
    final chs = await _lib.getChapters(doc.id!);
    final sorted = List<Chapter>.from(chs)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final buf = StringBuffer();
    for (final c in sorted) {
      final t = c.content.trim();
      if (t.isEmpty) continue;
      buf.writeln(c.title);
      buf.writeln(t);
      buf.writeln();
    }
    return buf.toString().trim();
  }

  void selectChapter(int chapterId) {
    _currentChapterId = chapterId;
    notifyListeners();
  }

  Chapter? get currentChapter {
    if (_currentChapterId == null) return null;
    try {
      return _chapters.firstWhere((c) => c.id == _currentChapterId);
    } catch (_) {
      return null;
    }
  }

  String get currentContent {
    final c = _current;
    if (c == null) return '';
    if (c.isChaptered) return currentChapter?.content ?? '';
    return c.content;
  }

  /// 编辑内容（自动保存）。注意：不在此处 notifyListeners，
  /// 以免每次按键触发编辑器整页重建（长文会卡顿）。
  void onContentChanged(String text) {
    final c = _current;
    if (c == null) return;
    _dirty = true;
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 1200), () {
      saveCurrent(text, auto: true);
    });
  }

  /// 保存当前文稿/章节
  Future<void> saveCurrent(String text, {bool auto = false}) async {
    final c = _current;
    if (c == null) return;
    final wc = TextUtils.countWords(text);
    final now = DateUtils2.now();

    if (c.isChaptered) {
      final chapter = currentChapter;
      if (chapter == null) return;
      final updated = chapter.copyWith(
          content: text, wordCount: wc, updatedAt: now);
      await _lib.updateChapter(updated);
      final idx = _chapters.indexWhere((e) => e.id == chapter.id);
      if (idx != -1) _chapters[idx] = updated;
      final total = _chapters.fold<int>(0, (s, e) => s + e.wordCount);
      final docUpdated = c.copyWith(wordCount: total, updatedAt: now);
      await _docs.update(docUpdated);
      _syncDocumentList(docUpdated);
      _current = docUpdated;
    } else {
      final updated = c.copyWith(content: text, wordCount: wc, updatedAt: now);
      await _docs.update(updated);
      _syncDocumentList(updated);
      _current = updated;
    }
    _dirty = false;
    _saveStateText = '已保存 ${DateUtils2.format(DateTime.now())}';
    _schedulePush();
  }

  void _syncDocumentList(Document updated) {
    final idx = _documents.indexWhere((d) => d.id == updated.id);
    if (idx != -1) _documents[idx] = updated;
  }

  /// 手动保存并生成版本快照
  Future<void> createSnapshot(String reason) async {
    final c = _current;
    if (c == null) return;
    final text = currentContent;
    await _docs.addVersion(DocumentVersion(
      uuid: _uuid.v4(),
      userId: _userId,
      documentId: c.id!,
      chapterId: c.isChaptered ? _currentChapterId : null,
      title: c.isChaptered ? (currentChapter?.title ?? c.title) : c.title,
      content: text,
      wordCount: TextUtils.countWords(text),
      reason: reason,
      createdAt: DateUtils2.now(),
    ));
    _schedulePush();
  }

  Future<List<DocumentVersion>> versions({int? chapterId}) async {
    if (_current == null) return [];
    return _docs.getVersions(_current!.id!, chapterId: chapterId);
  }

  /// 删除某个版本快照（版本分支管理用）。
  Future<void> deleteVersion(int id) async {
    await _docs.deleteVersion(id);
    _schedulePush();
  }

  void closeDocument() {
    _autosaveTimer?.cancel();
    _current = null;
    _currentChapterId = null;
    _volumes = [];
    _chapters = [];
    notifyListeners();
  }

  // ---------------- 章节 / 卷 ----------------
  Future<void> reloadStructure() async {
    final c = _current;
    if (c == null || !c.isChaptered) return;
    _volumes = await _lib.getVolumes(c.id!);
    _chapters = await _lib.getChapters(c.id!);
    notifyListeners();
  }

  Future<void> addChapter({int? volumeId, String title = '新章节'}) async {
    final c = _current;
    if (c == null) return;
    final now = DateUtils2.now();
    final saved = await _lib.addChapter(Chapter(
      uuid: _uuid.v4(),
      userId: _userId,
      documentId: c.id!,
      volumeId: volumeId,
      title: title,
      content: '',
      wordCount: 0,
      sortOrder: _chapters.length,
      createdAt: now,
      updatedAt: now,
    ));
    await reloadStructure();
    _currentChapterId = saved.id;
    notifyListeners();
    _schedulePush();
  }

  Future<void> addVolume() async {
    final c = _current;
    if (c == null) return;
    final now = DateUtils2.now();
    await _lib.addVolume(Volume(
      uuid: _uuid.v4(),
      userId: _userId,
      documentId: c.id!,
      title: '第 ${_volumes.length + 1} 卷',
      sortOrder: _volumes.length,
      createdAt: now,
      updatedAt: now,
    ));
    await reloadStructure();
    _schedulePush();
  }

  Future<void> renameChapter(Chapter ch, String title) async {
    await _lib.updateChapter(
        ch.copyWith(title: title, updatedAt: DateUtils2.now()));
    await reloadStructure();
    _schedulePush();
  }

  /// 更新指定章节正文（全局查找替换用）。
  Future<void> updateChapterContent(Chapter ch, String content) async {
    final wc = TextUtils.countWords(content);
    final updated = ch.copyWith(
        content: content, wordCount: wc, updatedAt: DateUtils2.now());
    await _lib.updateChapter(updated);
    final idx = _chapters.indexWhere((e) => e.id == ch.id);
    if (idx != -1) _chapters[idx] = updated;
    if (_current != null) {
      final total = _chapters.fold<int>(0, (s, e) => s + e.wordCount);
      final docUpdated =
          _current!.copyWith(wordCount: total, updatedAt: DateUtils2.now());
      await _docs.update(docUpdated);
      _current = docUpdated;
    }
    _schedulePush();
    notifyListeners();
  }

  Future<void> deleteChapter(Chapter ch) async {
    final uuid = ch.uuid;
    if (ch.id == _currentChapterId) {
      await saveCurrent(currentContent, auto: true).catchError((_) {});
    }
    await _lib.deleteChapter(ch.id!);
    if (_current != null) {
      await _lib.recomputeDocumentStats(_current!.id!);
    }
    await reloadStructure();
    if (_currentChapterId == ch.id) {
      _currentChapterId = _chapters.isNotEmpty ? _chapters.first.id : null;
    }
    if (uuid != null) await _sync?.deleteRemote('chapters', uuid);
    notifyListeners();
    _schedulePush();
  }

  // ---------------- 小说工作台：章节管理 ----------------

  /// 新建小说（向导）：建书 + 第一卷 + 第一章 + 设定条目，一步到位
  Future<Document> createNovel({
    required String title,
    String genre = '',
    String status = AppConstants.statusSerial,
    int targetWords = 0,
    int dailyGoal = 0,
    String summary = '',
    List<Map<String, String>> characters = const [],
    List<Map<String, String>> worlds = const [],
    Map<String, dynamic>? outline,
  }) async {
    final now = DateUtils2.now();
    final doc = Document(
      uuid: _uuid.v4(),
      userId: _userId,
      title: title.trim().isEmpty ? '未命名小说' : title.trim(),
      structure: AppConstants.structureChaptered,
      docType: AppConstants.docTypeNovel,
      summary: summary,
      genre: genre,
      status: status,
      targetWords: targetWords,
      dailyGoal: dailyGoal,
      createdAt: now,
      updatedAt: now,
    );
    final saved = await _docs.create(doc);
    final docId = saved.id!;

    final volume = await _lib.addVolume(Volume(
      uuid: _uuid.v4(),
      userId: _userId,
      documentId: docId,
      title: '第一卷',
      sortOrder: 0,
      createdAt: now,
      updatedAt: now,
    ));

    await _lib.addChapter(Chapter(
      uuid: _uuid.v4(),
      userId: _userId,
      documentId: docId,
      volumeId: volume.id,
      title: '第一章',
      content: '',
      wordCount: 0,
      sortOrder: 0,
      status: AppConstants.chapterDraft,
      createdAt: now,
      updatedAt: now,
    ));

    for (final ch in characters) {
      final name = (ch['name'] ?? '').trim();
      if (name.isEmpty) continue;
      await _lib.addEntry(LibraryEntry(
        uuid: _uuid.v4(),
        userId: _userId,
        type: AppConstants.libCharacter,
        title: name,
        content: ch['desc'] ?? '',
        fields: {
          'role': ch['role'] ?? '',
          'personality': ch['personality'] ?? '',
          'appearance': ch['appearance'] ?? '',
          'relationships': ch['relationships'] ?? ch['relations'] ?? '',
        },
        documentId: docId,
        createdAt: now,
        updatedAt: now,
      ));
    }

    for (final w in worlds) {
      final name = (w['name'] ?? '').trim();
      if (name.isEmpty) continue;
      await _lib.addEntry(LibraryEntry(
        uuid: _uuid.v4(),
        userId: _userId,
        type: AppConstants.libWorld,
        title: name,
        content: w['content'] ?? '',
        documentId: docId,
        createdAt: now,
        updatedAt: now,
      ));
    }

    if (outline != null) {
      await _lib.addEntry(LibraryEntry(
        uuid: _uuid.v4(),
        userId: _userId,
        type: AppConstants.libOutline,
        title: '全书大纲',
        content: '',
        fields: outline,
        documentId: docId,
        createdAt: now,
        updatedAt: now,
      ));
    }

    await loadAll();
    _schedulePush();
    return saved;
  }

  /// 拖拽排序后写回顺序
  Future<void> reorderChapters(List<int> orderedIds) async {
    await _lib.reorderChapters(orderedIds);
    await reloadStructure();
    _schedulePush();
  }

  Future<void> duplicateChapter(Chapter ch) async {
    final copy = await _lib.duplicateChapter(ch.id!);
    await reloadStructure();
    if (copy?.id != null) _currentChapterId = copy!.id;
    notifyListeners();
    _schedulePush();
  }

  /// 合并到下一章
  Future<void> mergeChapterWithNext(Chapter ch) async {
    final idx = _chapters.indexWhere((c) => c.id == ch.id);
    if (idx == -1 || idx + 1 >= _chapters.length) return;
    final next = _chapters[idx + 1];
    await _lib.mergeChapters(ch.id!, next.id!);
    if (_current != null) {
      await _lib.recomputeDocumentStats(_current!.id!);
    }
    await reloadStructure();
    _currentChapterId = ch.id;
    notifyListeners();
    _schedulePush();
  }

  Future<void> setChapterStatus(Chapter ch, String status) async {
    await _lib.setChapterStatus(ch.id!, status);
    await reloadStructure();
    _schedulePush();
  }

  Future<void> moveChapterToVolume(Chapter ch, int? volumeId) async {
    await _lib.moveChapterToVolume(ch.id!, volumeId);
    await reloadStructure();
    _schedulePush();
  }

  /// 删除卷（卷内章节变为无卷）
  Future<void> deleteVolume(Volume v) async {
    await _lib.deleteVolume(v.id!);
    await reloadStructure();
    _schedulePush();
  }

  /// 每个文稿的章节数（书架用）
  Future<Map<int, int>> chapterCounts() => _lib.chapterCounts(_userId);

  // ---------------- 分类 ----------------
  Future<void> addCategory(String name, Color color) async {
    await _lib.addCategory(Category(
      uuid: _uuid.v4(),
      userId: _userId,
      name: name,
      color: color.toARGB32(),
      sortOrder: _categories.length,
      createdAt: DateUtils2.now(),
      updatedAt: DateUtils2.now(),
    ));
    await loadCategories();
    _schedulePush();
  }

  Future<void> deleteCategory(int id) async {
    final cat = _categories.firstWhere((c) => c.id == id,
        orElse: () => Category(
            userId: _userId, name: '', createdAt: '', updatedAt: ''));
    final uuid = cat.uuid;
    await _lib.deleteCategory(id);
    await loadCategories();
    await loadAll();
    if (uuid != null) await _sync?.deleteRemote('categories', uuid);
    _schedulePush();
  }

  // ---------------- 标签 ----------------
  Future<void> addTag(String name) async {
    await _lib.addTag(Tag(
        uuid: _uuid.v4(),
        userId: _userId,
        name: name,
        createdAt: DateUtils2.now()));
    await loadTags();
    _schedulePush();
  }

  Future<void> deleteTag(int id) async {
    final tag =
        _tags.firstWhere((t) => t.id == id, orElse: () => Tag(userId: _userId, name: '', createdAt: ''));
    final uuid = tag.uuid;
    await _lib.deleteTag(id);
    await loadTags();
    if (uuid != null) await _sync?.deleteRemote('tags', uuid);
    _schedulePush();
  }

  Future<void> setDocumentTags(int docId, List<int> tagIds) async {
    await _lib.setDocumentTags(docId, tagIds, _userId);
    notifyListeners();
    _schedulePush();
  }

  Future<List<int>> getDocumentTagIds(int docId) => _lib.getTagIds(docId);

  Future<Map<String, int>> writingStats() => _docs.getWritingStats(_userId);

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _pushTimer?.cancel();
    super.dispose();
  }
}
