import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../core/config/ai_config.dart';
import 'supabase_service.dart';

/// AI 调用异常（携带面向用户的中文提示）
class AiException implements Exception {
  final String message;
  AiException(this.message);
  @override
  String toString() => message;
}

/// 多轮对话消息
class ChatMessage {
  final String role; // system / user / assistant
  final String content;
  const ChatMessage(this.role, this.content);
  Map<String, String> toMap() => {'role': role, 'content': content};
}

/// AI 服务：优先走本地 Key 直连（调试用），否则经由 Supabase Edge Function 中转。
class AiService {
  const AiService();

  static const Map<String, String> _systemPrompts = {
    'continue':
        '你是专业写作助手。请紧接用户提供的文字自然续写，保持原有文风、人称与语气，情节连贯。只输出续写内容，不要解释，也不要重复原文。',
    'polish':
        '你是专业文字编辑。请对用户提供的文字进行润色，使表达更流畅、准确、优美，保留原意与信息。只输出润色后的文字，不要解释。',
    'summarize':
        '你是内容提炼助手。请用简洁的语言提炼用户所给内容的核心要点。只输出提炼结果，不要解释。',
    'condense':
        '你是文字编辑。请在完全保留原意的前提下精简用户提供的文字，去除冗余表达。只输出精简后的文字，不要解释。',
    'outline':
        '你是写作规划助手。请根据用户提供的主题或内容，生成一份层次清晰、结构合理的写作大纲。只输出大纲，不要解释。',
    'extract_outline':
        '你是阅读分析助手。请提取用户所给章节或文章的大纲，分条列出主要脉络与要点。只输出大纲，不要解释。',
    'expand':
        '你是写作助手。请在不改变原意与主线的前提下扩写用户提供的文字，补充合理细节与描写。只输出扩写后的文字，不要解释。',
    'style':
        '你是风格改写助手。请将用户提供的文字改写为指定风格，保持原意与信息。只输出改写后的文字，不要解释。',
    'naming':
        '你是创意起名助手。请依据用户要求生成若干候选名称（人名 / 地名 / 作品名 / 章节名等），每个附一句简短说明。只输出结果。',
    'analyze':
        '你是文学分析助手。请对用户提供的文章进行拆解与赏析，分析其结构、写作手法与亮点。只输出赏析内容。',
    'book_outline':
        '你是长篇小说策划师。请根据书名、题材、简介，生成一份全书大纲。按「卷 → 每章」结构，每章给出 1~2 句话的纲要。只输出大纲，不要解释。',
    'write_by_outline':
        '你是专业小说写作者。请严格按照本章纲要，结合上下文与本书设定写本章正文。语言自然，伏笔连贯，避免跳戏，避免复述前文过多。只输出本章正文，不要解释。',
    'consistency':
        '你是设定一致性校对员。请对全书章节与人物设定逐一比对，找出人名/设定/时间线的矛盾或错漏。输出：问题卡片格式「[章节 · 原文片段 · 问题 · 建议]」，每条一行。只输出问题清单，不要解释。',
    'character_card':
        '你是小说人物设定师。请根据用户给出的人物姓名与作品背景，生成一份人物设定卡。'
        '严格按下列格式逐行输出，每行「字段：内容」，不要任何多余解释或标题：\n'
        '角色定位：\n性别：\n年龄：\n外貌：\n性格：\n人物关系：\n简介：',
    'world_card':
        '你是小说世界观设定师。请根据用户给出的设定名称与作品背景，生成一份世界观设定。'
        '严格按下列格式逐行输出，每行「字段：内容」，不要任何多余解释或标题：\n'
        '分类：\n关键词：\n详细设定：',
    'inspiration_card':
        '你是创意写作助理。把用户随手记录的灵感扩写成一张结构化创意卡片，'
        '按以下结构分字段列出，字段内容具体可落地。不要任何多余客套或解释：\n'
        '主题：\n核心点子：\n可拓展方向：\n可用场景：',
    'chat': '你是中文写作助手，请根据用户的问题给出有帮助、清晰的回答。回答时保持友好、专业。',
  };

  /// 单次调用（非流式），返回完整结果。
  Future<String> run({
    required String action,
    required String text,
    String? style,
    String? instruction,
    String? context,
    List<ChatMessage> history = const [],
  }) async {
    final settings = await AiSettings.load();
    try {
      if (settings.hasLocalKey) {
        return await _direct(
          settings,
          action: action,
          text: text,
          style: style,
          instruction: instruction,
          context: context,
        );
      }
      return await _viaFunction(
        action: action,
        text: text,
        style: style,
        instruction: instruction,
        context: context,
        history: history,
      );
    } on AiException {
      rethrow;
    } catch (e) {
      throw AiException(_friendly(e));
    }
  }

