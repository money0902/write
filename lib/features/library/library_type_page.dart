import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/responsive/app_layout.dart';
import '../../data/models/document.dart';
import '../../data/models/library_entry.dart';
import '../../data/services/ai_service.dart';
import '../../providers/document_provider.dart';
import '../../providers/library_provider.dart';

typedef _FieldSpec = (String key, String label, int lines, String hint);

class _TypeMeta {
  final String title;
  final String itemLabel;
  final String contentLabel;
  final String contentHint;
  final String searchHint;
  final List<_FieldSpec> fields;
  const _TypeMeta({
    required this.title,
    required this.itemLabel,
    required this.contentLabel,
    required this.contentHint,
    required this.searchHint,
    required this.fields,
  });
}

const Map<String, _TypeMeta> _meta = {
  'character': _TypeMeta(
    title: '人物角色卡',
    itemLabel: '姓名',
    contentLabel: '人物简介',
    contentHint: '记录角色的背景故事、成长经历等…',
    searchHint: '搜索角色…',
    fields: [
      ('role', '角色定位', 1, '主角 / 配角 / 反派…'),
      ('gender', '性别', 1, '男 / 女 / 其他'),
      ('age', '年龄', 1, '如：18 岁'),
      ('appearance', '外貌', 3, '五官、身形、衣着等'),
      ('personality', '性格', 3, '性格特点与行为习惯'),
      ('relationships', '人物关系', 3, '与其他角色的关系'),
    ],
  ),
  'world': _TypeMeta(
    title: '世界观设定集',
    itemLabel: '名称',
    contentLabel: '详细设定',
    contentHint: '背景、势力、地理、规则体系…',
    searchHint: '搜索设定…',
    fields: [
      ('category', '分类', 1, '地理 / 势力 / 规则 / 历史…'),
      ('keywords', '关键词', 1, '用逗号分隔'),
    ],
  ),
  'inspiration': _TypeMeta(
    title: '灵感本 / 素材库',
    itemLabel: '标题',
    contentLabel: '内容',
    contentHint: '随手记录灵感、片段、金句素材…',
    searchHint: '搜索灵感…',
    fields: [],
  ),
  'timeline': _TypeMeta(
    title: '剧情时间线',
    itemLabel: '事件',
    contentLabel: '事件详情',
    contentHint: '事件经过与影响…',
    searchHint: '搜索事件…',
    fields: [
      ('time', '时间', 1, '如：第三日清晨 / 元年春'),
      ('location', '地点', 1, '如：青云山'),
      ('characters', '相关人物', 1, '用逗号分隔'),
    ],
  ),
};

class LibraryTypePage extends StatefulWidget {
  final String type;
  const LibraryTypePage({super.key, required this.type});

  @override
  State<LibraryTypePage> createState() => _LibraryTypePageState();
}

class _LibraryTypePageState extends State<LibraryTypePage> {
  LibraryEntry? _selected;
  bool _creating = false;
  String _keyword = '';
  final _quickCtrl = TextEditingController();
  bool _quickBusy = false;

  @override
  void dispose() {
    _quickCtrl.dispose();
    super.dispose();
  }

