import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/services/ai_service.dart';
import '../../core/responsive/app_layout.dart';

/// AI 写作功能项（编辑器与小说工作台共用）
class AiAction {
  final String key;
  final String label;
  final IconData icon;
  final bool needsInput;
  final String hint;
  const AiAction(this.key, this.label, this.icon,
      {this.needsInput = false, this.hint = ''});
}

/// 通用动作
const List<AiAction> aiActions = [
  AiAction('continue', '智能续写', Icons.auto_awesome),
  AiAction('polish', '全文润色', Icons.auto_fix_high),
  AiAction('summarize', '内容提炼', Icons.summarize_outlined),
  AiAction('condense', '精简改写', Icons.compress),
  AiAction('outline', '生成大纲', Icons.account_tree_outlined,
      needsInput: true, hint: '输入主题，或直接对已有内容生成大纲'),
  AiAction('extract_outline', '提取本章大纲', Icons.list_alt),
  AiAction('expand', 'AI 扩写', Icons.unfold_more),
  AiAction('style', '风格改写', Icons.palette_outlined,
      needsInput: true, hint: '输入目标风格，如：古风 / 幽默 / 正式'),
  AiAction('naming', 'AI 起名', Icons.badge_outlined,
      needsInput: true, hint: '说明起名需求，如：仙侠女主名 3 个'),
  AiAction('analyze', '拆文赏析', Icons.analytics_outlined),
  AiAction('chat', '对话助手', Icons.chat_outlined,
      needsInput: true, hint: '向 AI 提问或下达写作指令'),
];

/// 小说工作台专属动作
const List<AiAction> novelAiActions = [
  AiAction('book_outline', '生成全书大纲', Icons.auto_stories_outlined,
      needsInput: true, hint: '补充题材/主线要求（可留空，直接按书名生成）'),
  AiAction('write_by_outline', '按大纲写本章', Icons.playlist_add_check),
  AiAction('batch_write', '按大纲批量写作', Icons.playlist_play),
  AiAction('consistency', '设定一致性检查', Icons.fact_check_outlined),
];

/// 选择改写风格（预设 + 自定义）
Future<String?> pickAiStyle(BuildContext context) async {
  final ctrl = TextEditingController();
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('选择改写风格'),
      content: SizedBox(
        width: AppLayout.dialogWidth(context, 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('常用风格',
                style: TextStyle(
                    fontSize: 12.5,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final s in _stylePresets)
                  ActionChip(
                    label: Text(s, style: const TextStyle(fontSize: 12.5)),
                    onPressed: () => Navigator.pop(ctx, s),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: '自定义风格',
                hintText: '如：民国风 / 二次元 / 新闻体',
              ),
              onSubmitted: (v) => Navigator.pop(ctx, v),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
          child: const Text('确定'),
        ),
      ],
    ),
  );
  return r;
}

const List<String> _stylePresets = [
  '古风',
  '幽默',
  '正式',
  '简洁',
  '文艺',
  '热血',
  '悬疑',
  '学术',
];

/// 单行/多行文本输入对话框
Future<String?> promptAiInput(
    BuildContext context, String title, String hint) async {
  final ctrl = TextEditingController();
  final r = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        minLines: 1,
        maxLines: 4,
        decoration: InputDecoration(hintText: hint),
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
  if (r == null || r.trim().isEmpty) return null;
  return r.trim();
}

/// 流式展示 AI 结果的对话框
class AiStreamDialog extends StatefulWidget {
  final String title;
  final Stream<String> stream;
  final void Function(String result) onApply;
  final String applyLabel;
  const AiStreamDialog({
    super.key,
    required this.title,
    required this.stream,
    required this.onApply,
    this.applyLabel = '应用到正文',
  });

  @override
  State<AiStreamDialog> createState() => _AiStreamDialogState();
}

class _AiStreamDialogState extends State<AiStreamDialog> {
  final _buf = StringBuffer();
  String _text = '';
  bool _done = false;
  StreamSubscription<String>? _sub;

  @override
  void initState() {
    super.initState();
    _sub = widget.stream.listen(
      (chunk) {
        if (!mounted) return;
        _buf.write(chunk);
        setState(() => _text = _buf.toString());
      },
      onError: (e) {
        if (!mounted) return;
        setState(() {
          _text = '⚠️ ${e is AiException ? e.message : e}';
          _done = true;
        });
      },
      onDone: () {
        if (mounted) setState(() => _done = true);
      },
      cancelOnError: true,
    );
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: Row(children: [
        Icon(Icons.auto_awesome, color: scheme.primary, size: 20),
        const SizedBox(width: 8),
        Expanded(child: Text(widget.title)),
        if (!_done)
          const SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2)),
      ]),
      content: SizedBox(
        width: AppLayout.dialogWidth(context, 560),
        child: ConstrainedBox(
          constraints:
              BoxConstraints(maxHeight: AppLayout.dialogHeight(context, 440)),
          child: SingleChildScrollView(
            child: _text.isEmpty
                ? Text('生成中…',
                    style: TextStyle(color: scheme.onSurfaceVariant))
                : SelectableText(_text,
                    style: const TextStyle(fontSize: 14, height: 1.7)),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(_done ? '关闭' : '停止'),
        ),
        TextButton.icon(
          onPressed: _text.isEmpty
              ? null
              : () {
                  Clipboard.setData(ClipboardData(text: _text));
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制到剪贴板')));
                },
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('复制'),
        ),
        FilledButton.icon(
          onPressed: _text.isEmpty || !_done
              ? null
              : () {
                  widget.onApply(_text);
                  Navigator.pop(context);
                  ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已应用')));
                },
          icon: const Icon(Icons.check, size: 18),
          label: Text(widget.applyLabel),
        ),
      ],
    );
  }
}
