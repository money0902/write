import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/responsive/app_layout.dart';
import '../../data/models/library_entry.dart';
import '../../data/services/ai_service.dart';
import '../../providers/document_provider.dart';
import '../../providers/library_provider.dart';

/// 角色扮演对谈：选择一个人物角色，让 AI 以该角色的身份与你简单对话。
class RoleplayPage extends StatefulWidget {
  const RoleplayPage({super.key});

  @override
  State<RoleplayPage> createState() => _RoleplayPageState();
}

class _RoleplayPageState extends State<RoleplayPage> {
  static const _ai = AiService();

  final _scroll = ScrollController();
  final _inputCtrl = TextEditingController();
  final List<ChatMessage> _msgs = [];

  LibraryEntry? _char;
  bool _sending = false;
  bool _loadingHistory = false;

  String get _prefKey => 'roleplay_${_char?.uuid ?? _char?.id ?? 'none'}';

  @override
  void dispose() {
    _scroll.dispose();
    _inputCtrl.dispose();
    super.dispose();
  }

  Future<void> _select(LibraryEntry e) async {
    if (_char?.id == e.id) return;
    setState(() {
      _char = e;
      _msgs.clear();
      _loadingHistory = true;
    });
    final sp = await SharedPreferences.getInstance();
    final raw = sp.getString(_prefKey);
    if (raw != null && raw.isNotEmpty) {
      try {
        final list = jsonDecode(raw);
        if (list is List) {
          for (final m in list) {
            if (m is Map && m['role'] is String) {
              _msgs.add(ChatMessage(
                  m['role'] as String, (m['content'] as String?) ?? ''));
            }
          }
        }
      } catch (_) {}
    }
    if (!mounted || _char?.id != e.id) return;
    setState(() => _loadingHistory = false);
    _toBottom(animate: false);
  }

  Future<void> _persist() async {
    if (_char == null) return;
    final sp = await SharedPreferences.getInstance();
    await sp.setString(
        _prefKey,
        jsonEncode(_msgs
            .where((m) => m.role != 'system')
            .map((m) => m.toMap())
            .toList()));
  }

