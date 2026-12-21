import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../data/services/ai_conversation_store.dart';
import 'ai_chat_view.dart';

/// 工作台上的常驻浮窗 AI 助手：可拖动、可切换话题、可收起。
/// 与「AI 助手页」共享同一份话题数据。
class FloatingAiAssistant extends StatefulWidget {
  const FloatingAiAssistant({super.key, this.onClose});

  final VoidCallback? onClose;

  @override
  State<FloatingAiAssistant> createState() => _FloatingAiAssistantState();
}

class _FloatingAiAssistantState extends State<FloatingAiAssistant> {
  static const _panelW = 348.0;
  static const _panelH = 486.0;

  Offset? _offset; // null = 尚未拖动，默认贴右下角
  bool _collapsed = false;

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AiConversationStore>();
    final scheme = Theme.of(context).colorScheme;

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth;
        final maxH = constraints.maxHeight;
        // 手机屏幕上 348px 会超出，按可用宽度收缩。
        final w = math.min(_panelW, maxW - 16);
        final h = _collapsed ? 52.0 : math.min(_panelH, maxH - 24);

        final defaultOffset = Offset(
          math.max(8, maxW - w - 8),
          math.max(8, maxH - h - 12),
        );
        var off = _offset ?? defaultOffset;
        off = Offset(
          off.dx.clamp(8.0, math.max(8.0, maxW - w - 8)),
          off.dy.clamp(8.0, math.max(8.0, maxH - h - 8)),
        );

        return Stack(
          children: [
            Positioned(
              left: off.dx,
              top: off.dy,
              width: w,
              height: h,
              child: Material(
                elevation: 12,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                color: scheme.surfaceContainerHigh,
                child: Column(
                  children: [
                    _header(context, scheme, store),
                    if (!_collapsed) ...[
                      Divider(height: 1, color: scheme.outlineVariant),
                      Expanded(
                        child: _body(context, store, scheme),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _header(
      BuildContext context, ColorScheme scheme, AiConversationStore store) {
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onPanUpdate: (d) {
        setState(() => _offset = (_offset ?? Offset.zero) + d.delta);
      },
      child: Container(
        height: 52,
        padding: const EdgeInsets.only(left: 12, right: 4),
        color: scheme.primary.withValues(alpha: 0.12),
        child: Row(
          children: [
            Icon(Icons.auto_awesome, size: 18, color: scheme.primary),
            const SizedBox(width: 8),
            Expanded(
              child: _topicSelector(context, scheme, store),
            ),
            IconButton(
              tooltip: '新话题',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              icon: const Icon(Icons.add_comment_outlined),
              onPressed: () => store.newConversation(),
            ),
            IconButton(
              tooltip: _collapsed ? '展开' : '收起',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              icon: Icon(_collapsed
                  ? Icons.keyboard_arrow_up
                  : Icons.keyboard_arrow_down),
              onPressed: () => setState(() => _collapsed = !_collapsed),
            ),
            IconButton(
              tooltip: '关闭浮窗',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              icon: const Icon(Icons.close),
              onPressed: widget.onClose,
            ),
          ],
        ),
      ),
    );
  }

  Widget _topicSelector(
      BuildContext context, ColorScheme scheme, AiConversationStore store) {
    final items = store.conversations;
    if (items.isEmpty) {
      return Text('AI 创作助手',
          style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: scheme.onSurface));
    }
    final value = store.activeId ?? items.first.id;
    return DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        value: value,
        isExpanded: true,
        isDense: true,
        iconSize: 18,
        borderRadius: BorderRadius.circular(10),
        style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: scheme.onSurface),
        items: [
          for (final c in items)
            DropdownMenuItem<String>(
              value: c.id,
              child: Text(c.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: scheme.onSurface)),
            ),
        ],
        onChanged: (v) {
          if (v != null) store.select(v);
        },
      ),
    );
  }

  Widget _body(
      BuildContext context, AiConversationStore store, ColorScheme scheme) {
    final conv = store.active;
    if (conv == null) {
      return Center(
        child: TextButton.icon(
          onPressed: () => store.newConversation(),
          icon: const Icon(Icons.add_comment_outlined, size: 18),
          label: const Text('开始新话题'),
        ),
      );
    }
    return AiChatView(
      key: ValueKey('float-${conv.id}'),
      conversation: conv,
      store: store,
      compact: true,
    );
  }
}