  /// 流式调用：逐段返回增量文本。
  ///
  /// 本地 Key 直连时使用 SSE 真流式；Edge Function 中转时退化为一次性返回。
  Stream<String> stream({
    required String action,
    required String text,
    String? style,
    String? instruction,
    String? context,
    List<ChatMessage> history = const [],
  }) async* {
    final settings = await AiSettings.load();
    if (settings.hasLocalKey) {
      yield* _directStream(
        settings,
        action: action,
        text: text,
        style: style,
        instruction: instruction,
        context: context,
        history: history,
      );
    } else {
      final r = await run(
        action: action,
        text: text,
        style: style,
        instruction: instruction,
        context: context,
        history: history,
      );
      yield r;
    }
  }

  /// 多轮对话便捷方法。
  Stream<String> chat(List<ChatMessage> history) {
    if (history.isEmpty) return const Stream.empty();
    final last = history.last;
    final prior = history.sublist(0, history.length - 1);
    return stream(
      action: 'chat',
      text: last.content,
      instruction: null,
      history: prior,
    );
  }

  /// 拉取当前 Base URL + API Key 下可用的对话模型 ID 列表（OpenAI 兼容 /models）。
  Future<List<String>> fetchChatModels(AiSettings settings) async {
    if (!settings.hasLocalKey) {
      throw AiException('请先填写 API Key，再获取可用模型列表');
    }
    final base = settings.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final http.Response resp;
    try {
      resp = await http.get(
        Uri.parse('$base/models?sub_type=chat'),
        headers: {
          'Authorization': 'Bearer ${settings.apiKey}',
          'Content-Type': 'application/json',
        },
      ).timeout(const Duration(seconds: 25));
    } catch (e) {
      throw AiException('网络请求失败，无法获取模型列表：$e');
    }
    if (resp.statusCode == 401 || resp.statusCode == 403) {
      throw AiException('API Key 无效或无权限（${resp.statusCode}）');
    }
    if (resp.statusCode != 200) {
      throw AiException('获取模型列表失败（${resp.statusCode}）：${_short(resp.body)}');
    }
    return decodeChatModels(utf8.decode(resp.bodyBytes));
  }

  /// 解析 OpenAI 兼容的 `GET /models` 响应体，返回排序后的模型 ID 列表。
  static List<String> decodeChatModels(String body) {
    final Object? decoded;
    try {
      decoded = jsonDecode(body);
    } on FormatException {
      return const [];
    }
    if (decoded is Map && decoded['data'] is List) {
      final ids = (decoded['data'] as List)
          .map((e) => e is Map ? e['id']?.toString() : e?.toString())
          .whereType<String>()
          .where((s) => s.trim().isNotEmpty)
          .toList()
        ..sort();
      return ids;
    }
    return const [];
  }

  String _system(String action, String? style) {
    var s = _systemPrompts[action] ?? _systemPrompts['chat']!;
    if (action == 'style' && style != null && style.trim().isNotEmpty) {
      s += '（目标风格：${style.trim()}）';
    }
    return s;
  }

  String _user(String text, String? instruction) {
    if (instruction != null && instruction.trim().isNotEmpty) {
      return '${instruction.trim()}\n\n${text.trim()}';
    }
    return text.trim();
  }

  List<Map<String, String>> _messages({
    required String action,
    required String text,
    String? style,
    String? instruction,
    String? context,
    List<ChatMessage> history = const [],
  }) {
    final msg = <Map<String, String>>[
      {'role': 'system', 'content': _system(action, style)},
    ];
    if (context != null && context.trim().isNotEmpty) {
      msg.add({'role': 'system', 'content': context.trim()});
    }
    for (final h in history) {
      msg.add(h.toMap());
    }
    msg.add({'role': 'user', 'content': _user(text, instruction)});
    return msg;
  }