  List<LibraryEntry> _visible(List<LibraryEntry> all) {
    List<LibraryEntry> list;
    if (_keyword.trim().isEmpty) {
      list = List.of(all);
    } else {
      final k = _keyword.trim().toLowerCase();
      list = all
          .where((e) =>
              e.title.toLowerCase().contains(k) ||
              e.content.toLowerCase().contains(k))
          .toList();
    }
    // 置顶：收藏优先（功能 11A）
    list.sort((a, b) {
      if (a.isFavorite != b.isFavorite) return a.isFavorite ? -1 : 1;
      return 0;
    });
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<LibraryProvider>();
    final scheme = Theme.of(context).colorScheme;
    final meta = _meta[widget.type]!;
    final entries = _visible(provider.byType(widget.type));

    return Padding(
      padding: AppLayout.isPhone(context)
          ? const EdgeInsets.fromLTRB(16, 12, 16, 12)
          : const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (AppLayout.isPhone(context)) ...[
            Row(
              children: [
                Expanded(
                  child: Text(meta.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface)),
                ),
                Text('${provider.countOf(widget.type)} 条',
                    style: TextStyle(
                        fontSize: 12, color: scheme.onSurfaceVariant)),
                const SizedBox(width: 4),
                IconButton.filled(
                  tooltip: '新建',
                  icon: const Icon(Icons.add),
                  onPressed: () => setState(() {
                    _creating = true;
                    _selected = null;
                  }),
                ),
              ],
            ),
            const SizedBox(height: 8),
            TextField(
              onChanged: (v) => setState(() => _keyword = v),
              decoration: InputDecoration(
                hintText: meta.searchHint,
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
              ),
            ),
          ] else
            Row(
              children: [
                Text(meta.title,
                    style: TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface)),
                const SizedBox(width: 12),
                Text('${provider.countOf(widget.type)} 条',
                    style: TextStyle(
                        fontSize: 13, color: scheme.onSurfaceVariant)),
                const Spacer(),
                SizedBox(
                  width: 240,
                  child: TextField(
                    onChanged: (v) => setState(() => _keyword = v),
                    decoration: InputDecoration(
                      hintText: meta.searchHint,
                      prefixIcon: const Icon(Icons.search, size: 20),
                      isDense: true,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: () =>
                      setState(() {
                        _creating = true;
                        _selected = null;
                      }),
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('新建'),
                ),
              ],
            ),
          const SizedBox(height: 16),
          // 灵感快速收集条（功能 11A）
          if (widget.type == 'inspiration') ...[
            _quickCapture(scheme, provider),
            const SizedBox(height: 14),
          ],
          Expanded(
            child: AppLayout.isPhone(context)
                // 手机：列表 / 详情二选一，避免 280px 列表把详情挤到没空间。
                ? ((_creating || _selected != null)
                    ? _detail(provider, meta, onBack: () => setState(() {
                        _creating = false;
                        _selected = null;
                      }))
                    : _list(provider, entries))
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(
                        width: 280,
                        child: _list(provider, entries),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: _detail(provider, meta)),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  /// 灵感快速收集：一行输入 + 记下 / AI 扩写成卡
  Widget _quickCapture(ColorScheme scheme, LibraryProvider provider) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.2)),
      ),
      child: AppLayout.isPhone(context)
          ? Column(
              children: [
                Row(
                  children: [
                    Icon(Icons.bolt, size: 20, color: scheme.primary),
                    const SizedBox(width: 10),
                    Expanded(
                      child: TextField(
                        controller: _quickCtrl,
                        minLines: 1,
                        maxLines: 3,
                        decoration: const InputDecoration(
                          hintText: '闪过什么灵感？随手记一句…',
                          isDense: true,
                          border: InputBorder.none,
                        ),
                        onSubmitted: (_) => _quickSave(provider, expand: false),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _quickBusy
                            ? null
                            : () => _quickSave(provider, expand: false),
                        icon: const Icon(Icons.edit_note, size: 18),
                        label: const Text('记下'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.tonalIcon(
                        onPressed: _quickBusy
                            ? null
                            : () => _quickSave(provider, expand: true),
                        icon: _quickBusy
                            ? const SizedBox(
                                width: 15,
                                height: 15,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.auto_awesome, size: 17),
                        label: const Text('AI 扩写'),
                      ),
                    ),
                  ],
                ),
              ],
            )
          : Row(
              children: [
                Icon(Icons.bolt, size: 20, color: scheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _quickCtrl,
                    minLines: 1,
                    maxLines: 3,
                    decoration: const InputDecoration(
                      hintText: '闪过什么灵感？随手记一句…（回车保存）',
                      isDense: true,
                      border: InputBorder.none,
                    ),
                    onSubmitted: (_) => _quickSave(provider, expand: false),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton.icon(
                  onPressed:
                      _quickBusy ? null : () => _quickSave(provider, expand: false),
                  icon: const Icon(Icons.edit_note, size: 18),
                  label: const Text('记下'),
                ),
                const SizedBox(width: 8),
                FilledButton.tonalIcon(
                  onPressed:
                      _quickBusy ? null : () => _quickSave(provider, expand: true),
                  icon: _quickBusy
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome, size: 17),
                  label: const Text('AI 扩写成卡'),
                ),
              ],
            ),
    );
  }

