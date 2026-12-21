import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';

import '../core/utils/text_utils.dart';
import '../data/models/library_entry.dart';
import '../data/repositories/library_repository.dart';
import '../data/services/sync_service.dart';

const _uuid = Uuid();

/// 设定资料库（人物 / 世界观 / 灵感 / 时间线）状态管理
class LibraryProvider extends ChangeNotifier {
  final LibraryRepository _repo;
  LibraryProvider(this._repo);

  String _userId = '';
  String get userId => _userId;

  SyncService? _sync;
  void attachSync(SyncService sync) => _sync = sync;

  List<LibraryEntry> _entries = [];
  bool _loading = false;
  Timer? _pushTimer;

  bool get loading => _loading;
  List<LibraryEntry> get entries => _entries;

  List<LibraryEntry> byType(String type) =>
      _entries.where((e) => e.type == type).toList();

  /// 某本书的设定条目（含 [type] 过滤）
  List<LibraryEntry> forDocument(int documentId, {String? type}) => _entries
      .where((e) =>
          e.documentId == documentId && (type == null || e.type == type))
      .toList();

  /// 全局资料库条目（不属于任何书）
  List<LibraryEntry> globals({String? type}) => _entries
      .where((e) => e.documentId == null && (type == null || e.type == type))
      .toList();

  int countOf(String type) =>
      _entries.where((e) => e.type == type).length;

  /// 资料库内存搜索（标题 / 内容 / 结构化字段）
  List<LibraryEntry> search(String keyword) {
    final k = keyword.trim().toLowerCase();
    if (k.isEmpty) return const [];
    return _entries.where((e) {
      if (e.title.toLowerCase().contains(k)) return true;
      if (e.content.toLowerCase().contains(k)) return true;
      for (final v in e.fields.values) {
        if (v.toString().toLowerCase().contains(k)) return true;
      }
      return false;
    }).toList();
  }

  bool get isEmpty => _entries.isEmpty;

  Future<void> init(String userId) async {
    _userId = userId;
    await loadAll();
  }

  Future<void> loadAll() async {
    _loading = true;
    notifyListeners();
    try {
      _entries = await _repo.getEntries(_userId);
    } finally {
      // 出错也必须复位，避免 loading 卡死
      _loading = false;
      notifyListeners();
    }
  }

  void _schedulePush() {
    if (_sync == null || _userId.isEmpty) return;
    _pushTimer?.cancel();
    _pushTimer = Timer(const Duration(milliseconds: 1500), () {
      _sync!.pushAll(_userId).catchError((_) {});
    });
  }

  Future<LibraryEntry> create({
    required String type,
    required String title,
    String content = '',
    Map<String, dynamic>? fields,
    int? color,
    int? documentId,
  }) async {
    final now = DateUtils2.now();
    final e = LibraryEntry(
      uuid: _uuid.v4(),
      userId: _userId,
      type: type,
      title: title.trim().isEmpty ? '未命名' : title.trim(),
      content: content,
      fields: fields,
      color: color ?? 0xFF2F5D50,
      sortOrder: _entries.length,
      documentId: documentId,
      createdAt: now,
      updatedAt: now,
    );
    final saved = await _repo.addEntry(e);
    await loadAll();
    _schedulePush();
    return saved;
  }

  /// 把全局条目复制进某本书（复制而非引用，避免一致性复杂度）
  Future<LibraryEntry> copyToDocument(LibraryEntry src, int documentId) async {
    final now = DateUtils2.now();
    final copy = LibraryEntry(
      uuid: _uuid.v4(),
      userId: _userId,
      type: src.type,
      title: src.title,
      content: src.content,
      fields: src.fields,
      color: src.color,
      sortOrder: _entries.length,
      documentId: documentId,
      createdAt: now,
      updatedAt: now,
    );
    final saved = await _repo.addEntry(copy);
    await loadAll();
    _schedulePush();
    return saved;
  }

  Future<void> update(LibraryEntry e) async {
    final updated = e.copyWith(updatedAt: DateUtils2.now());
    await _repo.updateEntry(updated);
    final idx = _entries.indexWhere((x) => x.id == updated.id);
    if (idx != -1) _entries[idx] = updated;
    notifyListeners();
    _schedulePush();
  }

  Future<void> toggleFavorite(LibraryEntry e) async {
    await update(e.copyWith(isFavorite: !e.isFavorite));
  }

  Future<void> delete(LibraryEntry e) async {
    final uuid = e.uuid;
    await _repo.deleteEntry(e.id!);
    await loadAll();
    if (uuid != null) await _sync?.deleteRemote('library_entries', uuid);
    _schedulePush();
  }

  @override
  void dispose() {
    _pushTimer?.cancel();
    super.dispose();
  }
}
