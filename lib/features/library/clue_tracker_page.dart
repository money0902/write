import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../data/models/library_entry.dart';
import '../../data/models/volume_chapter.dart';
import '../../providers/document_provider.dart';
import '../../providers/library_provider.dart';
import '../../core/responsive/app_layout.dart';

const _stOpen = 'open';
const _stResolved = 'resolved';

/// 伏笔 / 线索追踪：记录埋点与回收状态，提醒尚未回收的伏笔。
class ClueTrackerPage extends StatefulWidget {
  const ClueTrackerPage({super.key});

  @override
  State<ClueTrackerPage> createState() => _ClueTrackerPageState();
}

class _ClueTrackerPageState extends State<ClueTrackerPage> {
  int _filter = 0; // 0 全部 / 1 未回收 / 2 已回收

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lp = context.watch<LibraryProvider>();
    final dp = context.watch<DocumentProvider>();

    final all = <LibraryEntry>[
      ...lp.globals(type: AppConstants.libClue),
      ...dp.documents.where((d) => !d.isDeleted).expand(
          (d) => lp.forDocument(d.id!, type: AppConstants.libClue)),
    ];
    final openCount = all.where((e) => _status(e) == _stOpen).length;

    final list = all.where((e) {
      if (_filter == 1) return _status(e) == _stOpen;
      if (_filter == 2) return _status(e) == _stResolved;
      return true;
    }).toList()
      ..sort((a, b) {
        // 未回收排前面，其次更新时间
        final sa = _status(a) == _stOpen ? 0 : 1;
        final sb = _status(b) == _stOpen ? 0 : 1;
        if (sa != sb) return sa.compareTo(sb);
        return b.updatedAt.compareTo(a.updatedAt);
      });