  /// 快速保存灵感；expand=true 时先用 AI 扩写成结构卡片
  Future<void> _quickSave(LibraryProvider provider, {required bool expand}) async {
    final text = _quickCtrl.text.trim();
    if (text.isEmpty) return;
    if (expand) {
      setState(() => _quickBusy = true);
    }
    try {
      String title = text.length > 18 ? '${text.substring(0, 18)}…' : text;
      String content = text;
      if (expand) {
        const ai = AiService();
        final out = await ai.run(
          action: 'inspiration_card',
          text: text,
          instruction: '把这条灵感扩写成一张结构卡片，包含：主题、核心点子、可拓展方向、可用场景。',
        );
        if (out.trim().isNotEmpty) content = out.trim();
      }
      final e = await provider.create(
        type: 'inspiration',
        title: title,
        content: content,
      );
      if (!mounted) return;
      _quickCtrl.clear();
      setState(() {
        _selected = e;
        _creating = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(expand ? '已扩写并保存到灵感本' : '已记下灵感')));
    } on AiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _quickBusy = false);
    }
  }

  Widget _list(LibraryProvider provider, List<LibraryEntry> entries) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: entries.isEmpty
          ? Center(
              child: Text(
                _keyword.trim().isEmpty ? '暂无内容，点击「新建」开始' : '没有找到相关内容',
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.symmetric(vertical: 6),
              itemCount: entries.length,
              separatorBuilder: (_, __) =>
                  Divider(height: 1, color: scheme.outlineVariant),
              itemBuilder: (context, i) {
                final e = entries[i];
                final selected = e.id == _selected?.id && !_creating;
                return Material(
                  color: selected
                      ? scheme.primary.withValues(alpha: 0.12)
                      : Colors.transparent,
                  child: InkWell(
                    onTap: () => setState(() {
                      _selected = e;
                      _creating = false;
                    }),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 14, vertical: 11),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    if (e.isFavorite) ...[
                                      Icon(Icons.star,
                                          size: 13, color: scheme.primary),
                                      const SizedBox(width: 4),
                                    ],
                                    Flexible(
                                      child: Text(
                                        e.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 14,
                                          fontWeight: selected
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: selected
                                              ? scheme.primary
                                              : scheme.onSurface,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  _subtitle(e),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                      fontSize: 12,
                                      color: scheme.onSurfaceVariant),
                                ),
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
    );
  }

  String _subtitle(LibraryEntry e) {
    switch (e.type) {
      case 'character':
        return e.field('role').isEmpty ? '未设置定位' : e.field('role');
      case 'world':
        return e.field('category').isEmpty ? '未分类' : e.field('category');
      case 'timeline':
        return e.field('time').isEmpty ? '未设置时间' : e.field('time');
      default:
        return e.content.trim().isEmpty
            ? '（空）'
            : e.content.trim().replaceAll('\n', ' ');
    }
  }

  Widget _detail(LibraryProvider provider, _TypeMeta meta,
      {VoidCallback? onBack}) {
    final scheme = Theme.of(context).colorScheme;
    if (!_creating && _selected == null) {
      return Container(
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.menu_book_outlined,
                  size: 48, color: scheme.onSurfaceVariant.withValues(alpha: 0.4)),
              const SizedBox(height: 12),
              Text('选择左侧条目查看，或点击「新建」',
                  style:
                      TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      );
    }
    return _EntryEditor(
      key: ValueKey(_creating ? 'new' : _selected?.id),
      entry: _creating ? null : _selected,
      type: widget.type,
      meta: meta,
      onBack: onBack,
      onSaved: (e) => setState(() {
        _selected = e;
        _creating = false;
      }),
      onDeleted: () => setState(() {
        _selected = null;
        _creating = false;
      }),
    );
  }
}

class _EntryEditor extends StatefulWidget {
  final LibraryEntry? entry;
  final String type;
  final _TypeMeta meta;
  final ValueChanged<LibraryEntry> onSaved;
  final VoidCallback onDeleted;

  /// 手机端：从详情返回列表。
  final VoidCallback? onBack;
  const _EntryEditor({
    super.key,
    required this.entry,
    required this.type,
    required this.meta,
    required this.onSaved,
    required this.onDeleted,
    this.onBack,
  });

  @override
  State<_EntryEditor> createState() => _EntryEditorState();
}

class _EntryEditorState extends State<_EntryEditor> {
  late final TextEditingController _title;
  late final TextEditingController _content;
  final Map<String, TextEditingController> _fields = {};
  bool _favorite = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    _title = TextEditingController(text: e?.title ?? '');
    _content = TextEditingController(text: e?.content ?? '');
    _favorite = e?.isFavorite ?? false;
    for (final f in widget.meta.fields) {
      _fields[f.$1] = TextEditingController(text: e?.field(f.$1) ?? '');
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _content.dispose();
    for (final c in _fields.values) {
      c.dispose();
    }
    super.dispose();
  }

  Map<String, dynamic> _buildFields() {
    final map = <String, dynamic>{};
    for (final entry in _fields.entries) {
      final v = entry.value.text.trim();
      if (v.isNotEmpty) map[entry.key] = v;
    }
    return map;
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('请填写${widget.meta.itemLabel}')));
      return;
    }
    setState(() => _saving = true);
    final provider = context.read<LibraryProvider>();
    try {
      LibraryEntry saved;
      if (widget.entry == null) {
        saved = await provider.create(
          type: widget.type,
          title: _title.text,
          content: _content.text,
          fields: _buildFields(),
        );
      } else {
        saved = widget.entry!.copyWith(
          title: _title.text.trim(),
          content: _content.text,
          fields: _buildFields(),
          isFavorite: _favorite,
        );
        await provider.update(saved);
      }
      if (!mounted) return;
      widget.onSaved(saved);
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// 把全局条目复制进某本小说（本书设定 → 可在工作台抽屉里看到）
  Future<void> _copyToBook() async {
    final e = widget.entry!;
    final messenger = ScaffoldMessenger.of(context);
    final dp = context.read<DocumentProvider>();
    await dp.loadAll();
    final books = dp.documents
        .where((d) => !d.isDeleted && d.docType == 'novel')
        .toList();
    if (books.isEmpty) {
      messenger.showSnackBar(
          const SnackBar(content: Text('还没有小说，先去书架「新建小说」吧')));
      return;
    }
    if (!mounted) return;
    final target = await showDialog<Document>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('把《${e.title}》引用到'),
        children: [
          for (final b in books)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, b),
              child: Text('《${b.title}》'),
            ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    await context
        .read<LibraryProvider>()
        .copyToDocument(e, target.id!);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('已复制到《${target.title}》的本书设定')));
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除'),
        content: const Text('确定删除该条目吗？此操作不可恢复。'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('删除')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<LibraryProvider>().delete(widget.entry!);
    if (mounted) widget.onDeleted();
  }

  /// 用 AI 把当前内容扩写成结构卡片（功能 11A）
  Future<void> _aiExpand() async {
    final base = _content.text.trim().isEmpty ? _title.text.trim() : _content.text.trim();
    if (base.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('先写点内容再让 AI 扩写')));
      return;
    }
    setState(() => _saving = true);
    try {
      const ai = AiService();
      final out = await ai.run(
        action: 'inspiration_card',
        text: base,
        instruction: '把这条灵感扩写成一张结构化创意卡片。',
      );
      if (!mounted) return;
      _content.text = out.trim();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已扩写，检查后点保存')));
    } on AiException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isNew = widget.entry == null;
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 8),
            child: Row(
              children: [
                if (widget.onBack != null)
                  IconButton(
                    tooltip: '返回列表',
                    icon: const Icon(Icons.arrow_back),
                    onPressed: widget.onBack,
                  ),
                Expanded(
                  child: Text(isNew ? '新建${widget.meta.title}' : '编辑',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface)),
                ),
                if (!isNew)
                  IconButton(
                    tooltip: _favorite ? '取消收藏' : '收藏',
                    icon: Icon(
                      _favorite ? Icons.star : Icons.star_border,
                      color: _favorite ? scheme.primary : scheme.onSurfaceVariant,
                    ),
                    onPressed: () => setState(() => _favorite = !_favorite),
                  ),
                if (!isNew && widget.entry!.documentId == null)
                  IconButton(
                    tooltip: '引用到某本书',
                    icon: Icon(Icons.library_add_outlined,
                        color: scheme.onSurfaceVariant),
                    onPressed: _copyToBook,
                  ),
                if (!isNew)
                  IconButton(
                    tooltip: '删除',
                    icon: Icon(Icons.delete_outline,
                        color: scheme.onSurfaceVariant),
                    onPressed: _delete,
                  ),
                if (widget.type == 'inspiration') ...[
                  const SizedBox(width: 4),
                  if (AppLayout.isPhone(context))
                    IconButton(
                      tooltip: 'AI 扩写',
                      icon: const Icon(Icons.auto_awesome, size: 20),
                      onPressed: _saving ? null : _aiExpand,
                    )
                  else
                    OutlinedButton.icon(
                      onPressed: _saving ? null : _aiExpand,
                      icon: const Icon(Icons.auto_awesome, size: 17),
                      label: const Text('AI 扩写'),
                    ),
                ],
                const SizedBox(width: 8),
                if (AppLayout.isPhone(context))
                  IconButton.filled(
                    tooltip: '保存',
                    icon: const Icon(Icons.check, size: 20),
                    onPressed: _saving ? null : _save,
                  )
                else
                  FilledButton.icon(
                    onPressed: _saving ? null : _save,
                    icon: const Icon(Icons.check, size: 18),
                    label: const Text('保存'),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _title,
                    decoration: InputDecoration(
                      labelText: widget.meta.itemLabel,
                      prefixIcon: const Icon(Icons.label_outline),
                    ),
                  ),
                  for (final f in widget.meta.fields) ...[
                    const SizedBox(height: 14),
                    TextField(
                      controller: _fields[f.$1],
                      minLines: f.$3,
                      maxLines: f.$3 > 1 ? f.$3 + 3 : 1,
                      decoration: InputDecoration(
                        labelText: f.$2,
                        hintText: f.$4,
                        alignLabelWithHint: f.$3 > 1,
                      ),
                    ),
                  ],
                  const SizedBox(height: 14),
                  TextField(
                    controller: _content,
                    minLines: 6,
                    maxLines: null,
                    decoration: InputDecoration(
                      labelText: widget.meta.contentLabel,
                      hintText: widget.meta.contentHint,
                      alignLabelWithHint: true,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