  void _toBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final t = _scroll.position.maxScrollExtent;
      if (animate) {
        _scroll.animateTo(t,
            duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
      } else {
        _scroll.jumpTo(t);
      }
    });
  }

  String _persona(LibraryEntry e) {
    final b = StringBuffer();
    b.writeln('你现在要扮演小说中的角色「${e.title}」，与用户进行沉浸式对话。');
    b.writeln('角色设定如下：');
    void kv(String label, String key) {
      final v = e.field(key);
      if (v.isNotEmpty) b.writeln('$label：$v');
    }

    kv('定位', 'role');
    kv('性别', 'gender');
    kv('年龄', 'age');
    kv('外貌', 'appearance');
    kv('性格', 'personality');
    kv('人物关系', 'relationships');
    if (e.content.trim().isNotEmpty) b.writeln('简介：${e.content.trim()}');
    b.writeln('要求：始终保持该角色的身份、语气与性格进行回复，'
        '口语化、有代入感，不要跳出角色，不要自称 AI，不要复述设定，直接以角色口吻回应。');
    return b.toString();
  }

  Future<void> _send([String? preset]) async {
    final char = _char;
    if (char == null) return;
    final input = (preset ?? _inputCtrl.text).trim();
    if (input.isEmpty || _sending) return;
    _inputCtrl.clear();
    final assistantIndex = _msgs.length + 1;
    setState(() {
      _msgs.add(ChatMessage('user', input));
      _msgs.add(const ChatMessage('assistant', ''));
      _sending = true;
    });
    _toBottom();

    final history = _msgs.sublist(0, assistantIndex - 1);
    final buffer = StringBuffer();
    try {
      await for (final chunk in _ai.stream(
        action: 'chat',
        text: input,
        context: _persona(char),
        history: history,
      )) {
        buffer.write(chunk);
        if (!mounted) break;
        setState(() =>
            _msgs[assistantIndex] = ChatMessage('assistant', buffer.toString()));
        _toBottom();
      }
    } on AiException catch (e) {
      if (mounted) {
        setState(() =>
            _msgs[assistantIndex] = ChatMessage('assistant', '⚠️ ${e.message}'));
      }
    } catch (e) {
      if (mounted) {
        setState(() => _msgs[assistantIndex] = ChatMessage('assistant', '⚠️ $e'));
      }
    } finally {
      if (mounted) setState(() => _sending = false);
      _persist();
      _toBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lp = context.watch<LibraryProvider>();
    final dp = context.watch<DocumentProvider>();

    final chars = <LibraryEntry>[
      ...lp.globals(type: AppConstants.libCharacter),
      ...dp.documents
          .where((d) => !d.isDeleted)
          .expand((d) => lp.forDocument(d.id!, type: AppConstants.libCharacter)),
    ];

    return Padding(
      padding: AppLayout.isPhone(context)
          ? const EdgeInsets.fromLTRB(16, 12, 16, 12)
          : const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.theater_comedy_outlined, color: scheme.primary, size: 24),
              const SizedBox(width: 10),
              Expanded(
                child: Text('角色扮演对谈',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface)),
              ),
              if (AppLayout.isPhone(context))
                IconButton(
                  tooltip: '选择角色',
                  icon: const Icon(Icons.people_alt_outlined),
                  onPressed: () => _openCharSheet(chars),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text('选择一个角色，让它以人物设定的口吻与你对话',
              maxLines: 2,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 14),
          Expanded(
            child: AppLayout.isPhone(context)
                // 手机：角色列表改弹层，对谈区占满。
                ? (chars.isEmpty
                    ? _charList(scheme, chars)
                    : _chat(scheme))
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 240, child: _charList(scheme, chars)),
                      const SizedBox(width: 14),
                      Expanded(child: _chat(scheme)),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// 手机端角色选择弹层。
  Future<void> _openCharSheet(List<LibraryEntry> chars) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: _charList(
          Theme.of(context).colorScheme,
          chars,
          onPicked: () => Navigator.pop(sheetCtx),
        ),
      ),
    );
  }

  Widget _charList(ColorScheme scheme, List<LibraryEntry> chars,
      {VoidCallback? onPicked}) {
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 8),
            child: Text('人物列表',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant)),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: chars.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('暂无人物卡，请先在「设定资料库 → 人物角色卡」添加角色',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 12.5, color: scheme.onSurfaceVariant)),
                    ),
                  )
                : ListView.builder(
                    itemCount: chars.length,
                    itemBuilder: (context, i) {
                      final c = chars[i];
                      final active = c.id == _char?.id;
                      return Material(
                        color: active
                            ? scheme.primary.withValues(alpha: 0.1)
                            : Colors.transparent,
                        child: InkWell(
                          onTap: () async {
                            await _select(c);
                            onPicked?.call();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 14, vertical: 10),
                            child: Row(
                              children: [
                                _avatar(scheme, c.title, size: 34),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(c.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                              fontSize: 14,
                                              fontWeight: active
                                                  ? FontWeight.w700
                                                  : FontWeight.w500,
                                              color: scheme.onSurface)),
                                      if (c.field('role').isNotEmpty)
                                        Text(c.field('role'),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                                fontSize: 11.5,
                                                color:
                                                    scheme.onSurfaceVariant)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _avatar(ColorScheme scheme, String name, {double size = 40}) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.15),
        shape: BoxShape.circle,
      ),
      child: Text(
        name.isNotEmpty ? name.substring(0, 1) : '?',
        style: TextStyle(
            color: scheme.primary,
            fontWeight: FontWeight.w700,
            fontSize: size * 0.42),
      ),
    );
  }

  Widget _chat(ColorScheme scheme) {
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: _char == null
          ? Center(
              child: Text('从左侧选择一位角色开始对话',
                  style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)))
          : Column(
              children: [
                _chatHeader(scheme),
                Divider(height: 1, color: scheme.outlineVariant),
                Expanded(
                  child: _loadingHistory
                      ? const Center(child: CircularProgressIndicator())
                      : _msgs.isEmpty
                          ? _hint(scheme)
                          : ListView.builder(
                              controller: _scroll,
                              padding: const EdgeInsets.all(16),
                              itemCount: _msgs.length,
                              itemBuilder: (context, i) =>
                                  _bubble(scheme, _msgs[i]),
                            ),
                ),
                Divider(height: 1, color: scheme.outlineVariant),
                _input(scheme),
              ],
            ),
    );
  }

  Widget _chatHeader(ColorScheme scheme) {
    final c = _char!;
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
      color: scheme.primary.withValues(alpha: 0.06),
      child: Row(
        children: [
          _avatar(scheme, c.title, size: 34),
          const SizedBox(width: 10),
          Expanded(
            child: Text('正在与「${c.title}」对话',
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface)),
          ),
          IconButton(
            tooltip: '清空对话',
            iconSize: 18,
            icon: const Icon(Icons.delete_sweep_outlined),
            onPressed: _msgs.isEmpty
                ? null
                : () async {
                    setState(_msgs.clear);
                    await _persist();
                  },
          ),
        ],
      ),
    );
  }

  Widget _hint(ColorScheme scheme) {
    final c = _char!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _avatar(scheme, c.title, size: 56),
            const SizedBox(height: 14),
            Text('和 ${c.title} 聊聊吧',
                style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface)),
            const SizedBox(height: 6),
            Text('AI 会以该角色的设定与口吻回应你',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                ActionChip(
                    label: const Text('你好，做个自我介绍吧',
                        style: TextStyle(fontSize: 12.5)),
                    onPressed: () => _send('你好，做个自我介绍吧')),
                ActionChip(
                    label: const Text('你现在在想什么？',
                        style: TextStyle(fontSize: 12.5)),
                    onPressed: () => _send('你现在在想什么？')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _bubble(ColorScheme scheme, ChatMessage m) {
    final isUser = m.role == 'user';
    if (!isUser && m.content.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(bottom: 14),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 10),
          Text('对方正在输入…'),
        ]),
      );
    }
    final isDark = scheme.brightness == Brightness.dark;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        constraints: const BoxConstraints(maxWidth: 560),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        decoration: BoxDecoration(
          color: isUser
              ? scheme.primary.withValues(alpha: isDark ? 0.22 : 0.12)
              : (isDark ? scheme.surfaceContainerHigh : scheme.surface),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: isUser
                ? scheme.primary.withValues(alpha: isDark ? 0.45 : 0.3)
                : scheme.outlineVariant,
          ),
        ),
        child: SelectableText(m.content,
            style: const TextStyle(fontSize: 14, height: 1.7)),
      ),
    );
  }

  Widget _input(ColorScheme scheme) {
    final enabled = _char != null;
    return Padding(
      padding: const EdgeInsets.all(14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Expanded(
            child: Focus(
              onKeyEvent: (node, event) {
                if (event is KeyDownEvent &&
                    (event.logicalKey == LogicalKeyboardKey.enter ||
                        event.logicalKey == LogicalKeyboardKey.numpadEnter)) {
                  if (HardwareKeyboard.instance.isShiftPressed) {
                    return KeyEventResult.ignored;
                  }
                  _send();
                  return KeyEventResult.handled;
                }
                return KeyEventResult.ignored;
              },
              child: TextField(
                controller: _inputCtrl,
                enabled: enabled,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.newline,
                onSubmitted: (_) => _send(),
                decoration: const InputDecoration(
                  hintText: '对角色说点什么…（Shift+Enter 换行）',
                  isDense: true,
                ),
              ),
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(
            height: 46,
            child: FilledButton.icon(
              onPressed: (_sending || !enabled) ? null : () => _send(),
              icon: _sending
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                          strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.send, size: 18),
              label: const Text('发送'),
            ),
          ),
        ],
      ),
    );
  }
}
