import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:markdown_widget/markdown_widget.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/responsive/app_layout.dart';
import '../../core/utils/book_context.dart';
import '../../core/utils/text_utils.dart';
import '../../data/models/document.dart';
import '../../data/models/user_version.dart';
import '../../data/models/volume_chapter.dart';
import '../../data/services/ai_service.dart';
import '../../providers/document_provider.dart';
import '../../providers/library_provider.dart';
import '../editor/ai_support.dart';

class DocumentEditorPage extends StatefulWidget {
  const DocumentEditorPage({super.key});

  @override
  State<DocumentEditorPage> createState() => _DocumentEditorPageState();
}

class _DocumentEditorPageState extends State<DocumentEditorPage> {
  final _contentCtrl = TextEditingController();
  final _titleCtrl = TextEditingController();

  // 预览同步滚动
  final _editorScroll = ScrollController();
  final _mdKey = GlobalKey<MarkdownWidgetState>();
  bool _syncScroll = true;
  bool _syncingScroll = false;

  static const _ai = AiService();
  bool _aiBusy = false;

  // 独立监听，避免按键触发整页重建
  final _wordCountVN = ValueNotifier<int>(0);
  final _saveVN = ValueNotifier<String>('');
  final _previewVN = ValueNotifier<String>('');

  Document? _doc;
  List<Volume> _volumes = [];
  List<Chapter> _chapters = [];
  int? _currentChapterId;

  bool _preview = false;
  bool _focus = false;
  bool _dirty = false;
  bool _hydrated = false;

  Timer? _autosaveTimer;
  Timer? _previewDebounce;

