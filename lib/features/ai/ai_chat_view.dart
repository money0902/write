import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/models/ai_conversation.dart';
import '../../data/services/ai_conversation_store.dart';
import '../../data/services/ai_service.dart';

/// 可复用的 AI 对话视图：消息列表 + 输入栏 + 流式输出。
/// 同时被「AI 助手页」与「工作台浮窗助手」使用。
/// 通过 ValueKey(conversation.id) 复用来实现话题切换时重置滚动状态。
class AiChatView extends StatefulWidget {
  const AiChatView({
    super.key,
    required this.conversation,
    required this.store,
    this.compact = false,
    this.onTitleChanged,
  });

  final AiConversation conversation;
  final AiConversationStore store;
  final bool compact;
  final VoidCallback? onTitleChanged;

  @override
  State<AiChatView> createState() => _AiChatViewState();
}

class _AiChatViewState extends State<AiChatView> {
  static const _ai = AiService();

  final _inputCtrl = TextEditingController();
  final _scroll = ScrollController();
  bool _sending = false;
  // 列表是否已滚到底：滚到底后再显示，避免"先在顶部画一帧再跳"的闪烁。
  bool _revealed = false;

  static const _suggestions = [
    '帮我写一段小说开篇，悬疑氛围',
    '把这段话改得更有画面感',
    '给章节起 5 个有吸引力的标题',
    '如何设计一个有反转的剧情？',
  ];

  List<ChatMessage> get _msgs => widget.conversation.messages;

  @override
  void initState() {
    super.initState();
    _scrollToBottom(animate: false);
  }

  @override
  void dispose() {
    _inputCtrl.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _scrollToBottom({bool animate = true}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent;
      if (target < 0) return;
      if (animate) {
        _scroll.animateTo(target,
            duration: const Duration(milliseconds: 150), curve: Curves.easeOut);
      } else {
        _scroll.jumpTo(target);
      }
      if (!_revealed && mounted) setState(() => _revealed = true);
    });
  }

  Future<void> _send([String? preset]) async {
    final input = (preset ?? _inputCtrl.text).trim();
    if (input.isEmpty || _sending) return;
    _inputCtrl.clear();
    final assistantIndex = _msgs.length + 1;
    setState(() {
      _msgs.add(ChatMessage('user', input));
      _msgs.add(const ChatMessage('assistant', ''));
      _sending = true;
    });
    widget.store.markUpdated(widget.conversation);
    widget.onTitleChanged?.call();
    _scrollToBottom();

    final buffer = StringBuffer();
    try {
      await for (final chunk in _ai.chat(_msgs.sublist(0, assistantIndex))) {
        buffer.write(chunk);
        if (!mounted) break;
        setState(() =>
            _msgs[assistantIndex] = ChatMessage('assistant', buffer.toString()));
        _scrollToBottom();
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
      widget.store.markUpdated(widget.conversation);
      widget.store.bump(widget.conversation);
      _scrollToBottom();
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      children: [
        Expanded(
          child: _msgs.isEmpty
              ? _welcome(scheme)
              : Opacity(
                  // 滚到底前保持不可见：先算出 maxScrollExtent 再一次性跳到底。
                  opacity: _revealed ? 1.0 : 0.0,
                  child: ListView.builder(
                    controller: _scroll,
                    padding: EdgeInsets.all(widget.compact ? 12 : 18),
                    itemCount: _msgs.length,
                    itemBuilder: (context, i) => _bubble(scheme, _msgs[i]),
                  ),
                ),
        ),
        Divider(height: 1, color: scheme.outlineVariant),
        _inputBar(scheme),
      ],
    );
  }

  Widget _welcome(ColorScheme scheme) {
    final suggestions = widget.compact ? _suggestions.take(2) : _suggestions;
    return SizedBox.expand(
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.forum_outlined,
                  size: widget.compact ? 36 : 54,
                  color: scheme.primary.withValues(alpha: 0.5)),
              SizedBox(height: widget.compact ? 10 : 16),
              Text('和 AI 聊聊你的创作',
                  style: TextStyle(
                      fontSize: widget.compact ? 14 : 16,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface)),
              const SizedBox(height: 6),
              Text('可多轮对话、追问、让 AI 帮你构思与润色',
                  textAlign: TextAlign.center,
                  style:
                      TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
              SizedBox(height: widget.compact ? 14 : 24),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.center,
                children: suggestions
                    .map((s) => ActionChip(
                          label: Text(s, style: const TextStyle(fontSize: 12.5)),
                          onPressed: () => _send(s),
                        ))
                    .toList(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bubble(ColorScheme scheme, ChatMessage m) {
    final isUser = m.role == 'user';
    if (!isUser && m.content.isEmpty) {
      return _thinking(scheme);
    }
    // 深色模式下 primary 半透明 0.12 / AI 用 surface 会与背景几乎同色（对比度
    // 不足，§20 Bug 4）。深色时用户气泡提高 alpha，AI 气泡改用略亮的容器色。
    final isDark = scheme.brightness == Brightness.dark;
    return Align(
      alignment: isUser ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.only(bottom: 14),
        constraints: const BoxConstraints(maxWidth: 640),
        padding: EdgeInsets.symmetric(
            horizontal: widget.compact ? 12 : 16, vertical: 10),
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
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!isUser)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(
                  children: [
                    Icon(Icons.auto_awesome, size: 14, color: scheme.primary),
                    const SizedBox(width: 6),
                    Text('AI',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.primary)),
                  ],
                ),
              ),
            SelectableText(m.content,
                style: const TextStyle(fontSize: 14, height: 1.7)),
            if (!isUser && m.content.isNotEmpty)
              Align(
                alignment: Alignment.centerRight,
                child: IconButton(
                  tooltip: '复制',
                  iconSize: 16,
                  visualDensity: VisualDensity.compact,
                  icon: Icon(Icons.copy,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.7)),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: m.content));
                    ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制')));
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _thinking(ColorScheme scheme) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(strokeWidth: 2)),
            const SizedBox(width: 10),
            Text('思考中…',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  Widget _inputBar(ColorScheme scheme) {
    return Padding(
      padding: EdgeInsets.all(widget.compact ? 8 : 14),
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
                minLines: 1,
                maxLines: widget.compact ? 4 : 5,
                textInputAction: TextInputAction.newline,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: widget.compact
                      ? '问点什么…'
                      : '输入你的问题或写作需求…（Shift+Enter 换行）',
                  isDense: true,
                ),
              ),
            ),
          ),
          SizedBox(width: widget.compact ? 8 : 12),
          SizedBox(
            height: widget.compact ? 40 : 46,
            child: FilledButton.icon(
              onPressed: _sending ? null : () => _send(),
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
