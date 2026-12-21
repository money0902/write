import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/responsive/app_layout.dart';
import '../../core/utils/backup_utils.dart';
import '../../core/utils/text_utils.dart';
import '../../data/models/category.dart';
import '../../data/models/document.dart';
import '../../data/services/sync_service.dart';
import '../../providers/document_provider.dart';
import 'widgets/document_card.dart';
import 'widgets/novel_card.dart';

class DocumentListPage extends StatefulWidget {
  const DocumentListPage({super.key});

  @override
  State<DocumentListPage> createState() => _DocumentListPageState();
}

class _DocumentListPageState extends State<DocumentListPage> {
  final _searchCtrl = TextEditingController();

  /// 每本小说的章节数（书架卡片用）
  Map<int, int> _chapterCounts = {};
  bool _countsLoaded = false;
  DateTime? _lastSyncAt;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_countsLoaded) return;
    _countsLoaded = true;
    // 构建期直接 loadAll → 同步 notifyListeners → "setState during build"
    // 红屏，等首帧渲染完再加载
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _loadCounts();
    });
  }

  Future<void> _loadCounts() async {
    try {
      final p = context.read<DocumentProvider>();
      await p.loadAll();
      final counts = await p.chapterCounts();
      final syncAt = await SyncService.lastSyncAt();
      if (mounted) {
        setState(() {
          _chapterCounts = counts;
          _lastSyncAt = syncAt;
        });
      }
    } catch (_) {
      // 读库失败保留默认值，不让页面卡在加载态
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _openDocument(Document doc) async {
    if (doc.docType == AppConstants.docTypeNovel && doc.isChaptered) {
      // 预加载：先把本书的卷/章读进 Provider，再跳转。工作台首帧即可直接
      // 渲染完整界面，避免"加载页 → 编辑器"的页面替换卡顿感。
      try {
        await context.read<DocumentProvider>().openDocument(doc);
      } catch (_) {}
      if (!mounted) return;
      context.go('/novel/${doc.id}');
      return;
    }
    await _openEditor(doc);
  }

  Future<void> _openEditor(Document doc) async {
    final provider = context.read<DocumentProvider>();
    await provider.openDocument(doc);
    if (mounted) context.go('/editor');
  }

  Future<void> _newNovel() async {
    await context.read<DocumentProvider>().loadAll();
    if (mounted) context.go('/novel/create');
  }

  Future<void> _newDocument() async {
    final result = await showDialog<_NewDocResult>(
      context: context,
      builder: (_) => _NewDocumentDialog(
        categories: context.read<DocumentProvider>().categories,
      ),
    );
    if (result == null || !mounted) return;
    final provider = context.read<DocumentProvider>();
    final doc = await provider.createDocument(
      title: result.title,
      structure: result.structure,
      docType: result.docType,
      categoryId: result.categoryId,
    );
    if (doc.docType == AppConstants.docTypeNovel && doc.isChaptered) {
      if (mounted) context.go('/novel/${doc.id}');
      return;
    }
    await _openEditor(doc);
  }

  Future<void> _rename(Document doc) async {
    final ctrl = TextEditingController(text: doc.title);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('重命名'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '请输入新标题'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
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
    if (name != null && name.trim().isNotEmpty && mounted) {
      await context.read<DocumentProvider>().updateMeta(doc.copyWith(title: name.trim()));
    }
  }

  Future<bool> _confirm(String title, String content) async {
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: Text(title),
            content: Text(content),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('取消')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('确定')),
            ],
          ),
        ) ??
        false;
  }

  // ---------------- 全库备份/恢复（功能 10A） ----------------
  Future<void> _backupMenu() async {
    final scheme = Theme.of(context).colorScheme;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('全库备份 / 恢复'),
        content: SizedBox(
          width: AppLayout.dialogWidth(ctx, 480),
          height: AppLayout.dialogHeight(ctx, 420),
          child: FutureBuilder(
            future: BackupUtils.listBackups(),
            builder: (ctx, snap) {
              if (snap.connectionState != ConnectionState.done) {
                return const Center(child: CircularProgressIndicator());
              }
              final files = snap.data ?? const [];
              if (files.isEmpty) {
                return Center(
                    child: Text('暂无备份，点击下方「立即备份」创建',
                        style: TextStyle(color: scheme.onSurfaceVariant)));
              }
              return ListView.builder(
                itemCount: files.length,
                itemBuilder: (_, i) {
                  final f = files[i];
                  return ListTile(
                    dense: true,
                    leading: const Icon(Icons.storage_outlined, size: 20),
                    title: Text(f.name,
                        style: const TextStyle(
                            fontSize: 12.5, fontWeight: FontWeight.w600)),
                    subtitle:
                        Text('${f.sizeBytes ~/ 1024} KB', style: const TextStyle(fontSize: 11.5)),
                    trailing: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        TextButton(
                            onPressed: () async {
                              final ok = await _confirm('恢复备份',
                                  '恢复后将覆盖当前全部数据，确定恢复？');
                              if (ok) {
                                await BackupUtils.restoreBackup(f.path);
                                if (ctx.mounted) Navigator.pop(ctx);
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                          content:
                                              Text('备份已恢复，请重启应用生效')));
                                }
                              }
                            },
                            child: const Text('恢复')),
                        TextButton(
                            onPressed: () async {
                              final ok = await _confirm('删除备份',
                                  '确定删除该备份文件？');
                              if (ok) await BackupUtils.deleteBackup(f.path);
                            },
                            child: const Text('删除')),
                      ],
                    ),
                  );
                },
              );
            },
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
          FilledButton.icon(
            onPressed: () async {
              final path = await BackupUtils.backupNow();
              if (ctx.mounted) Navigator.pop(ctx);
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text('备份成功：$path')));
              }
            },
            icon: const Icon(Icons.save_alt, size: 18),
            label: const Text('立即备份'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DocumentProvider>();
    final scheme = Theme.of(context).colorScheme;
    final docs = provider.visibleDocuments;

    final catMap = {
      for (final c in provider.categories) c.id: c.name,
    };

    final isPhone = AppLayout.isPhone(context);

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('我的书架',
            style: TextStyle(
                fontSize: 24,
                fontWeight: FontWeight.w700,
                color: scheme.onSurface)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            _statPill(scheme, Icons.menu_book_outlined,
                '${provider.documents.where((d) => !d.isDeleted && d.docType == AppConstants.docTypeNovel).length} 本'),
            _statPill(scheme, Icons.article_outlined, '${provider.totalCount} 篇'),
            _statPill(scheme, Icons.text_fields, '${provider.totalWords} 字'),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          _lastSyncAt == null
              ? '尚未同步到云端（联网登录后自动同步）'
              : '上次同步：${DateUtils2.relative(_lastSyncAt!)}',
          style: TextStyle(
              fontSize: 11.5,
              color: scheme.onSurfaceVariant.withValues(alpha: 0.85)),
        ),
      ],
    );

    final searchBox = ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 280),
      child: TextField(
        controller: _searchCtrl,
        onChanged: provider.setKeyword,
        decoration: const InputDecoration(
          hintText: '搜索书名、内容…',
          prefixIcon: Icon(Icons.search, size: 20),
          isDense: true,
        ),
      ),
    );

    final moreMenu = PopupMenuButton<String>(
      tooltip: '更多操作',
      icon: const Icon(Icons.more_vert, size: 20),
      onSelected: (v) {
        if (v == 'newDoc') _newDocument();
        if (v == 'backup') _backupMenu();
      },
      itemBuilder: (ctx) => const [
        PopupMenuItem(
          value: 'newDoc',
          child: ListTile(
            leading: Icon(Icons.note_add_outlined, size: 20),
            title: Text('新建文稿'),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'backup',
          child: ListTile(
            leading: Icon(Icons.backup_outlined, size: 20),
            title: Text('全库备份 / 恢复'),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );

    return Padding(
      padding: AppLayout.pagePadding(context),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 顶部标题栏
          if (isPhone) ...[
            titleBlock,
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _searchCtrl,
                    onChanged: provider.setKeyword,
                    decoration: const InputDecoration(
                      hintText: '搜索书名、内容…',
                      prefixIcon: Icon(Icons.search, size: 20),
                      isDense: true,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: '全文搜索',
                  icon: const Icon(Icons.search),
                  onPressed: () => context.go('/search'),
                ),
                IconButton.filled(
                  tooltip: '新建小说',
                  icon: const Icon(Icons.add),
                  onPressed: _newNovel,
                ),
                moreMenu,
              ],
            ),
          ] else
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                titleBlock,
                const Spacer(),
                // 可收缩：固定 280px 会在窄窗口把页头撑出 RenderFlex 溢出
                Flexible(child: searchBox),
                const SizedBox(width: 12),
                FilledButton.icon(
                  onPressed: _newNovel,
                  icon: const Icon(Icons.add, size: 20),
                  label: const Text('新建小说'),
                ),
                const SizedBox(width: 8),
                moreMenu,
              ],
            ),
          const SizedBox(height: 18),
          // 过滤标签
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: _filterSegments(provider),
          ),
          const SizedBox(height: 12),
          // 回收站增强：总数 + 清空按钮
          if (provider.filter == DocFilter.trash) ...[
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
              decoration: BoxDecoration(
                color: scheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: scheme.outlineVariant),
              ),
              child: Row(children: [
                Icon(Icons.delete_sweep_outlined,
                    size: 18, color: scheme.onSurfaceVariant),
                const SizedBox(width: 8),
                Text('回收站共 ${provider.trash.length} 项',
                    style: TextStyle(
                        fontSize: 13, color: scheme.onSurface)),
                const Spacer(),
                TextButton(
                  onPressed: provider.trash.isEmpty
                      ? null
                      : () async {
                          final ok = await _confirm('清空回收站',
                              '清空回收站后所有项目将彻底删除且无法恢复，确定继续吗？');
                          if (ok) {
                            final count = await provider.emptyTrash();
                            if (!mounted) return;
                            ScaffoldMessenger.of(mounted ? context : context)
                                .showSnackBar(SnackBar(content: Text('已清空回收站，删除 $count 项')));
                          }
                        },
                  child: const Text('清空回收站'),
                ),
              ]),
            ),
            const SizedBox(height: 10),
          ],
          // 分类
          if (provider.categories.isNotEmpty)
            SizedBox(
              height: 34,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  _catChip('全部', provider.categoryFilter == null,
                      () => provider.setCategoryFilter(null)),
                  ...provider.categories.map((c) => _catChip(
                        c.name,
                        provider.categoryFilter == c.id,
                        () => provider.setCategoryFilter(c.id),
                        color: Color(c.color),
                      )),
                ],
              ),
            ),
          const SizedBox(height: 8),
          // 列表
          Expanded(
            child: provider.loading && docs.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : docs.isEmpty
                    ? _empty(provider)
                    : GridView.builder(
                        padding: const EdgeInsets.only(top: 8, bottom: 24),
                        gridDelegate:
                            const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 360,
                          mainAxisExtent: 210,
                          crossAxisSpacing: 16,
                          mainAxisSpacing: 16,
                        ),
                        itemCount: docs.length,
                        itemBuilder: (context, i) {
                          final d = docs[i];
                          final inTrash = provider.filter == DocFilter.trash;
                          if (d.docType == AppConstants.docTypeNovel &&
                              d.isChaptered) {
                            return NovelCard(
                              doc: d,
                              chapterCount: _chapterCounts[d.id] ?? 0,
                              inTrash: inTrash,
                              onTap: inTrash
                                  ? () => provider.restore(d)
                                  : () => _openDocument(d),
                              onToggleFavorite: () =>
                                  provider.toggleFavorite(d),
                              onRename: () => _rename(d),
                              onDelete: () async {
                                if (await _confirm('移入回收站',
                                    '确定将《${d.title}》移入回收站吗？')) {
                                  await provider.softDelete(d);
                                }
                              },
                              onRestore: () => provider.restore(d),
                              onDeleteForever: () async {
                                if (await _confirm('彻底删除',
                                    '删除后无法恢复，确定删除《${d.title}》吗？')) {
                                  await provider.deleteForever(d);
                                }
                              },
                            );
                          }
                          return DocumentCard(
                            doc: d,
                            inTrash: inTrash,
                            categoryName: d.categoryId == null
                                ? null
                                : catMap[d.categoryId],
                            onTap: inTrash
                                ? () => provider.restore(d)
                                : () => _openDocument(d),
                            onToggleFavorite: () =>
                                provider.toggleFavorite(d),
                            onRename: () => _rename(d),
                            onDelete: () async {
                              if (await _confirm(
                                  '移入回收站', '确定将《${d.title}》移入回收站吗？')) {
                                await provider.softDelete(d);
                              }
                            },
                            onRestore: () => provider.restore(d),
                            onDeleteForever: () async {
                              if (await _confirm('彻底删除',
                                  '删除后无法恢复，确定删除《${d.title}》吗？')) {
                                await provider.deleteForever(d);
                              }
                            },
                          );
                        },
                      ),
          ),
        ],
      ),
    );
  }

  Widget _filterSegments(DocumentProvider provider) {
    Widget seg(String label, DocFilter f) {
      final selected = provider.filter == f && provider.categoryFilter == null;
      return Padding(
        padding: const EdgeInsets.only(right: 8),
        child: ChoiceChip(
          label: Text(label),
          selected: selected,
          onSelected: (_) => provider.setFilter(f),
        ),
      );
    }

    return Row(children: [
      seg('全部', DocFilter.all),
      seg('收藏', DocFilter.favorite),
      seg('最近', DocFilter.recent),
      seg('回收站', DocFilter.trash),
    ]);
  }

  Widget _statPill(ColorScheme scheme, IconData icon, String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Icon(icon, size: 13, color: scheme.primary),
          const SizedBox(width: 5),
          Text(text,
              style: TextStyle(
                  fontSize: 12,
                  color: scheme.primary,
                  fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }

  Widget _catChip(String label, bool selected, VoidCallback onTap,
      {Color? color}) {    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: FilterChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        avatar: color != null
            ? CircleAvatar(radius: 5, backgroundColor: color)
            : null,
        labelStyle: TextStyle(
            color: selected ? scheme.primary : scheme.onSurfaceVariant),
      ),
    );
  }

  Widget _empty(DocumentProvider provider) {
    final scheme = Theme.of(context).colorScheme;
    final isSearch = provider.keyword.trim().isNotEmpty;
    final inTrash = provider.filter == DocFilter.trash;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 96,
            height: 96,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.08),
              shape: BoxShape.circle,
            ),
            child: Icon(
              inTrash ? Icons.delete_outline : Icons.edit_document,
              size: 44,
              color: scheme.primary.withValues(alpha: 0.7),
            ),
          ),
          const SizedBox(height: 20),
          Text(
            isSearch
                ? '没有找到相关文稿'
                : inTrash
                    ? '回收站是空的'
                    : '书架还空着，创建你的第一本小说吧',
            style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant),
          ),
          if (!isSearch && !inTrash) ...[
            const SizedBox(height: 18),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.icon(
                  onPressed: _newNovel,
                  icon: const Icon(Icons.menu_book_outlined, size: 19),
                  label: const Text('新建小说'),
                ),
                const SizedBox(width: 12),
                OutlinedButton.icon(
                  onPressed: _newDocument,
                  icon: const Icon(Icons.note_add_outlined, size: 19),
                  label: const Text('新建文稿'),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _NewDocResult {
  final String title;
  final String docType;
  final String structure;
  final int? categoryId;
  _NewDocResult(this.title, this.docType, this.structure, this.categoryId);
}

class _NewDocumentDialog extends StatefulWidget {
  final List<Category> categories;
  const _NewDocumentDialog({required this.categories});

  @override
  State<_NewDocumentDialog> createState() => _NewDocumentDialogState();
}

class _NewDocumentDialogState extends State<_NewDocumentDialog> {
  final _titleCtrl = TextEditingController();
  String _type = AppConstants.docTypeGeneral;
  bool _chaptered = false;
  int? _categoryId;

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return AlertDialog(
      title: const Text('新建文稿'),
      content: SizedBox(
        width: AppLayout.dialogWidth(context, 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            TextField(
              controller: _titleCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                  labelText: '标题', hintText: '给文稿起个名字'),
            ),
            const SizedBox(height: 20),
            Text('文稿类型',
                style: TextStyle(
                    fontSize: 13, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                _typeChip('普通文稿', AppConstants.docTypeGeneral),
                _typeChip('作文', AppConstants.docTypeEssay),
                _typeChip('小说', AppConstants.docTypeNovel),
              ],
            ),
            if (_type == AppConstants.docTypeNovel) ...[
              const SizedBox(height: 16),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _chaptered,
                onChanged: (v) => setState(() => _chaptered = v),
                title: const Text('按卷 / 章节组织'),
                subtitle: const Text('适合长篇小说，可分组管理章节'),
              ),
            ],
            if (widget.categories.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text('所属分类',
                  style: TextStyle(
                      fontSize: 13, color: scheme.onSurfaceVariant)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: widget.categories.map((c) {
                  final selected = _categoryId == c.id;
                  return ChoiceChip(
                    label: Text(c.name),
                    selected: selected,
                    onSelected: (_) => setState(
                        () => _categoryId = selected ? null : c.id),
                  );
                }).toList(),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(
          onPressed: () => Navigator.pop(
            context,
            _NewDocResult(
              _titleCtrl.text,
              _type,
              _chamberedValue(),
              _categoryId,
            ),
          ),
          child: const Text('创建'),
        ),
      ],
    );
  }

  String _chamberedValue() {
    if (_type == AppConstants.docTypeNovel && _chaptered) {
      return AppConstants.structureChaptered;
    }
    return AppConstants.structureFlat;
  }

  Widget _typeChip(String label, String value) {
    return ChoiceChip(
      label: Text(label),
      selected: _type == value,
      onSelected: (_) => setState(() {
        _type = value;
        if (value != AppConstants.docTypeNovel) _chaptered = false;
      }),
    );
  }
}
