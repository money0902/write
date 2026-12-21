import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:uuid/uuid.dart';

import '../models/ai_conversation.dart';
import 'ai_service.dart';

/// 多话题 AI 对话存储：所有会话（线程）持久化到 SharedPreferences，
/// 供「AI 助手页」与「工作台浮窗助手」共享。
class AiConversationStore extends ChangeNotifier {
  static const _prefKey = 'ai_conversations_v2';
  static const _legacyKey = 'ai_chat_history';
  static const _uuid = Uuid();

  final List<AiConversation> _items = [];
  String? _activeId;
  bool _loaded = false;

  List<AiConversation> get conversations => List.unmodifiable(_items);
  bool get loaded => _loaded;
  String? get activeId => _activeId;

  AiConversation? get active {
    if (_activeId == null) return null;
    for (final c in _items) {
      if (c.id == _activeId) return c;
    }
    return null;
  }

  /// 读取持久化数据；首次调用时把旧的单会话历史迁移为一条话题。
  Future<void> load() async {
    if (_loaded) return;
    final sp = await SharedPreferences.getInstance();

    final raw = sp.getString(_prefKey);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final data = jsonDecode(raw);
        if (data is List) {
          for (final e in data) {
            if (e is Map) {
              _items.add(AiConversation.fromJson(
                  Map<String, dynamic>.from(e)));
            }
          }
        }
      } catch (_) {
        // 数据损坏时忽略，回退到空/旧格式
      }
    }

    if (_items.isEmpty) {
      final legacy = sp.getString(_legacyKey);
      if (legacy != null && legacy.trim().isNotEmpty) {
        try {
          final data = jsonDecode(legacy);
          if (data is List && data.isNotEmpty) {
            final msgs = <ChatMessage>[];
            for (final e in data) {
              if (e is Map && e['role'] is String) {
                msgs.add(ChatMessage(e['role'] as String,
                    (e['content'] as String?) ?? ''));
              }
            }
            if (msgs.isNotEmpty) {
              final now = DateTime.now();
              _items.add(AiConversation(
                id: _uuid.v4(),
                title: _titleFrom(msgs),
                messages: msgs,
                createdAt: now,
                updatedAt: now,
              ));
            }
          }
        } catch (_) {
          // 忽略旧数据解析失败
        }
      }
    }

    _items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _activeId = _items.isNotEmpty ? _items.first.id : null;
    _loaded = true;
    notifyListeners();
  }

  AiConversation newConversation({String? title}) {
    final now = DateTime.now();
    final conv = AiConversation(
      id: _uuid.v4(),
      title: (title == null || title.trim().isEmpty) ? '新对话' : title.trim(),
      createdAt: now,
      updatedAt: now,
    );
    _items.insert(0, conv);
    _activeId = conv.id;
    notifyListeners();
    _persist();
    return conv;
  }

  /// 若不存在任何话题则创建一条并返回；否则返回当前激活话题。
  AiConversation ensureActive() => active ?? newConversation();

  void select(String id) {
    if (_activeId == id) return;
    _activeId = id;
    notifyListeners();
  }

  void rename(String id, String title) {
    final t = title.trim();
    if (t.isEmpty) return;
    for (final c in _items) {
      if (c.id == id) {
        c.title = t;
        c.updatedAt = DateTime.now();
      }
    }
    notifyListeners();
    _persist();
  }

  void clearMessages(String id) {
    for (final c in _items) {
      if (c.id == id) {
        c.messages.clear();
        c.updatedAt = DateTime.now();
      }
    }
    notifyListeners();
    _persist();
  }

  void delete(String id) {
    _items.removeWhere((c) => c.id == id);
    if (_activeId == id) {
      _activeId = _items.isNotEmpty ? _items.first.id : null;
    }
    notifyListeners();
    _persist();
  }

  /// 会话内容变更后调用：刷新标题（首次用户消息自动命名）/ 时间并持久化。
  void markUpdated(AiConversation conv) {
    conv.updatedAt = DateTime.now();
    if (conv.title.isEmpty || conv.title == '新对话') {
      conv.title = _titleFrom(conv.messages);
    }
    notifyListeners();
    _persist();
  }

  /// 把该会话置顶（按最近使用排序）。
  void bump(AiConversation conv) {
    final i = _items.indexOf(conv);
    if (i > 0) {
      _items.removeAt(i);
      _items.insert(0, conv);
    }
    notifyListeners();
  }

  String _titleFrom(List<ChatMessage> msgs) {
    for (final m in msgs) {
      if (m.role == 'user') {
        final t = m.content.trim().replaceAll(RegExp(r'\s+'), ' ');
        if (t.isNotEmpty) {
          return t.length > 18 ? '${t.substring(0, 18)}…' : t;
        }
      }
    }
    return '新对话';
  }

  Future<void> _persist() async {
    try {
      final sp = await SharedPreferences.getInstance();
      await sp.setString(
          _prefKey, jsonEncode(_items.map((c) => c.toJson()).toList()));
    } catch (_) {
      // 持久化失败不影响内存会话
    }
  }
}