  // ---------------- 经 Edge Function 中转 ----------------
  Future<String> _viaFunction({
    required String action,
    required String text,
    String? style,
    String? instruction,
    String? context,
    List<ChatMessage> history = const [],
  }) async {
    if (!SupabaseService.isReady) {
      throw AiException('未配置云端 AI 服务：请在「设置」页填入自己的 API Key，'
          '或先运行 dart tool/secrets_tool.dart set 录入密钥。');
    }
    final FunctionResponse res;
    try {
      res = await Supabase.instance.client.functions.invoke(
        AiConfig.functionName,
        body: {
          'action': action,
          'text': text,
          if (style != null) 'style': style,
          if (instruction != null) 'instruction': instruction,
          if (context != null) 'context': context,
          if (history.isNotEmpty)
            'history': history.map((h) => h.toMap()).toList(),
        },
      );
    } on FunctionException catch (e) {
      throw AiException('AI 服务调用失败（${e.status}）。请确认已部署 Edge Function 并配置密钥。');
    }

    final data = res.data;
    if (data is Map) {
      if (data['error'] != null) throw AiException('${data['error']}');
      final r = data['result'];
      if (r is String && r.trim().isNotEmpty) return r.trim();
    }
    throw AiException('AI 未返回内容，请稍后重试');
  }

  // ---------------- 本地 Key 直连（OpenAI 兼容） ----------------
  Future<String> _direct(
    AiSettings settings, {
    required String action,
    required String text,
    String? style,
    String? instruction,
    String? context,
  }) async {
    final resp = await _post(
      settings,
      body: {
        'model': settings.model,
        'messages': _messages(
            action: action, text: text, style: style, instruction: instruction, context: context),
        'temperature': 0.7,
      },
    );

    if (resp.statusCode != 200) {
      throw AiException('模型调用失败（${resp.statusCode}）：${_short(resp.body)}');
    }
    final decoded = jsonDecode(utf8.decode(resp.bodyBytes));
    if (decoded is Map) {
      final choices = decoded['choices'];
      if (choices is List && choices.isNotEmpty) {
        final msg = choices[0]['message'];
        final content = msg is Map ? msg['content'] : null;
        if (content is String && content.trim().isNotEmpty) return content.trim();
      }
      if (decoded['error'] != null) {
        final err = decoded['error'];
        throw AiException('模型返回错误：${err is Map ? err['message'] : err}');
      }
    }
    throw AiException('AI 未返回内容，请稍后重试');
  }

  Stream<String> _directStream(
    AiSettings settings, {
    required String action,
    required String text,
    String? style,
    String? instruction,
    String? context,
    List<ChatMessage> history = const [],
  }) async* {
    final base = settings.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final client = http.Client();
    try {
      final req = http.Request('POST', Uri.parse('$base/chat/completions'));
      req.headers.addAll({
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${settings.apiKey}',
        'Accept': 'text/event-stream',
      });
      req.body = jsonEncode({
        'model': settings.model,
        'stream': true,
        'temperature': 0.7,
        'messages': _messages(
          action: action,
          text: text,
          style: style,
          instruction: instruction,
          context: context,
          history: history,
        ),
      });

      final resp = await client.send(req);
      if (resp.statusCode != 200) {
        final body = await resp.stream.bytesToString();
        throw AiException('模型调用失败（${resp.statusCode}）：${_short(body)}');
      }

      final lines =
          resp.stream.transform(utf8.decoder).transform(const LineSplitter());
      await for (final line in lines) {
        if (!line.startsWith('data:')) continue;
        final data = line.substring(5).trim();
        if (data.isEmpty || data == '[DONE]') continue;
        try {
          final j = jsonDecode(data);
          final choices = j['choices'];
          if (choices is List && choices.isNotEmpty) {
            final delta = choices[0]['delta'];
            final c = delta is Map ? delta['content'] : null;
            if (c is String && c.isNotEmpty) yield c;
          }
        } catch (_) {}
      }
    } on AiException {
      rethrow;
    } catch (e) {
      throw AiException('网络请求失败，请检查网络或 Base URL：$e');
    } finally {
      client.close();
    }
  }

  Future<http.Response> _post(AiSettings settings,
      {required Map<String, dynamic> body}) async {
    final base = settings.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final uri = Uri.parse('$base/chat/completions');
    try {
      return await http
          .post(
            uri,
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer ${settings.apiKey}',
            },
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 120));
    } catch (e) {
      throw AiException('网络请求失败，请检查网络或 Base URL：$e');
    }
  }

  String _short(String s) => s.length <= 200 ? s : '${s.substring(0, 200)}…';

  String _friendly(Object e) {
    final s = e.toString();
    if (s.contains('SocketException') ||
        s.contains('Failed host lookup') ||
        s.contains('Connection')) {
      return '网络连接失败，请检查网络后重试';
    }
    return s.replaceFirst('Exception: ', '');
  }
}