  /// 手机端目录抽屉（章节结构）。
  final _scaffoldKey = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    _editorScroll.addListener(_syncPreviewFromEditor);
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _previewDebounce?.cancel();
    _editorScroll.removeListener(_syncPreviewFromEditor);
    _editorScroll.dispose();
    _contentCtrl.dispose();
    _titleCtrl.dispose();
    _wordCountVN.dispose();
    _saveVN.dispose();
    _previewVN.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_hydrated) {
      _hydrated = true;
      _hydrate();
    }
  }

  void _hydrate() {
    final provider = context.read<DocumentProvider>();
    final doc = provider.current;
    if (doc == null) return;
    _doc = doc;
    _titleCtrl.text = doc.title;
    _currentChapterId = provider.currentChapterId;
    _contentCtrl.text = provider.currentContent;
    _wordCountVN.value = TextUtils.countWords(_contentCtrl.text);
    _previewVN.value = _contentCtrl.text;
    _loadStructure();
  }

  Future<void> _loadStructure() async {
    final doc = _doc;
    if (doc == null || !doc.isChaptered) return;
    final provider = context.read<DocumentProvider>();
    await provider.reloadStructure();
    if (!mounted) return;
    setState(() {
      _volumes = provider.volumes;
      _chapters = provider.chapters;
      _currentChapterId ??=
          _chapters.isNotEmpty ? _chapters.first.id : null;
    });
  }

  // 按键：只更新独立监听 + 防抖保存，不重建整页
  void _onChanged(String text) {
    _wordCountVN.value = TextUtils.countWords(text);
    _saveVN.value = '编辑中…';
    _dirty = true;
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 1200), _doSave);
    _previewDebounce?.cancel();
    _previewDebounce = Timer(const Duration(milliseconds: 400), () {
      _previewVN.value = text;
    });
  }

  Future<void> _doSave() async {
    // 输入法组字中（拼音未上屏）不落库：此时 text 里混着未确认的拼音，
    // 落库会把拼音写进正文（吞字/脏数据）。顺延到组字结束后再存。
    if (_contentCtrl.value.composing.isValid) {
      _autosaveTimer?.cancel();
      _autosaveTimer = Timer(const Duration(milliseconds: 400), _doSave);
      return;
    }
    final provider = context.read<DocumentProvider>();
    await provider.saveCurrent(_contentCtrl.text, auto: true);
    if (!mounted) return;
    _dirty = false;
    _saveVN.value = '已保存 ${DateUtils2.format(DateTime.now())}';
  }

  Chapter? get _chapter {
    if (_currentChapterId == null) return null;
    try {
      return _chapters.firstWhere((c) => c.id == _currentChapterId);
    } catch (_) {
      return null;
    }
  }

  Future<bool> _leaveConfirm() async {
    if (!_dirty) return true;
    final r = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('保存修改'),
        content: const Text('检测到尚未保存的修改，是否保存后离开？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          OutlinedButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('不保存')),
          FilledButton(
              onPressed: () async {
                await _doSave();
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: const Text('保存')),
        ],
      ),
    );
    if (r == false) return false;
    if (_dirty) await _doSave();
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final provider = context.read<DocumentProvider>();
    final doc = _doc ?? provider.current;
    if (doc == null) {
      return const Center(child: Text('未打开任何文稿'));
    }

    final isPhone = AppLayout.isPhone(context);

    final body = Column(
      children: [
        if (_focus) _focusBar(context, doc) else _topBar(context, provider, doc),
        const Divider(height: 1),
        Expanded(
          child: Row(
            children: [
              // 手机端目录改抽屉，正文占满宽度。
              if (doc.isChaptered && !_focus && !isPhone)
                _structurePanel(context, provider, doc),
              Expanded(
                child: _preview
                    ? (isPhone
                        // 手机屏幕窄，预览与编辑二选一，避免两栏都被压扁。
                        ? _previewPane()
                        : Row(
                            children: [
                              Expanded(child: _editor(provider, doc)),
                              const VerticalDivider(width: 1),
                              Expanded(child: _previewPane()),
                            ],
                          ))
                    : _editor(provider, doc),
              ),
            ],
          ),
        ),
      ],
    );

    if (!isPhone) return body;

    return Scaffold(
      key: _scaffoldKey,
      drawer: doc.isChaptered
          ? Drawer(
              child: SafeArea(
                child: _structurePanel(context, provider, doc, width: 300),
              ),
            )
          : null,
      body: body,
    );
  }

  // ---------------- 顶部栏 ----------------
  Widget _topBar(
      BuildContext context, DocumentProvider provider, Document doc) {
    final scheme = Theme.of(context).colorScheme;
    // 手机上按钮太多会挤爆标题，收进「更多」菜单。
    if (AppLayout.isPhone(context)) {
      return _phoneTopBar(context, provider, doc);
    }
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          IconButton(
            tooltip: '返回',
            icon: const Icon(Icons.arrow_back),
            onPressed: () async {
              if (await _leaveConfirm()) {
                provider.closeDocument();
                if (context.mounted) context.go('/documents');
              }
            },
          ),
          const SizedBox(width: 4),
          Flexible(
            child: TextField(
              controller: _titleCtrl,
              style: TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface),
              decoration: const InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                hintText: '标题',
                isDense: true,
              ),
              onSubmitted: (v) => _saveTitle(v),
              onEditingComplete: () => _saveTitle(_titleCtrl.text),
            ),
          ),
          const SizedBox(width: 8),
          ValueListenableBuilder<int>(
            valueListenable: _wordCountVN,
            builder: (_, wc, __) => Text(
              doc.isChaptered
                  ? '${_chapter?.title ?? ''} · $wc 字'
                  : '$wc 字',
              style:
                  TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant),
            ),
          ),
          const SizedBox(width: 12),
          ValueListenableBuilder<String>(
            valueListenable: _saveVN,
            builder: (_, s, __) => s.isEmpty
                ? const SizedBox.shrink()
                : Text(s,
                    style: TextStyle(
                        fontSize: 12,
                        color:
                            scheme.onSurfaceVariant.withValues(alpha: 0.7))),
          ),
          const Spacer(),
          _aiMenu(context),
          IconButton(
            tooltip: '版本历史',
            icon: const Icon(Icons.history),
            onPressed: () => _showVersions(provider),
          ),
          IconButton(
            tooltip: _preview ? '关闭预览' : 'Markdown 预览',
            icon: Icon(_preview ? Icons.visibility : Icons.visibility_outlined),
            onPressed: () => setState(() => _preview = !_preview),
          ),
          if (_preview)
            IconButton(
              tooltip: _syncScroll ? '同步滚动：开' : '同步滚动：关',
              icon: Icon(
                  _syncScroll ? Icons.sync : Icons.sync_disabled,
                  color: _syncScroll ? Theme.of(context).colorScheme.primary : null),
              onPressed: () => setState(() => _syncScroll = !_syncScroll),
            ),
          IconButton(
            tooltip: '专注模式',
            icon: const Icon(Icons.fullscreen),
            onPressed: () => setState(() => _focus = true),
          ),
          FilledButton.icon(
            onPressed: () async {
              await provider.saveCurrent(_contentCtrl.text);
              await provider.createSnapshot('手动保存');
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已保存并生成版本快照')),
                );
              }
            },
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('保存'),
          ),
        ],
      ),
    );
  }

  /// 手机端顶部栏：返回 + 标题 + 预览 + 更多 + 保存。
  Widget _phoneTopBar(
      BuildContext context, DocumentProvider provider, Document doc) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 56,
      padding: const EdgeInsets.only(left: 2, right: 2),
      child: Row(
        children: [
          if (doc.isChaptered && !_preview)
            IconButton(
              tooltip: '目录',
              icon: const Icon(Icons.menu),
              onPressed: () => _scaffoldKey.currentState?.openDrawer(),
            ),
          IconButton(
            tooltip: '返回',
            icon: const Icon(Icons.arrow_back),
            onPressed: () async {
              if (await _leaveConfirm()) {
                provider.closeDocument();
                if (context.mounted) context.go('/documents');
              }
            },
          ),
          Expanded(
            child: TextField(
              controller: _titleCtrl,
              style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface),
              decoration: const InputDecoration(
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                hintText: '标题',
                isDense: true,
              ),
              onSubmitted: (v) => _saveTitle(v),
              onEditingComplete: () => _saveTitle(_titleCtrl.text),
            ),
          ),
          IconButton(
            tooltip: _preview ? '关闭预览' : 'Markdown 预览',
            icon:
                Icon(_preview ? Icons.visibility : Icons.visibility_outlined),
            onPressed: () => setState(() => _preview = !_preview),
          ),
          _phoneMoreMenu(provider),
          IconButton.filled(
            tooltip: '保存',
            icon: const Icon(Icons.save_outlined, size: 20),
            onPressed: () => _saveNow(provider),
          ),
        ],
      ),
    );
  }

  Widget _phoneMoreMenu(DocumentProvider provider) {
    return PopupMenuButton<String>(
      tooltip: '更多',
      icon: const Icon(Icons.more_vert),
      onSelected: (v) async {
        if (v == 'history') {
          await _showVersions(provider);
          return;
        }
        if (v == 'focus') {
          setState(() => _focus = true);
          return;
        }
        if (v == 'sync') {
          setState(() => _syncScroll = !_syncScroll);
          return;
        }
        if (v.startsWith('ai:')) {
          final key = v.substring(3);
          final action = aiActions.firstWhere((a) => a.key == key);
          await _runAi(action);
        }
      },
      itemBuilder: (_) => [
        const PopupMenuItem(
          enabled: false,
          height: 34,
          child: Text('AI 写作助手',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ),
        ...aiActions.map((a) => PopupMenuItem(
              value: 'ai:${a.key}',
              height: 40,
              child: Row(children: [
                Icon(a.icon, size: 18),
                const SizedBox(width: 10),
                Text(a.label),
              ]),
            )),
        const PopupMenuDivider(),
        const PopupMenuItem(
          value: 'history',
          child: ListTile(
            leading: Icon(Icons.history, size: 20),
            title: Text('版本历史'),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        const PopupMenuItem(
          value: 'focus',
          child: ListTile(
            leading: Icon(Icons.fullscreen, size: 20),
            title: Text('专注模式'),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
        PopupMenuItem(
          value: 'sync',
          child: ListTile(
            leading: const Icon(Icons.sync, size: 20),
            title: Text(_syncScroll ? '关闭滚动同步' : '开启滚动同步'),
            dense: true,
            contentPadding: EdgeInsets.zero,
          ),
        ),
      ],
    );
  }

  Future<void> _saveNow(DocumentProvider provider) async {
    await provider.saveCurrent(_contentCtrl.text);
    await provider.createSnapshot('手动保存');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已保存并生成版本快照')),
    );
  }

  Future<void> _saveTitle(String v) async {
    final t = v.trim();
    if (t.isEmpty || _doc == null) return;
    final provider = context.read<DocumentProvider>();
    final updated = _doc!.copyWith(title: t);
    await provider.updateMeta(updated);
    if (mounted) setState(() => _doc = updated);
  }

  Widget _focusBar(BuildContext context, Document doc) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      child: Row(
        children: [
          Text(doc.title,
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface)),
          const Spacer(),
          ValueListenableBuilder<int>(
            valueListenable: _wordCountVN,
            builder: (_, wc, __) => Text('$wc 字',
                style:
                    TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
          ),
          const SizedBox(width: 12),
          IconButton(
            tooltip: '退出专注',
            icon: const Icon(Icons.fullscreen_exit),
            onPressed: () => setState(() => _focus = false),
          ),
        ],
      ),
    );
  }

  // ---------------- 正文编辑 ----------------
  Widget _editor(DocumentProvider provider, Document doc) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: AppLayout.isPhone(context) ? 16 : 40, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (doc.isChaptered)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    _chapter?.title ?? '',
                    style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface),
                  ),
                ),
              Expanded(
                child: RepaintBoundary(
                  key: const ValueKey('doc-editor-tf'),
                  child: TextField(
                    controller: _contentCtrl,
                    onChanged: _onChanged,
                    scrollController: _editorScroll,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    style: TextStyle(
                        fontSize: 16,
                        height: 1.9,
                        color: scheme.onSurface,
                        fontFamily: 'Microsoft YaHei'),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      hintText: '开始你的创作…\n\n支持 Markdown 语法，右侧可切换实时预览。',
                      isDense: true,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _previewPane() {
    return Container(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 820),
        child: ValueListenableBuilder<String>(
          valueListenable: _previewVN,
          builder: (_, value, __) {
            // MarkdownWidget 内部是 ListView，不能套 SingleChildScrollView，
            // 否则内层无限高 → 预览空白（与小说工作台同款问题，见项目记录 §16）。
            if (value.trim().isEmpty) {
              return Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: AppLayout.isPhone(context) ? 16 : 40,
                    vertical: 24),
                child: const Text('暂无内容',
                    style: TextStyle(color: Colors.grey)),
              );
            }
            // RepaintBoundary：隔离预览区重绘，避免 Windows resize 抖动（§20 Bug 6）。
            return RepaintBoundary(
              key: const ValueKey('doc-preview-md'),
              child: NotificationListener<ScrollNotification>(
                onNotification: _onPreviewScroll,
                child: MarkdownWidget(
                  key: _mdKey,
                  data: value,
                  padding: EdgeInsets.symmetric(
                      horizontal: AppLayout.isPhone(context) ? 16 : 40,
                      vertical: 24),
                  config: MarkdownConfig.defaultConfig,
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  // ---------------- 预览同步滚动 ----------------
  double _ratioOf(ScrollPosition pos) {
    final max = pos.maxScrollExtent;
    if (max <= 0) return 0;
    return (pos.pixels / max).clamp(0.0, 1.0);
  }

  void _syncPreviewFromEditor() {
    if (!_preview || !_syncScroll || _syncingScroll) return;
    final mdState = _mdKey.currentState;
    if (mdState == null || !_editorScroll.hasClients) return;
    if (!mdState.controller.hasClients) return;
    final previewPos = mdState.controller.position;
    final target =
        _ratioOf(_editorScroll.position) * previewPos.maxScrollExtent;
    if ((previewPos.pixels - target).abs() < 0.5) return;
    _syncingScroll = true;
    mdState.controller.jumpTo(target);
    _syncingScroll = false;
  }

  bool _onPreviewScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (!_preview || !_syncScroll || _syncingScroll) return false;
    if (!_editorScroll.hasClients) return false;
    final max = n.metrics.maxScrollExtent;
    if (max <= 0) return false;
    final target = (n.metrics.pixels / max).clamp(0.0, 1.0) *
        _editorScroll.position.maxScrollExtent;
    if ((_editorScroll.offset - target).abs() < 0.5) return false;
    _syncingScroll = true;
    _editorScroll.jumpTo(target);
    _syncingScroll = false;
    return false;
  }

  // ---------------- 章节结构面板 ----------------
  Widget _structurePanel(
      BuildContext context, DocumentProvider provider, Document doc,
      {double width = 240}) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: width > 240
            ? null
            : Border(right: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 8, 8),
            child: Row(
              children: [
                Text('目录',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant)),
                const Spacer(),
                IconButton(
                  tooltip: '新增卷',
                  iconSize: 18,
                  icon: const Icon(Icons.create_new_folder_outlined),
                  onPressed: () async {
                    await provider.addVolume();
                    await _refreshStructure();
                  },
                ),
                IconButton(
                  tooltip: '新增章节',
                  iconSize: 18,
                  icon: const Icon(Icons.note_add_outlined),
                  onPressed: () async {
                    await provider.saveCurrent(_contentCtrl.text, auto: true);
                    await provider.addChapter();
                    await _refreshStructure();
                  },
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 6),
              children: _buildChapterTree(context, provider),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _refreshStructure() async {
    final provider = context.read<DocumentProvider>();
    await provider.reloadStructure();
    if (!mounted) return;
    setState(() {
      _volumes = provider.volumes;
      _chapters = provider.chapters;
      _currentChapterId = provider.currentChapterId;
    });
  }

  List<Widget> _buildChapterTree(
      BuildContext context, DocumentProvider provider) {
    final scheme = Theme.of(context).colorScheme;
    final widgets = <Widget>[];
    final ungrouped =
        _chapters.where((c) => c.volumeId == null).toList();

    Widget chapterTile(Chapter c, {double indent = 0}) {
      final selected = c.id == _currentChapterId;
      return Padding(
        padding: EdgeInsets.only(left: 8 + indent, right: 8, top: 2, bottom: 2),
        child: Material(
          color: selected
              ? scheme.primary.withValues(alpha: 0.12)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () async {
              if (c.id == _currentChapterId) return;
              await provider.saveCurrent(_contentCtrl.text, auto: true);
              provider.selectChapter(c.id!);
              if (!mounted) return;
              setState(() {
                _currentChapterId = c.id;
                _contentCtrl.text = provider.currentContent;
                _wordCountVN.value = TextUtils.countWords(_contentCtrl.text);
                _previewVN.value = _contentCtrl.text;
              });
              // 手机端从抽屉选择章节后自动收起。
              _scaffoldKey.currentState?.closeDrawer();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      c.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13.5,
                        color: selected ? scheme.primary : scheme.onSurface,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400,
                      ),
                    ),
                  ),
                  Text('${c.wordCount}',
                      style: TextStyle(
                          fontSize: 11, color: scheme.onSurfaceVariant)),
                ],
              ),
            ),
          ),
        ),
      );
    }

    for (final v in _volumes) {
      widgets.add(Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 4),
        child: Row(
          children: [
            Icon(Icons.folder_outlined,
                size: 15, color: scheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Expanded(
              child: Text(v.title,
                  style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant)),
            ),
          ],
        ),
      ));
      for (final c in _chapters.where((e) => e.volumeId == v.id)) {
        widgets.add(chapterTile(c, indent: 8));
      }
    }
    for (final c in ungrouped) {
      widgets.add(chapterTile(c));
    }
    return widgets;
  }

  // ---------------- AI 写作助手 ----------------
  Widget _aiMenu(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<AiAction>(
      tooltip: 'AI 写作助手',
      enabled: !_aiBusy,
      icon: _aiBusy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : Icon(Icons.auto_awesome, color: scheme.primary),
      onSelected: _runAi,
      itemBuilder: (context) => [
        const PopupMenuItem(
          enabled: false,
          height: 34,
          child: Text('AI 写作助手',
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600)),
        ),
        const PopupMenuDivider(),
        ...aiActions.map((a) => PopupMenuItem(
              value: a,
              height: 40,
              child: Row(children: [
                Icon(a.icon, size: 18),
                const SizedBox(width: 10),
                Text(a.label),
              ]),
            )),
        const PopupMenuDivider(),
        const PopupMenuItem(
          enabled: false,
          height: 34,
          child: Text('选中文本可只处理选中部分',
              style: TextStyle(fontSize: 11)),
        ),
      ],
    );
  }

  Future<void> _runAi(AiAction action) async {
    final sel = _contentCtrl.selection;
    final hasSel = sel.isValid && !sel.isCollapsed;
    var text = hasSel ? sel.textInside(_contentCtrl.text) : _contentCtrl.text;

    String? extra;
    if (action.key == 'style') {
      extra = await pickAiStyle(context);
      if (extra == null || extra.trim().isEmpty) return;
    } else if (action.needsInput) {
      extra = await promptAiInput(context, action.label, action.hint);
      if (extra == null) return;
      if (text.trim().isEmpty) text = extra;
    }
    if (text.trim().isEmpty) {
      _toast('请先输入内容或选中一段文本');
      return;
    }

    setState(() => _aiBusy = true);
    // §20 功能 5A：把本书设定（人物 / 世界观 / 大纲）注入 AI 提示词，
    // 让通用文稿编辑器里的 AI 写作也能读到与小说工作台一致的设定。
    final bookCtx = _buildBookContext();
    final stream = _ai.stream(
      action: action.key,
      text: text,
      style: action.key == 'style' ? extra : null,
      instruction: action.key == 'style' ? null : extra,
      context: bookCtx.isEmpty ? null : bookCtx,
    );
    if (!mounted) {
      setState(() => _aiBusy = false);
      return;
    }
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AiStreamDialog(
        title: action.label,
        stream: stream,
        onApply: _applyAi,
      ),
    );
    if (mounted) setState(() => _aiBusy = false);
  }

  /// 构建本书设定上下文（人物 / 世界观 / 大纲），供 AI 注入。
  String _buildBookContext() {
    final doc = _doc ?? context.read<DocumentProvider>().current;
    final id = doc?.id;
    if (id == null) return '';
    final lp = context.read<LibraryProvider>();
    return BookContext.build(
      characters: lp.forDocument(id, type: AppConstants.libCharacter),
      worlds: lp.forDocument(id, type: AppConstants.libWorld),
      outlines: lp.forDocument(id, type: AppConstants.libOutline),
      compact: true,
    );
  }

  /// 风格改写：预设 + 自定义
  void _applyAi(String result) {
    final text = _contentCtrl.text;
    final sel = _contentCtrl.selection;
    if (sel.isValid && !sel.isCollapsed) {
      _contentCtrl.value = TextEditingValue(
        text: text.replaceRange(sel.start, sel.end, result),
        selection: TextSelection.collapsed(offset: sel.start + result.length),
      );
    } else {
      final offset = sel.isValid ? sel.end : text.length;
      final prefix = (offset > 0 && !text.endsWith('\n')) ? '\n' : '';
      _contentCtrl.value = TextEditingValue(
        text: text.replaceRange(offset, offset, '$prefix$result'),
        selection:
            TextSelection.collapsed(offset: offset + prefix.length + result.length),
      );
    }
    _onChanged(_contentCtrl.text);
    setState(() {});
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------------- 版本历史 ----------------
  Future<void> _showVersions(DocumentProvider provider) async {
    final doc = _doc ?? provider.current;
    if (doc == null) return;
    final list = await provider.versions(
        chapterId: doc.isChaptered ? _currentChapterId : null);
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('版本历史'),
        content: SizedBox(
          width: AppLayout.dialogWidth(ctx, 460),
          height: AppLayout.dialogHeight(ctx, 420),
          child: list.isEmpty
              ? const Center(child: Text('暂无版本记录'))
              : ListView.separated(
                  itemCount: list.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (context, i) {
                    final DocumentVersion v = list[i];
                    final t = DateUtils2.parse(v.createdAt);
                    return ListTile(
                      dense: true,
                      leading: const Icon(Icons.history_toggle_off, size: 20),
                      title: Text(t == null ? '' : DateUtils2.format(t),
                          style: const TextStyle(fontSize: 13.5)),
                      subtitle: Text('${v.reason} · ${v.wordCount} 字',
                          style: const TextStyle(fontSize: 12)),
                      trailing: TextButton(
                        onPressed: () {
                          _contentCtrl.text = v.content;
                          _wordCountVN.value =
                              TextUtils.countWords(v.content);
                          _previewVN.value = v.content;
                          _dirty = true;
                          _saveVN.value = '已恢复待保存';
                          Navigator.pop(ctx);
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('已恢复到所选版本，保存后生效')),
                          );
                        },
                        child: const Text('恢复'),
                      ),
                    );
                  },
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        ],
      ),
    );
  }
}

/// AI 写作功能项
