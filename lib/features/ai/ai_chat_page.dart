import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/responsive/app_layout.dart';
import '../../data/models/ai_conversation.dart';
import '../../data/services/ai_conversation_store.dart';
import 'ai_chat_view.dart';

/// AI 写作助手页：左侧话题列表（多会话，可新建/重命名/删除/切换），
/// 右侧为当前话题的对话视图。所有话题与「工作台浮窗助手」共享。
class AiChatPage extends StatelessWidget {
  const AiChatPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = context.watch<AiConversationStore>();
    final scheme = Theme.of(context).colorScheme;

    if (!store.loaded) {
      // 触发一次性加载
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!store.loaded) store.load();
      });
      return const Center(child: CircularProgressIndicator());
    }

    final active = store.active;

    // 手机端：话题列表改为底部弹层，对话占满宽度。
    if (AppLayout.isPhone(context)) {
      return Padding(
        padding: AppLayout.pagePadding(context).copyWith(bottom: 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, color: scheme.primary, size: 22),
                const SizedBox(width: 8),
                Text('AI 写作助手',
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface)),
                const Spacer(),
                IconButton(
                  tooltip: '对话列表',
                  icon: const Icon(Icons.forum_outlined),
                  onPressed: () => _openConversations(context, store),
                ),
                IconButton.filled(
                  tooltip: '新对话',
                  icon: const Icon(Icons.add_comment_outlined, size: 20),
                  onPressed: () => store.newConversation(),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Expanded(
              child: Container(
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: scheme.outlineVariant),
                ),
                clipBehavior: Clip.antiAlias,
                child: active == null
                    ? _emptyState(scheme, store)
                    : AiChatView(
                        key: ValueKey(active.id),
                        conversation: active,
                        store: store,
                      ),
              ),
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, color: scheme.primary, size: 24),
              const SizedBox(width: 10),
              Text('AI 写作助手',
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface)),
              const Spacer(),
              OutlinedButton.icon(
                onPressed: () => store.newConversation(),
                icon: const Icon(Icons.add_comment_outlined, size: 18),
                label: const Text('新对话'),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(width: 232, child: _ConversationList(store: store)),
                const SizedBox(width: 14),
                Expanded(
                  child: Container(
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: scheme.outlineVariant),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: active == null
                        ? _emptyState(scheme, store)
                        : AiChatView(
                            key: ValueKey(active.id),
                            conversation: active,
                            store: store,
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 手机端话题列表弹层。
  Future<void> _openConversations(
      BuildContext context, AiConversationStore store) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetCtx) => SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.6,
        child: Column(
          children: [
            ListTile(
              leading: const Icon(Icons.theater_comedy_outlined),
              title: const Text('角色扮演'),
              dense: true,
              onTap: () {
                Navigator.pop(sheetCtx);
                context.go('/roleplay');
              },
            ),
            const Divider(height: 1),
            Expanded(
              child: ListenableBuilder(
                listenable: store,
                builder: (_, __) => _ConversationList(
                  store: store,
                  onSelected: () => Navigator.pop(sheetCtx),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(ColorScheme scheme, AiConversationStore store) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.forum_outlined,
              size: 54, color: scheme.primary.withValues(alpha: 0.5)),
          const SizedBox(height: 16),
          Text('还没有对话',
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface)),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => store.newConversation(),
            icon: const Icon(Icons.add_comment_outlined, size: 18),
            label: const Text('开始新对话'),
          ),
        ],
      ),
    );
  }
}

/// 左侧话题列表。
class _ConversationList extends StatelessWidget {
  const _ConversationList({required this.store, this.onSelected});

  final AiConversationStore store;
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final items = store.conversations;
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
            child: Text('对话列表',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurfaceVariant)),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: items.isEmpty
                ? Center(
                    child: Text('暂无对话',
                        style: TextStyle(
                            fontSize: 12, color: scheme.onSurfaceVariant)))
                : ListView.builder(
                    itemCount: items.length,
                    itemBuilder: (context, i) {
                      final c = items[i];
                      final active = c.id == store.activeId;
                      return _ConversationTile(
                        conversation: c,
                        active: active,
                        store: store,
                        onSelected: onSelected,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _ConversationTile extends StatelessWidget {
  const _ConversationTile({
    required this.conversation,
    required this.active,
    required this.store,
    this.onSelected,
  });

  final AiConversation conversation;
  final bool active;
  final AiConversationStore store;

  /// 手机端弹层中选择后自动关闭。
  final VoidCallback? onSelected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final preview = conversation.messages.isNotEmpty
        ? conversation.messages.last.content.replaceAll('\n', ' ')
        : '（空对话）';
    return Material(
      color: active
          ? scheme.primary.withValues(alpha: 0.10)
          : Colors.transparent,
      child: InkWell(
        onTap: () {
          store.select(conversation.id);
          onSelected?.call();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 6, 10),
          child: Row(
            children: [
              Icon(Icons.chat_bubble_outline,
                  size: 16,
                  color: active ? scheme.primary : scheme.onSurfaceVariant),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(conversation.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 13.5,
                            fontWeight:
                                active ? FontWeight.w700 : FontWeight.w500,
                            color: scheme.onSurface)),
                    const SizedBox(height: 2),
                    Text(preview.isEmpty ? '（空对话）' : preview,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: 11.5, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
              PopupMenuButton<String>(
                tooltip: '话题操作',
                iconSize: 18,
                onSelected: (v) async {
                  if (v == 'rename') {
                    final t = await _promptTitle(context, conversation.title);
                    if (t != null) store.rename(conversation.id, t);
                  } else if (v == 'clear') {
                    store.clearMessages(conversation.id);
                  } else if (v == 'delete') {
                    store.delete(conversation.id);
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'rename', child: Text('重命名')),
                  PopupMenuItem(value: 'clear', child: Text('清空消息')),
                  PopupMenuItem(value: 'delete', child: Text('删除话题')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<String?> _promptTitle(BuildContext context, String initial) {
    final ctrl = TextEditingController(text: initial);
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名话题'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '话题名称'),
          onSubmitted: (_) => Navigator.pop(ctx, ctrl.text),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, ctrl.text),
              child: const Text('确定')),
        ],
      ),
    );
  }
}
