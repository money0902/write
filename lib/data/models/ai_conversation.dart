import '../services/ai_service.dart';

/// 一个 AI 对话话题（线程）。多条话题并存，互不覆盖。
class AiConversation {
  final String id;
  String title;
  final List<ChatMessage> messages;
  final DateTime createdAt;
  DateTime updatedAt;

  AiConversation({
    required this.id,
    required this.title,
    List<ChatMessage>? messages,
    required this.createdAt,
    required this.updatedAt,
  }) : messages = messages ?? [];

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
        'messages': messages.map((m) => m.toMap()).toList(),
      };

  factory AiConversation.fromJson(Map<String, dynamic> j) {
    final rawMsgs = (j['messages'] as List?) ?? const [];
    final msgs = <ChatMessage>[];
    for (final e in rawMsgs) {
      if (e is Map && e['role'] is String) {
        msgs.add(ChatMessage(e['role'] as String,
            (e['content'] as String?) ?? ''));
      }
    }
    return AiConversation(
      id: (j['id'] as String?) ?? '',
      title: (j['title'] as String?) ?? '新对话',
      messages: msgs,
      createdAt: DateTime.tryParse((j['createdAt'] as String?) ?? '') ??
          DateTime.now(),
      updatedAt: DateTime.tryParse((j['updatedAt'] as String?) ?? '') ??
          DateTime.now(),
    );
  }
}