    return Padding(
      padding: AppLayout.isPhone(context)
          ? const EdgeInsets.fromLTRB(16, 12, 16, 16)
          : const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (AppLayout.isPhone(context))
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('伏笔 / 线索追踪',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface)),
                      if (openCount > 0)
                        Text('$openCount 条未回收',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: scheme.error)),
                    ],
                  ),
                ),
                IconButton.filled(
                  tooltip: '新增伏笔',
                  icon: const Icon(Icons.add),
                  onPressed: () => _edit(null, dp),
                ),
              ],
            )
          else
            Row(
              children: [
                Text('伏笔 / 线索追踪',
                    style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface)),
                const SizedBox(width: 12),
                if (openCount > 0)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(
                      color: scheme.error.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Text('$openCount 条未回收',
                        style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: scheme.error)),
                  ),
                const Spacer(),
                FilledButton.icon(
                  onPressed: () => _edit(null, dp),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('新增伏笔'),
                ),
              ],
            ),
          const SizedBox(height: 12),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 0, label: Text('全部')),
              ButtonSegment(value: 1, label: Text('未回收')),
              ButtonSegment(value: 2, label: Text('已回收')),
            ],
            selected: {_filter},
            onSelectionChanged: (s) => setState(() => _filter = s.first),
          ),
          const SizedBox(height: 14),
          Expanded(
            child: list.isEmpty
                ? _empty(scheme, dp)
                : ListView.builder(
                    itemCount: list.length,
                    itemBuilder: (context, i) =>
                        _card(scheme, list[i], dp),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _empty(ColorScheme scheme, DocumentProvider dp) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.gesture_outlined,
              size: 54, color: scheme.primary.withValues(alpha: 0.4)),
          const SizedBox(height: 12),
          Text('还没有记录伏笔，点击右上角新增',
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _card(ColorScheme scheme, LibraryEntry e, DocumentProvider dp) {
    final resolved = _status(e) == _stResolved;
    final planted = e.field('planted');
    final recovered = e.field('recovered');
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(
              resolved
                  ? Icons.check_circle_outline
                  : Icons.pending_outlined,
              color: resolved ? scheme.primary : scheme.error,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(e.title,
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface)),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: (resolved ? scheme.primary : scheme.error)
                              .withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text(resolved ? '已回收' : '未回收',
                            style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color:
                                    resolved ? scheme.primary : scheme.error)),
                      ),
                    ],
                  ),
                  if (planted.isNotEmpty || recovered.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    // §26-5：埋设/回收位置可点，直接跳到对应章节
                    Wrap(
                      spacing: 8,
                      runSpacing: 4,
                      children: [
                        if (planted.isNotEmpty)
                          _refChip(scheme, '埋设', planted, e.documentId),
                        if (recovered.isNotEmpty)
                          _refChip(scheme, '回收', recovered, e.documentId),
                      ],
                    ),
                  ],
                  if (e.content.trim().isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(e.content.trim(),
                        style: TextStyle(
                            fontSize: 13,
                            height: 1.5,
                            color: scheme.onSurfaceVariant)),
                  ],
                ],
              ),
            ),
            PopupMenuButton<String>(
              tooltip: '操作',
              iconSize: 18,
              onSelected: (v) async {
                if (v == 'edit') {
                  _edit(e, dp);
                } else if (v == 'toggle') {
                  final lp = context.read<LibraryProvider>();
                  final st = resolved ? _stOpen : _stResolved;
                  final fields = Map<String, dynamic>.from(e.fields);
                  fields['status'] = st;
                  if (st == _stResolved && recovered.trim().isEmpty) {
                    fields['recovered'] = '已回收';
                  }
                  await lp.update(e.copyWith(fields: fields));
                } else if (v == 'delete') {
                  await context.read<LibraryProvider>().delete(e);
                }
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'edit', child: Text('编辑')),
                PopupMenuItem(
                    value: 'toggle',
                    child: Text(resolved ? '标记未回收' : '标记已回收')),
                const PopupMenuItem(value: 'delete', child: Text('删除')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  String _status(LibraryEntry e) {
    final s = e.field('status');
    return s == _stResolved ? _stResolved : _stOpen;
  }

  /// 埋设/回收引用是否可点（章节号或章节标题，且伏笔绑定在具体作品上）
  bool _linkable(int? docId, String ref) {
    final r = ref.trim();
    if (docId == null || r.isEmpty) return false;
    return r != '已回收' && r != '已完成';
  }

  Widget _refChip(ColorScheme scheme, String kind, String ref, int? docId) {
    final link = _linkable(docId, ref);
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: link ? () => _jump(docId!, ref) : null,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('$kind：',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            Flexible(
              child: Text(ref,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12,
                      color: link ? scheme.primary : scheme.onSurfaceVariant,
                      decoration:
                          link ? TextDecoration.underline : null)),
            ),
            if (link) ...[
              const SizedBox(width: 3),
              Icon(Icons.north_east, size: 12, color: scheme.primary),
            ],
          ],
        ),
      ),
    );
  }

  /// 跳到埋设/回收所在的章节（§26-5）。
  /// 引用可能写的是章节号（"3" / "第3章"）或章节标题。
  Future<void> _jump(int docId, String ref) async {
    final dp = context.read<DocumentProvider>();
    List<Chapter> chapters;
    try {
      chapters = await dp.chaptersOf(docId);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('读取章节失败')));
      }
      return;
    }
    if (!mounted) return;
    final q = ref.trim();
    Chapter? hit;
    final m = RegExp(r'\d+').firstMatch(q);
    if (m != null) {
      final n = int.tryParse(m.group(0) ?? '');
      if (n != null && n >= 1 && n <= chapters.length) {
        hit = chapters[n - 1];
      }
    }
    if (hit == null) {
      for (final c in chapters) {
        final t = c.title.trim();
        if (t.isNotEmpty && (q.contains(t) || t.contains(q))) {
          hit = c;
          break;
        }
      }
    }
    if (hit?.id == null) {
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('未在本书中找到「$q」对应的章节')));
      return;
    }
    context.go('/novel/$docId?chapter=${hit!.id}');
  }

  Future<void> _edit(LibraryEntry? e, DocumentProvider dp) async {
    final lp = context.read<LibraryProvider>();
    final title = TextEditingController(text: e?.title ?? '');
    final planted = TextEditingController(text: e?.field('planted') ?? '');
    final recovered = TextEditingController(text: e?.field('recovered') ?? '');
    final content = TextEditingController(text: e?.content ?? '');

    final docChoices = dp.documents.where((d) => !d.isDeleted).toList();
    int? docId = e?.documentId ??
        (docChoices.isNotEmpty ? docChoices.first.id : null);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text(e == null ? '新增伏笔' : '编辑伏笔'),
          content: SizedBox(
            width: AppLayout.dialogWidth(context, 420),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(
                      controller: title,
                      decoration:
                          const InputDecoration(labelText: '伏笔 / 线索内容')),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                            controller: planted,
                            decoration: const InputDecoration(
                                labelText: '埋设位置',
                                hintText: '如 第 2 章')),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextField(
                            controller: recovered,
                            decoration: const InputDecoration(
                                labelText: '回收位置', hintText: '如 第 30 章')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                      controller: content,
                      minLines: 2,
                      maxLines: 6,
                      decoration: const InputDecoration(labelText: '备注 / 计划')),
                  const SizedBox(height: 12),
                  if (docChoices.isNotEmpty)
                    DropdownButtonFormField<int?>(
                      initialValue: docId,
                      isDense: true,
                      decoration: const InputDecoration(
                          labelText: '归属作品', isDense: true),
                      items: [
                        const DropdownMenuItem<int?>(
                            value: null, child: Text('全局')),
                        ...docChoices.map((d) => DropdownMenuItem<int?>(
                            value: d.id,
                            child: Text(d.title,
                                overflow: TextOverflow.ellipsis))),
                      ],
                      onChanged: (v) => setLocal(() => docId = v),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('保存')),
          ],
        ),
      ),
    );
    if (saved != true) return;
    final name = title.text.trim();
    if (name.isEmpty) return;
    final fields = {
      'status': e == null ? _stOpen : _status(e),
      'planted': planted.text.trim(),
      'recovered': recovered.text.trim(),
    };
    if (e == null) {
      await lp.create(
        type: AppConstants.libClue,
        title: name,
        content: content.text.trim(),
        fields: fields,
        documentId: docId,
      );
    } else {
      await lp.update(e.copyWith(
        title: name,
        content: content.text.trim(),
        fields: fields,
        documentId: docId,
        clearDocument: docId == null,
      ));
    }
  }
}
