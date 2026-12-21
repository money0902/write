import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../data/models/library_entry.dart';
import '../../providers/document_provider.dart';
import '../../providers/library_provider.dart';
import '../../core/responsive/app_layout.dart';

/// 剧情时间线可视化：把「时间线」条目按时间（或手动顺序）排成竖向时间轴。
class TimelinePage extends StatefulWidget {
  const TimelinePage({super.key});

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> {
  int? _scopeDocId; // null = 全部（全局 + 各书合并）

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lp = context.watch<LibraryProvider>();
    final dp = context.watch<DocumentProvider>();

    final all = <LibraryEntry>[
      ...lp.globals(type: AppConstants.libTimeline),
      ...dp.documents.where((d) => !d.isDeleted).expand(
          (d) => lp.forDocument(d.id!, type: AppConstants.libTimeline)),
    ];
    final scoped = _scopeDocId == null
        ? all
        : all.where((e) => e.documentId == _scopeDocId).toList();
    final sorted = _sort(scoped);

    return Padding(
      padding: AppLayout.isPhone(context)
          ? const EdgeInsets.fromLTRB(16, 12, 16, 16)
          : const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (AppLayout.isPhone(context)) ...[
            Row(
              children: [
                Expanded(
                  child: Text('剧情时间线',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface)),
                ),
                IconButton.filled(
                  tooltip: '新增节点',
                  icon: const Icon(Icons.add),
                  onPressed: () => _edit(null, dp),
                ),
              ],
            ),
            const SizedBox(height: 8),
            _scopeSelector(scheme, dp, all, width: double.infinity),
          ] else
            Row(
              children: [
                Text('剧情时间线',
                    style: TextStyle(
                        fontSize: 24,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface)),
                const Spacer(),
                _scopeSelector(scheme, dp, all),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: () => _edit(null, dp),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('新增节点'),
                ),
              ],
            ),
          const SizedBox(height: 4),
          Text('按「时间」字段相排序；点击卡片可编辑时间、地点与事件',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          Expanded(
            child: sorted.isEmpty
                ? _empty(scheme, dp)
                : ListView.builder(
                    itemCount: sorted.length,
                    itemBuilder: (context, i) => _node(
                      scheme,
                      sorted[i],
                      first: i == 0,
                      last: i == sorted.length - 1,
                      onEdit: () => _edit(sorted[i], dp),
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  Widget _scopeSelector(
      ColorScheme scheme, DocumentProvider dp, List<LibraryEntry> all,
      {double width = 180}) {
    final docIds = <int>{
      for (final e in all)
        if (e.documentId != null) e.documentId!,
    };
    final options = dp.documents
        .where((d) => !d.isDeleted && docIds.contains(d.id))
        .toList();
    return SizedBox(
      width: width,
      child: DropdownButtonFormField<int?>(
        initialValue: _scopeDocId,
        isDense: true,
        decoration: const InputDecoration(
            labelText: '范围', isDense: true, border: OutlineInputBorder()),
        items: [
          const DropdownMenuItem<int?>(value: null, child: Text('全部作品')),
          ...options.map((d) => DropdownMenuItem<int?>(
              value: d.id,
              child: Text(d.title, overflow: TextOverflow.ellipsis))),
        ],
        onChanged: (v) => setState(() => _scopeDocId = v),
      ),
    );
  }

  Widget _empty(ColorScheme scheme, DocumentProvider dp) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.timeline_outlined,
              size: 54, color: scheme.primary.withValues(alpha: 0.4)),
          const SizedBox(height: 12),
          Text('还没有时间线节点',
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: () => _edit(null, dp),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('新增节点'),
          ),
        ],
      ),
    );
  }

  Widget _node(ColorScheme scheme, LibraryEntry e,
      {required bool first, required bool last, required VoidCallback onEdit}) {
    final time = e.field('time');
    final loc = e.field('location');
    final chars = e.field('characters');
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 96,
            child: Padding(
              padding: const EdgeInsets.only(top: 14, right: 10),
              child: Text(
                time.isEmpty ? '—' : time,
                textAlign: TextAlign.right,
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: scheme.primary),
              ),
            ),
          ),
          SizedBox(
            width: 24,
            child: Column(
              children: [
                Container(
                  width: 3,
                  height: 14,
                  color: first ? Colors.transparent : scheme.outlineVariant,
                ),
                Container(
                  width: 12,
                  height: 12,
                  decoration: BoxDecoration(
                    color: scheme.primary,
                    shape: BoxShape.circle,
                    border: Border.all(color: scheme.surface, width: 2),
                  ),
                ),
                Expanded(
                  child: Container(
                    width: 3,
                    color: last ? Colors.transparent : scheme.outlineVariant,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Card(
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: onEdit,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(e.title,
                            style: TextStyle(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface)),
                        if (loc.isNotEmpty || chars.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Wrap(
                            spacing: 8,
                            runSpacing: 4,
                            children: [
                              if (loc.isNotEmpty)
                                _chip(scheme, Icons.place_outlined, loc),
                              if (chars.isNotEmpty)
                                _chip(scheme, Icons.people_outline, chars),
                            ],
                          ),
                        ],
                        if (e.content.trim().isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text(e.content.trim(),
                              style: TextStyle(
                                  fontSize: 13,
                                  height: 1.6,
                                  color: scheme.onSurfaceVariant)),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _chip(ColorScheme scheme, IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: scheme.primary),
          const SizedBox(width: 4),
          Text(text,
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  List<LibraryEntry> _sort(List<LibraryEntry> list) {
    final copy = List<LibraryEntry>.from(list);
    copy.sort((a, b) {
      final ka = _timeKey(a.field('time'));
      final kb = _timeKey(b.field('time'));
      if (ka != kb) return ka.compareTo(kb);
      return a.sortOrder.compareTo(b.sortOrder);
    });
    return copy;
  }

  double _timeKey(String time) {
    final m = RegExp(r'-?\d+(\.\d+)?').firstMatch(time);
    if (m != null) return double.tryParse(m.group(0)!) ?? 1e18;
    return 1e18; // 无数字时间的排在最后（保留手动顺序）
  }

  Future<void> _edit(LibraryEntry? e, DocumentProvider dp) async {
    final lp = context.read<LibraryProvider>();
    final title = TextEditingController(text: e?.title ?? '');
    final time = TextEditingController(text: e?.field('time') ?? '');
    final loc = TextEditingController(text: e?.field('location') ?? '');
    final chars = TextEditingController(text: e?.field('characters') ?? '');
    final content = TextEditingController(text: e?.content ?? '');

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(e == null ? '新增时间线节点' : '编辑节点'),
        content: SizedBox(
          width: AppLayout.dialogWidth(context, 420),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                    controller: title,
                    decoration: const InputDecoration(labelText: '事件 / 标题')),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                          controller: time,
                          decoration: const InputDecoration(
                              labelText: '时间', hintText: '如 第 3 章 / 三年后')),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                          controller: loc,
                          decoration:
                              const InputDecoration(labelText: '地点')),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                    controller: chars,
                    decoration:
                        const InputDecoration(labelText: '涉及人物（逗号分隔）')),
                const SizedBox(height: 12),
                TextField(
                    controller: content,
                    minLines: 2,
                    maxLines: 6,
                    decoration: const InputDecoration(labelText: '事件描述')),
              ],
            ),
          ),
        ),
        actions: [
          if (e != null)
            TextButton(
              onPressed: () async {
                await lp.delete(e);
                if (ctx.mounted) Navigator.pop(ctx, false);
              },
              child: Text('删除', style: TextStyle(color: Theme.of(ctx).colorScheme.error)),
            ),
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('保存')),
        ],
      ),
    );
    if (saved != true) return;
    final name = title.text.trim();
    if (name.isEmpty) return;
    final fields = {
      'time': time.text.trim(),
      'location': loc.text.trim(),
      'characters': chars.text.trim(),
    };
    if (e == null) {
      await lp.create(
        type: AppConstants.libTimeline,
        title: name,
        content: content.text.trim(),
        fields: fields,
        documentId: _scopeDocId,
      );
    } else {
      await lp.update(e.copyWith(
        title: name,
        content: content.text.trim(),
        fields: fields,
      ));
    }
  }
}
