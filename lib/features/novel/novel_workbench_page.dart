import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:markdown_widget/markdown_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../core/constants/app_constants.dart';
import '../../core/utils/book_context.dart';
import '../../core/utils/chapter_number.dart';
import '../../core/utils/export_utils.dart';
import '../../core/utils/diff_utils.dart';
import '../../core/utils/find_replace_utils.dart';
import '../../core/utils/format_utils.dart';
import '../../core/utils/text_utils.dart';
import '../../core/utils/tts_service.dart';
import '../../core/utils/typo_checker.dart';
import '../../data/models/document.dart';
import '../../data/models/library_entry.dart';
import '../../data/models/user_version.dart';
import '../../data/models/volume_chapter.dart';
import '../../data/services/ai_conversation_store.dart';
import '../../data/services/ai_service.dart';
import '../../providers/document_provider.dart';
import '../../providers/library_provider.dart';
import '../ai/ai_assistant_overlay.dart';
import '../editor/ai_support.dart';
import '../../core/responsive/app_layout.dart';

/// 小说写作工作台：章节栏 + 编辑器（自动编号 + 章节名输入框）
class NovelWorkbenchPage extends StatefulWidget {
  final int documentId;
  const NovelWorkbenchPage({super.key, required this.documentId});

  @override
  State<NovelWorkbenchPage> createState() => _NovelWorkbenchPageState();
}

class _NovelWorkbenchPageState extends State<NovelWorkbenchPage> {
  static const _ai = AiService();

  final _scaffoldKey = GlobalKey<ScaffoldState>();

  Document? _doc;
  bool _loaded = false;
  bool _failed = false;

  final _contentCtrl = TextEditingController();
  final _chapterTitleCtrl = TextEditingController();
  final _chapterTitleFocus = FocusNode();
  final _editorFocus = FocusNode();
  final _editorKey = GlobalKey();

  final _wordCountVN = ValueNotifier<int>(0);
  final _saveVN = ValueNotifier<String>('');
  final _previewTick = ValueNotifier<int>(0);

  bool _focus = false;
  bool _reading = false;
  bool _dirty = false;
  bool _aiBusy = false;

  // TTS 朗读（§25）
  final _tts = TtsService();
  bool _speaking = false;

  // 阅读模式：编辑区 ↔ 预览区同步滚动（按比例映射）
  final _editorScroll = ScrollController();
  final _mdKey = GlobalKey<MarkdownWidgetState>();
  bool _syncScroll = true;
  bool _syncingScroll = false;

  // 每日目标：今日新增字数（按 天 持久化）
  int _todayWords = 0;
  int _wordBaseline = 0;

  // 番茄钟（功能 1A）
  static const _pomoMinutes = 25;
  int _pomoLeft = _pomoMinutes * 60;
  bool _pomoRunning = false;
  Timer? _pomoTimer;

  // 章节状态筛选（null = 全部）
  String? _statusFilter;

  // 章节标题搜索（§26-1）
  final _chapterQueryCtrl = TextEditingController();
  String _chapterQuery = '';

  // 编辑器字号 / 行高（§26-2），持久化
  static const _fontKey = 'wb_editor_font_size';
  static const _lineKey = 'wb_editor_line_height';
  double _fontSize = 16;
  double _lineHeight = 1.9;

  // TTS 语速（§26-4），-10..10
  int _ttsRate = 0;

  // 右侧常驻参考面板（大纲 / 资料库，可折叠）——仿作家助手
  bool _refPanel = false;
  int _refTab = 0;
  final _refTabScroll = ScrollController();
  static const _refTabs = [
    ('大纲', AppConstants.libOutline),
    ('人物', AppConstants.libCharacter),
    ('世界观', AppConstants.libWorld),
    ('灵感', AppConstants.libInspiration),
    ('时间线', AppConstants.libTimeline),
    ('伏笔', AppConstants.libClue),
  ];

  // 浮窗 AI 创作助手
  bool _aiFloat = false;

  Timer? _autosaveTimer;
  Timer? _titleTimer;

  @override
  void initState() {
    super.initState();
    _editorScroll.addListener(_syncPreviewFromEditor);
    // 失焦时自动提交章节名（点击别处/Tab 切走）
    _chapterTitleFocus.addListener(() {
      if (!_chapterTitleFocus.hasFocus) _flushTitle();
    });
    // Esc 取消重命名：恢复原标题并移走焦点。
    // 放在 onKeyEvent 而非 onEditingComplete：后者覆写会跳过默认
    // clearComposing()，导致输入法组合态残留（§14 踩过的坑）。
    _chapterTitleFocus.onKeyEvent = (node, event) {
      if (event is KeyDownEvent &&
          event.logicalKey == LogicalKeyboardKey.escape) {
        _chapterTitleCtrl.text =
            context.read<DocumentProvider>().currentChapter?.title ?? '';
        node.unfocus();
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    };
  }

  @override
  void dispose() {
    _autosaveTimer?.cancel();
    _titleTimer?.cancel();
    _pomoTimer?.cancel();
    _editorScroll.removeListener(_syncPreviewFromEditor);
    _editorScroll.dispose();
    _chapterTitleFocus.dispose();
    _editorFocus.dispose();
    _contentCtrl.dispose();
    _chapterTitleCtrl.dispose();
    _wordCountVN.dispose();
    _saveVN.dispose();
    _previewTick.dispose();
    _refTabScroll.dispose();
    _chapterQueryCtrl.dispose();
    _tts.stop();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_loaded) return;
    _loaded = true;
    // 书架点卡片时会先 await openDocument 再跳转（预加载），此时 p.current
    // 已经是本书 → 同步把正文填进控制器，首帧直接渲染出完整工作台，
    // 避免"先闪一张加载页再跳到编辑器"的页面替换卡顿感。
    final p = context.read<DocumentProvider>();
    final cur = p.current;
    if (cur != null && cur.id == widget.documentId) {
      _doc = cur;
      _wordBaseline = cur.wordCount;
      _hydrateFromProvider();
    }
    // 构建期直接 loadAll 会同步 notifyListeners → "setState during build" 红屏。
    // 等首帧渲染完成后再加载。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _bootstrap();
    });
  }

  Future<void> _bootstrap() async {
    try {
      final p = context.read<DocumentProvider>();
      final lp = context.read<LibraryProvider>();
      // 已预打开本书时不再重读，省掉一次首屏等待，进一步减少加载闪烁。
      if (p.current?.id != widget.documentId) {
        await p.loadAll();
        if (!mounted) return;
        final doc = p.documents
            .where((d) => d.id == widget.documentId)
            .cast<Document?>()
            .firstWhere((d) => d != null, orElse: () => null);
        if (doc == null) {
          setState(() => _failed = true);
          return;
        }
        await p.openDocument(doc);
        if (!mounted) return;
      }
      await lp.loadAll();
      if (!mounted) return;
      final doc = p.current;
      if (doc == null) {
        setState(() => _failed = true);
        return;
      }
      // 支持 /novel/:id?chapter=<id> 深链（全文搜索跳转到指定章节）。
      // 工作台也可能被直接挂在没有 GoRouter 的树上（测试/复用），故容错。
      int? chapParam;
      String kwParam = '';
      int offParam = -1;
      try {
        final uri = GoRouterState.of(context).uri;
        chapParam = int.tryParse(uri.queryParameters['chapter'] ?? '');
        kwParam = uri.queryParameters['q'] ?? '';
        offParam = int.tryParse(uri.queryParameters['off'] ?? '') ?? -1;
      } catch (_) {
        chapParam = null;
      }
      if (chapParam != null && p.chapters.any((c) => c.id == chapParam)) {
        p.selectChapter(chapParam);
      }
      _doc = doc;
      _wordBaseline = doc.wordCount;
      await _loadGoalProgress();
      await _loadEditorPrefs();
      if (!mounted) return;
      setState(_hydrateFromProvider);
      // 搜索结果跳转：定位到关键词在本章中的位置（§26-6）
      if (kwParam.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _locateMatch(kwParam, offParam);
        });
      }
    } catch (_) {
      // 加载出错时落到失败页，绝不让转圈永远转下去
      if (mounted) setState(() => _failed = true);
    }
  }

  String _dateKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  String get _goalKey => 'daily_goal_${_doc?.id ?? 0}_${_dateKey(DateTime.now())}';

  Future<void> _loadGoalProgress() async {
    final sp = await SharedPreferences.getInstance();
    if (!mounted) return;
    _todayWords = sp.getInt(_goalKey) ?? 0;
  }

  /// 载入编辑器字号 / 行高偏好（§26-2）
  Future<void> _loadEditorPrefs() async {
    final sp = await SharedPreferences.getInstance();
    if (!mounted) return;
    final f = sp.getDouble(_fontKey);
    final h = sp.getDouble(_lineKey);
    if (f != null) _fontSize = f.clamp(12.0, 26.0);
    if (h != null) _lineHeight = h.clamp(1.4, 3.0);
  }

  // ---------------- 搜索定位（§26-6） ----------------
  /// 把编辑器滚动到 [query] 在当前正文中的位置，并选中该处。
  ///
  /// 用 TextPainter 复算换行后光标的像素位置（与编辑器同宽、同字号），
  /// 比"按行数估算"准得多；宽度取编辑器外层容器实测宽度。
  void _locateMatch(String query, int fromOffset) {
    final text = _contentCtrl.text;
    final lower = text.toLowerCase();
    final key = query.toLowerCase();
    if (key.isEmpty || lower.isEmpty) return;
    var start = fromOffset >= 0 && fromOffset <= text.length ? fromOffset : -1;
    var idx = start >= 0 ? lower.indexOf(key, start) : -1;
    if (idx < 0) idx = lower.indexOf(key);
    if (idx < 0) {
      _toast('本章未找到「$query」');
      return;
    }

    final sel = TextSelection(baseOffset: idx, extentOffset: idx + key.length);
    _contentCtrl.selection = sel;
    FocusScope.of(context).requestFocus(_editorFocus);

    // 编辑器可用宽度：外层 Container 宽 - 左右 padding(40*2)，并封顶 860。
    var boxW = MediaQuery.sizeOf(context).width;
    final rb = _editorKey.currentContext?.findRenderObject();
    if (rb is RenderBox && rb.hasSize) boxW = rb.size.width;
    final contentW = (boxW < 860 ? boxW : 860.0) - 80;
    if (contentW <= 0) return;

    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
            fontSize: _fontSize,
            height: _lineHeight,
            fontFamily: 'Microsoft YaHei'),
      ),
      textDirection: TextDirection.ltr,
      maxLines: null,
    )..layout(maxWidth: contentW);

    final caret = tp
        .getOffsetForCaret(TextPosition(offset: idx), Rect.zero)
        .dy;
    if (!_editorScroll.hasClients) return;
    final target =
        (caret - 60).clamp(0.0, _editorScroll.position.maxScrollExtent);
    _editorScroll.animateTo(target,
        duration: const Duration(milliseconds: 220), curve: Curves.easeOut);
    _toast('已定位到「$query」');
  }

  void _hydrateFromProvider() {
    final p = context.read<DocumentProvider>();
    _contentCtrl.text = p.currentContent;
    _chapterTitleCtrl.text = p.currentChapter?.title ?? '';
    _wordCountVN.value = TextUtils.countWords(_contentCtrl.text);
    _dirty = false;
    _saveVN.value = '';
  }

  // ---------------- 保存 ----------------
  void _onContentChanged(String text) {
    _wordCountVN.value = TextUtils.countWords(text);
    _saveVN.value = '编辑中…';
    _dirty = true;
    _previewTick.value++;
    _autosaveTimer?.cancel();
    _autosaveTimer = Timer(const Duration(milliseconds: 1200), _doSave);
  }

  Future<void> _doSave() async {
    if (!mounted) return;
    // 输入法组字中（拼音未上屏）不落库：此时 text 里混着未确认的拼音，
    // 落库会把拼音写进正文（吞字/脏数据）。顺延到组字结束后再存。
    if (_contentCtrl.value.composing.isValid) {
      _autosaveTimer?.cancel();
      _autosaveTimer = Timer(const Duration(milliseconds: 400), _doSave);
      return;
    }
    final p = context.read<DocumentProvider>();
    await p.saveCurrent(_contentCtrl.text, auto: true);
    if (!mounted) return;
    _dirty = false;
    _saveVN.value = '已保存 ${DateUtils2.format(DateTime.now())}';
    await _trackDailyGoal(p);
  }

  /// 统计今日新增字数，达成每日目标时提示一次
  Future<void> _trackDailyGoal(DocumentProvider p) async {
    final doc = _doc;
    if (doc == null || doc.dailyGoal <= 0) return;
    final total = p.current?.wordCount ?? 0;
    final delta = total - _wordBaseline;
    if (delta == 0) return;
    _wordBaseline = total;
    _todayWords = (_todayWords + delta).clamp(0, 0x7fffffff);
    // 状态栏显示今日进度，改完要刷新
    if (mounted) setState(() {});

    final sp = await SharedPreferences.getInstance();
    await sp.setInt(_goalKey, _todayWords);
    if (_todayWords < doc.dailyGoal) return;

    final notifiedKey = 'daily_goal_done_${doc.id}_${_dateKey(DateTime.now())}';
    if (sp.getString(notifiedKey) != null) return;
    await sp.setString(notifiedKey, '1');
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text('已达成今日目标 ${doc.dailyGoal} 字（今日新增 $_todayWords 字）'),
    ));
  }

  void _onTitleChanged(String value) {
    _titleTimer?.cancel();
    _titleTimer = Timer(const Duration(milliseconds: 600), _renameCurrent);
  }

  /// 立即提交章节名（切换章节 / 返回书架前调用，避免丢字）
  // ---------------- 番茄钟（功能 1A） ----------------
  void _pomoTick() {
    if (!_pomoRunning) return;
    setState(() {
      if (_pomoLeft > 0) {
        _pomoLeft--;
      } else {
        _pomoRunning = false;
        _pomoTimer?.cancel();
        _toast('🍅 番茄钟结束！休息一下吧');
      }
    });
  }

  void _togglePomo() {
    setState(() {
      _pomoRunning = !_pomoRunning;
      if (_pomoRunning) {
        _pomoTimer = Timer.periodic(
            const Duration(seconds: 1), (_) => _pomoTick());
      } else {
        _pomoTimer?.cancel();
      }
    });
  }

  void _resetPomo() {
    _pomoTimer?.cancel();
    setState(() {
      _pomoRunning = false;
      _pomoLeft = _pomoMinutes * 60;
    });
  }

  String get _pomoLabel {
    final m = (_pomoLeft ~/ 60).toString().padLeft(2, '0');
    final s = (_pomoLeft % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  Future<void> _flushTitle() async {
    _titleTimer?.cancel();
    _titleTimer = null;
    await _renameCurrent();
  }

  Future<void> _renameCurrent() async {
    if (!mounted) return;
    // 输入法组合中（拼音还没上屏）保存会把半截拼音写进章节名，等组合结束再存
    if (_chapterTitleCtrl.value.composing.isValid) {
      _titleTimer?.cancel();
      _titleTimer = Timer(const Duration(milliseconds: 400), _renameCurrent);
      return;
    }
    final p = context.read<DocumentProvider>();
    final ch = p.currentChapter;
    final t = _chapterTitleCtrl.text.trim();
    if (ch == null || t.isEmpty || t == ch.title) return;
    // 重名检测：同书内不允许两个章节同名（去重后才允许改）
    final dup = p.chapters
        .any((c) => c.id != ch.id && c.title.trim() == t);
    if (dup) {
      _saveVN.value = '已有同名章节';
      return;
    }
    await p.renameChapter(ch, t);
    if (mounted) setState(() {});
  }

  Future<void> _switchChapter(int chapterId) async {
    if (!mounted) return;
    final p = context.read<DocumentProvider>();
    if (p.currentChapterId == chapterId) return;
    await _flushTitle();
    if (!mounted) return;
    if (_dirty) {
      await _doSave();
      if (!mounted) return;
      await p.createSnapshot('自动：切换章节');
    }
    if (!mounted) return;
    p.selectChapter(chapterId);
    if (!mounted) return;
    setState(_hydrateFromProvider);
    // 手机端从章节抽屉切换后自动收起。
    _scaffoldKey.currentState?.closeDrawer();
  }

  // ---------------- 章节编号 ----------------
  int _chapterIndex(Chapter ch) {
    final p = context.read<DocumentProvider>();
    final idx = p.chapters.indexWhere((c) => c.id == ch.id);
    return idx < 0 ? 0 : idx + 1;
  }

  String get _currentNumberLabel {
    final p = context.read<DocumentProvider>();
    final ch = p.currentChapter;
    if (ch == null) return '';
    return ChapterNumber.label(_chapterIndex(ch));
  }

  @override
  Widget build(BuildContext context) {
    final p = context.watch<DocumentProvider>();
    final doc = _doc ?? p.current;
    final isPhone = AppLayout.isPhone(context);

    if (_failed) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('找不到这本小说'),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => context.go('/documents'),
                child: const Text('返回书架'),
              ),
            ],
          ),
        ),
      );
    }
    if (doc == null) {
      return _skeleton(context);
    }

    // §26-3：全局快捷键（Ctrl+S 保存 / Ctrl+F 查找替换 / Ctrl+Enter 智能续写）。
    // Shortcuts/Actions 比 DefaultTextEditingShortcuts 更靠近焦点，
    // 因此在输入框里也能拦到，实测不吞键盘输入（见 workbench_shortcut_test）。
    return Actions(
      actions: <Type, Action<Intent>>{
        _SaveIntent: CallbackAction<_SaveIntent>(
          onInvoke: (_) {
            unawaited(_doSave());
            return null;
          },
        ),
        _FindIntent: CallbackAction<_FindIntent>(
          onInvoke: (_) {
            _showFindReplace(p);
            return null;
          },
        ),
        _ContinueIntent: CallbackAction<_ContinueIntent>(
          onInvoke: (_) {
            unawaited(_runAi(
                aiActions.firstWhere((a) => a.key == 'continue')));
            return null;
          },
        ),
      },
      child: Shortcuts(
        shortcuts: const <ShortcutActivator, Intent>{
          SingleActivator(LogicalKeyboardKey.keyS, control: true):
              _SaveIntent(),
          SingleActivator(LogicalKeyboardKey.keyF, control: true):
              _FindIntent(),
          SingleActivator(LogicalKeyboardKey.enter, control: true):
              _ContinueIntent(),
        },
        child: Scaffold(
          key: _scaffoldKey,
          // 手机端：章节目录改抽屉，设定抽屉仍走 endDrawer。
          drawer: isPhone
              ? Drawer(
                  child: SafeArea(
                    child: _chapterPanel(context, doc, p, width: 300),
                  ),
                )
              : null,
          endDrawer: _settingsDrawer(context, doc),
          body: Stack(
        children: [
          Column(
            children: [
              if (_focus)
                _focusBar(context, doc, p)
              else
                _topBar(context, doc, p),
              const Divider(height: 1),
              Expanded(
                child: Row(
                  children: [
                    if (!_focus && !isPhone) _chapterPanel(context, doc, p),
                    Expanded(
                      child: isPhone
                          // 手机端编辑与预览二选一，避免两栏被压扁。
                          ? (_reading ? _previewPane() : _editor(p, doc))
                          : Row(
                              children: [
                                Expanded(child: _editor(p, doc)),
                                if (_reading) ...[
                                  const VerticalDivider(width: 1),
                                  Expanded(child: _previewPane()),
                                ],
                              ],
                            ),
                    ),
                    if (_refPanel && !_focus && !isPhone) ...[
                      const VerticalDivider(width: 1),
                      _refPanelWidget(context, doc),
                    ],
                  ],
                ),
              ),
              // §26：字数/保存状态/今日进度移入底部状态栏
              if (!_focus) ...[
                const Divider(height: 1),
                _statusBar(context, doc, p),
              ],
            ],
          ),
          if (_aiFloat)
            Positioned.fill(
              child: FloatingAiAssistant(
                onClose: () => setState(() => _aiFloat = false),
              ),
            ),
          // 手机端参考面板：右侧浮层（页面内 Stack，保证内部 setState 生效）。
          if (isPhone && _refPanel) ...[
            Positioned.fill(
              child: GestureDetector(
                onTap: () => setState(() => _refPanel = false),
                child: Container(color: Colors.black.withValues(alpha: 0.25)),
              ),
            ),
            Positioned(
              top: 0,
              bottom: 0,
              right: 0,
              child: Material(
                elevation: 8,
                color: Theme.of(context).colorScheme.surface,
                child: SizedBox(
                  width: MediaQuery.sizeOf(context).width * 0.86,
                  child: SafeArea(
                    child: _refPanelWidget(context, doc,
                        width: MediaQuery.sizeOf(context).width * 0.86),
                  ),
                ),
              ),
            ),
          ],
          ],
        ),
      ),
    ),
    );
  }

  // ---------------- 加载骨架屏 ----------------
  /// 与工作台最终布局一致（顶栏 + 章节栏 + 编辑区）的骨架屏。
  /// 用它代替居中转圈：加载态和完成态结构一致，切换时几乎没有
  /// "换了一整页"的跳变感（用户反馈的"先出来一张页面再跳"）。
  Widget _skeleton(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isPhone = AppLayout.isPhone(context);
    final barColor = scheme.onSurface.withValues(alpha: 0.08);
    Widget bar(double w, double h) => Container(
          width: w,
          height: h,
          decoration: BoxDecoration(
            color: barColor,
            borderRadius: BorderRadius.circular(6),
          ),
        );
    Widget flexibleBar(double h) => Container(
          width: double.infinity,
          height: h,
          decoration: BoxDecoration(
            color: barColor,
            borderRadius: BorderRadius.circular(6),
          ),
        );    return Scaffold(
      body: Column(
        children: [
          Container(
            height: 58,
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                IconButton(
                  tooltip: '返回书架',
                  icon: const Icon(Icons.arrow_back),
                  onPressed: () => context.go('/documents'),
                ),
                const SizedBox(width: 12),
                if (isPhone)
                  Expanded(child: Align(alignment: Alignment.centerLeft, child: bar(130, 16)))
                else
                  bar(130, 16),
                const Spacer(),
                isPhone ? bar(80, 32) : bar(230, 32),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: Row(
              children: [
                if (!isPhone)
                  Container(
                    width: 264,
                    decoration: BoxDecoration(
                      color: scheme.surfaceContainerLow,
                      border: Border(
                          right: BorderSide(color: scheme.outlineVariant)),
                    ),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        bar(56, 12),
                        const SizedBox(height: 14),
                        bar(96, 22),
                        const SizedBox(height: 16),
                        bar(200, 6),
                        const SizedBox(height: 26),
                        bar(48, 13),
                        const SizedBox(height: 14),
                        bar(232, 34),
                      ],
                    ),
                  ),
                if (!isPhone) const VerticalDivider(width: 1),
                Expanded(
                  child: Container(
                    alignment: Alignment.topCenter,
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 860),
                      child: Padding(
                        padding: EdgeInsets.symmetric(
                            horizontal: isPhone ? 16 : 40, vertical: 24),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            bar(110, 20),
                            const SizedBox(height: 10),
                            bar(160, 15),
                            const SizedBox(height: 30),
                            ...List.generate(
                              3,
                              (i) => Padding(
                                padding: const EdgeInsets.only(bottom: 16),
                                child: isPhone
                                    ? flexibleBar(16)
                                    : bar(i.isEven ? 620 : 460, 16),
                              ),
                            ),
                          ],
                        ),
                      ),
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

  // ---------------- 底部状态栏（§26-9） ----------------
  /// 字数 / 保存状态 / 番茄钟 / 每日目标进度统一放在底部，
  /// 让顶栏只保留操作按钮。
  Widget _statusBar(BuildContext context, Document doc, DocumentProvider p) {
    final scheme = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant);
    final goal = doc.dailyGoal;
    if (AppLayout.isPhone(context)) {
      return Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        color: scheme.surfaceContainerLowest,
        child: Row(
          children: [
            ValueListenableBuilder<int>(
              valueListenable: _wordCountVN,
              builder: (_, wc, __) => Text('本章 $wc 字', style: muted),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: ValueListenableBuilder<String>(
                valueListenable: _saveVN,
                builder: (_, s, __) => Text(
                  s.isEmpty ? '未修改' : s,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: muted,
                ),
              ),
            ),
            if (_pomoRunning) ...[
              Icon(Icons.timer_outlined, size: 13, color: scheme.primary),
              const SizedBox(width: 4),
              Text(_pomoLabel,
                  style: muted.copyWith(color: scheme.primary)),
              const SizedBox(width: 8),
            ],
            if (goal > 0)
              Text('今日 $_todayWords/$goal', style: muted),
          ],
        ),
      );
    }
    return Container(
      height: 30,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      color: scheme.surfaceContainerLowest,
      child: Row(
        children: [
          ValueListenableBuilder<int>(
            valueListenable: _wordCountVN,
            builder: (_, wc, __) => Text('本章 $wc 字', style: muted),
          ),
          const SizedBox(width: 16),
          ValueListenableBuilder<String>(
            valueListenable: _saveVN,
            builder: (_, s, __) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                    s.isEmpty
                        ? Icons.edit_outlined
                        : s.startsWith('已保存')
                            ? Icons.check_circle_outline
                            : Icons.sync_problem_outlined,
                    size: 13,
                    color: scheme.onSurfaceVariant.withValues(alpha: 0.8)),
                const SizedBox(width: 4),
                Text(s.isEmpty ? '未修改' : s, style: muted),
              ],
            ),
          ),
          const Spacer(),
          if (_pomoRunning)
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.timer_outlined, size: 13, color: scheme.primary),
                  const SizedBox(width: 4),
                  Text('番茄钟 $_pomoLabel',
                      style: muted.copyWith(color: scheme.primary)),
                ],
              ),
            ),
          if (goal > 0) ...[
            Text('今日 $_todayWords / $goal 字', style: muted),
            const SizedBox(width: 8),
            SizedBox(
              width: 90,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(3),
                child: LinearProgressIndicator(
                  value: (_todayWords / goal).clamp(0.0, 1.0),
                  minHeight: 5,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ---------------- 顶部工具条 ----------------
  Widget _topBar(BuildContext context, Document doc, DocumentProvider p) {
    final scheme = Theme.of(context).colorScheme;
    if (AppLayout.isPhone(context)) {
      return _phoneTopBar(context, doc, p);
    }
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      // §25：顶栏图标变多（新增朗读），统一压缩图标按钮尺寸，
      // 避免窄窗口右侧 RenderFlex 溢出。
      child: IconButtonTheme(
        data: IconButtonThemeData(
          style: IconButton.styleFrom(
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 6),
            minimumSize: const Size(34, 34),
          ),
        ),
        child: Row(
        children: [
          IconButton(
            tooltip: '返回书架',
            icon: const Icon(Icons.arrow_back),
            onPressed: () async {
              final p = context.read<DocumentProvider>();
              await _flushTitle();
              if (_dirty) {
                await _doSave();
                if (mounted) await p.createSnapshot('自动：离开工作台');
              }
              if (context.mounted) context.go('/documents');
            },
          ),
          const SizedBox(width: 2),
          // 左侧信息整体占满剩余空间，右侧图标组才能紧贴右上角。
          // 不能只用 Spacer 把图标顶到右边：Spacer 会和下面两个 Flexible
          // 子项平分弹性空间，它们没用满的部分会留在行尾，导致右侧图标
          // 看起来"靠中间"（实测 1578 宽窗口右侧留白 403px）。
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    doc.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface),
                  ),
                ),
                const SizedBox(width: 14),
                // 自动编号（第一章）
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: scheme.primary.withValues(alpha: 0.10),
                    borderRadius: BorderRadius.circular(6),
                  ),
                  child: Text(
                    _currentNumberLabel,
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.primary),
                  ),
                ),
                const SizedBox(width: 8),
                // ★ 章节名输入框（第一章后面的标题输入）
                // 必须可收缩：固定 240px 会在窄窗口把顶栏撑出 RenderFlex 溢出。
                Flexible(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 240),
                    child: TextField(
                      controller: _chapterTitleCtrl,
                      focusNode: _chapterTitleFocus,
                      onChanged: _onTitleChanged,
                      // 不要覆写 onEditingComplete：覆写会跳过默认的
                      // clearComposing()，输入法组合态残留导致后续输入异常。
                      // Enter 提交时走 onSubmitted 立即落名。
                      // Esc 取消重命名：在 FocusNode.onKeyEvent 拦截（不碰
                      // onEditingComplete，保住默认 clearComposing 行为）。
                      onSubmitted: (_) => _flushTitle(),
                      style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w600,
                          color: scheme.onSurface),
                      decoration: const InputDecoration(
                        isDense: true,
                        border: InputBorder.none,
                        enabledBorder: InputBorder.none,
                        focusedBorder: InputBorder.none,
                        filled: false,
                        hintText: '输入章节名…',
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
              ],
            ),
          ),
          // 右侧操作区：低频操作（专注/版本/导出/设定）合并进"更多"弹出菜单，
          // 顶栏只留高频按钮，避免固定宽图标过多撑爆（RenderFlex overflow，
          // §20 Bug 7 连带）。测试强依赖"阅读模式"tooltip 与"保存"按钮，保留。
          // §26：字数与保存状态移到底部状态栏，朗读/同步滚动并入"更多"。
          IconButton(
            tooltip: _refPanel ? '收起参考面板' : '参考面板（大纲/资料库）',
            icon: Icon(
                _refPanel ? Icons.view_sidebar : Icons.view_sidebar_outlined,
                color: _refPanel ? scheme.primary : null),
            onPressed: () => setState(() => _refPanel = !_refPanel),
          ),
          IconButton(
            tooltip: _aiFloat ? '收起 AI 助手' : 'AI 助手（浮窗）',
            icon: Icon(_aiFloat ? Icons.smart_toy : Icons.smart_toy_outlined,
                color: _aiFloat ? scheme.primary : null),
            onPressed: _toggleAiFloat,
          ),
          _aiMenu(context),
          IconButton(
            tooltip: '阅读模式',
            icon: Icon(
                _reading ? Icons.menu_book : Icons.menu_book_outlined,
                color: _reading ? scheme.primary : null),
            onPressed: () => setState(() => _reading = !_reading),
          ),
          PopupMenuButton<String>(
            tooltip: '更多操作',
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              switch (v) {
                case 'focus':
                  setState(() => _focus = true);
                  break;
                case 'versions':
                  _showVersions(p);
                  break;
                case 'export':
                  _showExport(p);
                  break;
                case 'settings':
                  _scaffoldKey.currentState?.openEndDrawer();
                  break;
                case 'typo':
                  _showTypoCheck();
                  break;
                case 'find':
                  _showFindReplace(p);
                  break;
                case 'outline':
                  _showOutline(p);
                  break;
                case 'format':
                  _autoFormat();
                  break;
                case 'branch':
                  _showBranches(p);
                  break;
                case 'sync':
                  setState(() => _syncScroll = !_syncScroll);
                  break;
                case 'tts':
                  _toggleTts();
                  break;
                case 'ttsrate':
                  _pickTtsRate();
                  break;
                case 'font':
                  _showEditorDisplay();
                  break;
              }
            },
            itemBuilder: (_) => [
              const PopupMenuItem(
                  value: 'focus',
                  child: ListTile(
                      leading: Icon(Icons.fullscreen), title: Text('专注模式'))),
              const PopupMenuItem(
                  value: 'versions',
                  child: ListTile(
                      leading: Icon(Icons.history), title: Text('版本历史'))),
              const PopupMenuItem(
                  value: 'export',
                  child: ListTile(
                      leading: Icon(Icons.ios_share), title: Text('导出'))),
              const PopupMenuItem(
                  value: 'typo',
                  child: ListTile(
                      leading: Icon(Icons.spellcheck), title: Text('错别字检查'))),
              const PopupMenuItem(
                  value: 'find',
                  child: ListTile(
                      leading: Icon(Icons.find_replace), title: Text('查找替换'))),
              const PopupMenuItem(
                  value: 'outline',
                  child: ListTile(
                      leading: Icon(Icons.account_tree_outlined),
                      title: Text('大纲视图'))),
              const PopupMenuItem(
                  value: 'format',
                  child: ListTile(
                      leading: Icon(Icons.auto_fix_high), title: Text('自动排版'))),
              const PopupMenuItem(
                  value: 'branch',
                  child: ListTile(
                      leading: Icon(Icons.account_tree), title: Text('版本分支'))),
              const PopupMenuItem(
                  value: 'settings',
                  child: ListTile(
                      leading: Icon(Icons.tune), title: Text('本书设定'))),
              // §26：低频/状态类操作收进菜单，顶栏精简
              if (_reading)
                PopupMenuItem(
                    value: 'sync',
                    child: ListTile(
                        leading: Icon(_syncScroll
                            ? Icons.sync
                            : Icons.sync_disabled),
                        title: Text(
                            _syncScroll ? '同步滚动：开' : '同步滚动：关'))),
              if (_tts.supported)
                PopupMenuItem(
                    value: 'tts',
                    child: ListTile(
                        leading: Icon(_speaking
                            ? Icons.stop_circle
                            : Icons.record_voice_over),
                        title: Text(_speaking ? '停止朗读' : '朗读本章'))),
              if (_tts.supported)
                PopupMenuItem(
                    value: 'ttsrate',
                    child: ListTile(
                        leading: const Icon(Icons.speed),
                        title: Text('朗读语速：${_rateLabel(_ttsRate)}'))),
              const PopupMenuItem(
                  value: 'font',
                  child: ListTile(
                      leading: Icon(Icons.format_size),
                      title: Text('编辑器字号/行距'))),
            ],
          ),
          FilledButton.icon(
            onPressed: () async {
              await _flushTitle();
              await p.saveCurrent(_contentCtrl.text);
              await p.createSnapshot('手动保存');
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('已保存并生成版本快照')));
              }
            },
            icon: const Icon(Icons.save_outlined, size: 18),
            label: const Text('保存'),
          ),
        ],
        ),
      ),
    );
  }

  /// 手机端顶部栏：目录抽屉 + 返回 + 章节名 + 阅读模式 + 更多。
  Widget _phoneTopBar(
      BuildContext context, Document doc, DocumentProvider p) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 56,
      padding: const EdgeInsets.only(left: 2, right: 2),
      child: Row(
        children: [
          IconButton(
            tooltip: '章节目录',
            icon: const Icon(Icons.menu),
            onPressed: () => _scaffoldKey.currentState?.openDrawer(),
          ),
          IconButton(
            tooltip: '返回书架',
            icon: const Icon(Icons.arrow_back),
            onPressed: () async {
              await _flushTitle();
              if (_dirty) {
                await _doSave();
                if (mounted) await p.createSnapshot('自动：离开工作台');
              }
              if (context.mounted) context.go('/documents');
            },
          ),
          Expanded(
            child: TextField(
              controller: _chapterTitleCtrl,
              focusNode: _chapterTitleFocus,
              onChanged: _onTitleChanged,
              onSubmitted: (_) => _flushTitle(),
              style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                  color: scheme.onSurface),
              decoration: const InputDecoration(
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                hintText: '输入章节名…',
              ),
            ),
          ),
          IconButton(
            tooltip: '阅读模式',
            icon: Icon(_reading ? Icons.menu_book : Icons.menu_book_outlined,
                color: _reading ? scheme.primary : null),
            onPressed: () => setState(() => _reading = !_reading),
          ),
          PopupMenuButton<String>(
            tooltip: '更多操作',
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              switch (v) {
                case 'focus':
                  setState(() => _focus = true);
                  break;
                case 'ref':
                  setState(() => _refPanel = !_refPanel);
                  break;
                case 'ai':
                  _toggleAiFloat();
                  break;
                case 'versions':
                  _showVersions(p);
                  break;
                case 'export':
                  _showExport(p);
                  break;
                case 'settings':
                  _scaffoldKey.currentState?.openEndDrawer();
                  break;
                case 'typo':
                  _showTypoCheck();
                  break;
                case 'find':
                  _showFindReplace(p);
                  break;
                case 'outline':
                  _showOutline(p);
                  break;
                case 'format':
                  _autoFormat();
                  break;
                case 'branch':
                  _showBranches(p);
                  break;
                case 'sync':
                  setState(() => _syncScroll = !_syncScroll);
                  break;
                case 'tts':
                  _toggleTts();
                  break;
                case 'ttsrate':
                  _pickTtsRate();
                  break;
                case 'font':
                  _showEditorDisplay();
                  break;
              }
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'ref',
                child: ListTile(
                  leading: Icon(_refPanel
                      ? Icons.view_sidebar
                      : Icons.view_sidebar_outlined),
                  title: Text(_refPanel ? '收起参考面板' : '参考面板'),
                ),
              ),
              PopupMenuItem(
                value: 'ai',
                child: ListTile(
                  leading: Icon(
                      _aiFloat ? Icons.smart_toy : Icons.smart_toy_outlined),
                  title: Text(_aiFloat ? '收起 AI 助手' : 'AI 助手'),
                ),
              ),
              const PopupMenuItem(
                value: 'focus',
                child: ListTile(
                    leading: Icon(Icons.fullscreen), title: Text('专注模式')),
              ),
              const PopupMenuItem(
                value: 'versions',
                child: ListTile(
                    leading: Icon(Icons.history), title: Text('版本历史'))),
              const PopupMenuItem(
                value: 'find',
                child: ListTile(
                    leading: Icon(Icons.find_replace), title: Text('查找替换'))),
              const PopupMenuItem(
                value: 'outline',
                child: ListTile(
                    leading: Icon(Icons.account_tree_outlined),
                    title: Text('大纲视图'))),
              const PopupMenuItem(
                value: 'typo',
                child: ListTile(
                    leading: Icon(Icons.spellcheck), title: Text('错别字检查'))),
              const PopupMenuItem(
                value: 'format',
                child: ListTile(
                    leading: Icon(Icons.format_align_left),
                    title: Text('一键排版'))),
              const PopupMenuItem(
                value: 'branch',
                child: ListTile(
                    leading: Icon(Icons.call_split), title: Text('剧情分支'))),
              const PopupMenuItem(
                value: 'export',
                child: ListTile(
                    leading: Icon(Icons.ios_share), title: Text('导出'))),
              const PopupMenuItem(
                value: 'font',
                child: ListTile(
                    leading: Icon(Icons.text_fields), title: Text('编辑显示'))),
              const PopupMenuItem(
                value: 'settings',
                child: ListTile(
                    leading: Icon(Icons.tune), title: Text('作品设定'))),
              const PopupMenuItem(
                value: 'sync',
                child: ListTile(
                    leading: Icon(Icons.sync), title: Text('预览滚动同步'))),
              if (_tts.supported) ...[
                PopupMenuItem(
                  value: 'tts',
                  child: ListTile(
                      leading: Icon(_speaking
                          ? Icons.stop_circle
                          : Icons.volume_up_outlined),
                      title: Text(_speaking ? '停止朗读' : '朗读'))),
                PopupMenuItem(
                  value: 'ttsrate',
                  child: ListTile(
                      leading: const Icon(Icons.speed),
                      title: Text('朗读语速（${_rateLabel(_ttsRate)}）'))),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _focusBar(BuildContext context, Document doc, DocumentProvider p) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Text('${doc.title} · $_currentNumberLabel ${_chapterTitleCtrl.text}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontSize: 14,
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
          // 番茄钟（功能 1A）
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: _pomoRunning
                  ? scheme.primary.withValues(alpha: 0.12)
                  : scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.timer_outlined,
                    size: 16,
                    color:
                        _pomoRunning ? scheme.primary : scheme.onSurfaceVariant),
                const SizedBox(width: 4),
                Text(_pomoLabel,
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: _pomoRunning
                            ? scheme.primary
                            : scheme.onSurfaceVariant)),
                IconButton(
                  tooltip: _pomoRunning ? '暂停番茄钟' : '开始番茄钟',
                  icon: Icon(
                      _pomoRunning
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 18),
                  onPressed: _togglePomo,
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  tooltip: '重置番茄钟',
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  onPressed: _resetPomo,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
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

  // ---------------- 左侧章节栏 ----------------
  Widget _chapterPanel(BuildContext context, Document doc, DocumentProvider p,
      {double width = 264}) {
    final scheme = Theme.of(context).colorScheme;
    final total = doc.wordCount;
    final target = doc.targetWords;
    final pct = target > 0 ? (total / target).clamp(0.0, 1.0) : null;
    final grouped = p.volumes.length > 1;

    return Container(
      width: width,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: width > 264
            ? null
            : Border(right: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('全书进度',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant)),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text('$total',
                        style: TextStyle(
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                            color: scheme.primary)),
                    const SizedBox(width: 4),
                    Text(
                        target > 0 ? '/ $target 字' : '字',
                        style: TextStyle(
                            fontSize: 12, color: scheme.onSurfaceVariant)),
                    const Spacer(),
                    if (pct != null)
                      Text('${(pct * 100).toStringAsFixed(0)}%',
                          style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: scheme.primary)),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    // 未设目标时 pct 为 null → 不定进度条会永远滚动，
                    // 给 0 显示为静止空槽
                    value: pct ?? 0,
                    minHeight: 6,
                    backgroundColor:
                        scheme.primary.withValues(alpha: 0.12),
                  ),
                ),
                if (doc.dailyGoal > 0) ...[
                  const SizedBox(height: 8),
                  Text('每日目标 ${doc.dailyGoal} 字',
                      style: TextStyle(
                          fontSize: 11.5, color: scheme.onSurfaceVariant)),
                ],
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 10, 8, 6),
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
                    await _doSave();
                    await p.addVolume();
                    if (mounted) setState(() {});
                  },
                ),
                IconButton(
                  tooltip: '新增章节',
                  iconSize: 18,
                  icon: const Icon(Icons.note_add_outlined),
                  onPressed: () async {
                    await _flushTitle();
                    await _doSave();
                    await p.addChapter(
                        volumeId: p.volumes.isNotEmpty
                            ? p.volumes.first.id
                            : null);
                    if (mounted) setState(_hydrateFromProvider);
                  },
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
            child: SegmentedButton<String?>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 11.5)),
              ),
              segments: const [
                ButtonSegment(
                    value: null,
                    label: Text('全部', style: TextStyle(fontSize: 11.5))),
                ButtonSegment(
                    value: AppConstants.chapterDraft,
                    label: Text('草稿', style: TextStyle(fontSize: 11.5))),
                ButtonSegment(
                    value: AppConstants.chapterDone,
                    label: Text('完稿', style: TextStyle(fontSize: 11.5))),
                ButtonSegment(
                    value: AppConstants.chapterPublished,
                    label: Text('发布', style: TextStyle(fontSize: 11.5))),
              ],
              selected: {_statusFilter},
              onSelectionChanged: (s) =>
                  setState(() => _statusFilter = s.first),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
            child: TextField(
              controller: _chapterQueryCtrl,
              onChanged: (v) => setState(() => _chapterQuery = v),
              style: const TextStyle(fontSize: 12.5),
              decoration: InputDecoration(
                isDense: true,
                hintText: '搜索章节标题',
                hintStyle: const TextStyle(fontSize: 12.5),
                prefixIcon: const Icon(Icons.search, size: 16),
                prefixIconConstraints:
                    const BoxConstraints(minWidth: 30, minHeight: 18),
                suffixIcon: _chapterQuery.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.close, size: 16),
                        tooltip: '清除搜索',
                        padding: EdgeInsets.zero,
                        constraints:
                            const BoxConstraints(minWidth: 30, minHeight: 18),
                        onPressed: () {
                          _chapterQueryCtrl.clear();
                          setState(() => _chapterQuery = '');
                        },
                      ),
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
                filled: true,
                fillColor: scheme.surfaceContainerHigh,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
          ),
          Expanded(
            child: grouped
                ? _groupedChapterList(context, p)
                : _flatChapterList(context, p),
          ),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.note_add_outlined, size: 17),
                    label: const Text('新建章节'),
                    onPressed: () async {
                      await _flushTitle();
                      await _doSave();
                      await p.addChapter(
                          volumeId: p.volumes.isNotEmpty
                              ? p.volumes.first.id
                              : null);
                      if (mounted) setState(_hydrateFromProvider);
                    },
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: () async {
                    await _doSave();
                    await p.addVolume();
                    if (mounted) setState(() {});
                  },
                  child: const Text('新建卷'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// 当前是否处于"非完整列表"（状态筛选或标题搜索），此时禁用拖拽排序。
  bool get _chapterFiltering => _statusFilter != null || _chapterQuery.trim().isNotEmpty;

  List<Chapter> _visibleChapters(DocumentProvider p) {
    final q = _chapterQuery.trim().toLowerCase();
    var list = p.chapters;
    if (_statusFilter != null) {
      list = list.where((c) => c.status == _statusFilter).toList();
    }
    if (q.isNotEmpty) {
      list = list.where((c) => c.title.toLowerCase().contains(q)).toList();
    }
    return list;
  }

  Widget _chapterFilterEmpty() => Center(
        child: Text('没有匹配的章节',
            style:
                TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
      );

  Widget _flatChapterList(BuildContext context, DocumentProvider p) {
    final chapters = _visibleChapters(p);
    if (chapters.isEmpty) return _chapterFilterEmpty();
    if (_chapterFiltering) {
      return ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: chapters.length,
        itemBuilder: (context, i) => _chapterTile(
            context, p, chapters[i], p.chapters.indexOf(chapters[i])),
      );
    }
    return ReorderableListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 6),
      onReorder: (oldIndex, newIndex) async {
        if (newIndex > oldIndex) newIndex -= 1;
        final ids = [for (final c in chapters) c.id!];
        final moved = ids.removeAt(oldIndex);
        ids.insert(newIndex, moved);
        await p.reorderChapters(ids);
        if (mounted) setState(() {});
      },
      itemCount: chapters.length,
      itemBuilder: (context, i) => _chapterTile(
          context, p, chapters[i], p.chapters.indexOf(chapters[i])),
    );
  }

  Widget _groupedChapterList(BuildContext context, DocumentProvider p) {
    final visible = _visibleChapters(p);
    if (visible.isEmpty) return _chapterFilterEmpty();
    final widgets = <Widget>[];
    for (final v in p.volumes) {
      final inVolume = visible.where((e) => e.volumeId == v.id).toList();
      if (inVolume.isEmpty) continue;
      widgets.add(Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
        child: Row(
          children: [
            Icon(Icons.folder_outlined, size: 15, color: Theme.of(context).colorScheme.onSurfaceVariant),
            const SizedBox(width: 6),
            Text(v.title,
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: Theme.of(context).colorScheme.onSurfaceVariant)),
          ],
        ),
      ));
      for (final c in inVolume) {
        widgets.add(_chapterTile(context, p, c, p.chapters.indexOf(c)));
      }
    }
    final ungrouped = visible.where((c) => c.volumeId == null);
    for (final c in ungrouped) {
      widgets.add(_chapterTile(context, p, c, p.chapters.indexOf(c)));
    }
    return ListView(
        padding: const EdgeInsets.symmetric(vertical: 6), children: widgets);
  }

  Widget _chapterTile(
      BuildContext context, DocumentProvider p, Chapter c, int index) {
    final scheme = Theme.of(context).colorScheme;
    final selected = c.id == p.currentChapterId;
    final number = ChapterNumber.label(index + 1);

    return Padding(
      key: ValueKey(c.id),
      padding: const EdgeInsets.fromLTRB(8, 2, 8, 2),
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(8),
        child: InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => _switchChapter(c.id!),
          onSecondaryTapDown: (d) => _chapterMenu(context, p, c, d),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Text(number,
                    style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: selected
                            ? scheme.primary
                            : scheme.onSurfaceVariant)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    c.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: 13.5,
                        color: selected ? scheme.primary : scheme.onSurface,
                        fontWeight:
                            selected ? FontWeight.w600 : FontWeight.w400),
                  ),
                ),
                Text('${c.wordCount}',
                    style: TextStyle(
                        fontSize: 11, color: scheme.onSurfaceVariant)),
                const SizedBox(width: 6),
                _statusDot(c.status, scheme),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _statusDot(String status, ColorScheme scheme) {
    final color = status == AppConstants.chapterDone
        ? const Color(0xFF2E7D32)
        : status == AppConstants.chapterPublished
            ? const Color(0xFF1565C0)
            : scheme.onSurfaceVariant.withValues(alpha: 0.4);
    return Tooltip(
      message: status == AppConstants.chapterDone
          ? '已完稿'
          : status == AppConstants.chapterPublished
              ? '已发布'
              : '草稿',
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }

  void _chapterMenu(BuildContext context, DocumentProvider p, Chapter c,
      TapDownDetails d) async {
    final item = await showMenu<String>(
      context: context,
      position: RelativeRect.fromLTRB(d.globalPosition.dx, d.globalPosition.dy,
          d.globalPosition.dx, d.globalPosition.dy),
      items: [
        PopupMenuItem(value: 'rename', child: Text('编辑章节名 · $c.title')),
        const PopupMenuItem(value: 'duplicate', child: Text('复制本章')),
        const PopupMenuItem(value: 'merge', child: Text('合并到下一章')),
        const PopupMenuItem(value: 'up', child: Text('上移')),
        const PopupMenuItem(value: 'down', child: Text('下移')),
        const PopupMenuItem(value: 'move', child: Text('移动到卷…')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'draft', child: Text('标记为草稿')),
        const PopupMenuItem(value: 'done', child: Text('标记为已完稿')),
        const PopupMenuItem(value: 'published', child: Text('标记为已发布')),
        const PopupMenuDivider(),
        const PopupMenuItem(value: 'delete', child: Text('删除章节')),
      ],
    );
    if (item == null || !context.mounted) return;
    switch (item) {
      case 'rename':
        await _renameChapterDialog(c);
        break;
      case 'duplicate':
        await _doSave();
        await p.duplicateChapter(c);
        break;
      case 'merge':
        await _doSave();
        await p.mergeChapterWithNext(c);
        break;
      case 'up':
      case 'down':
        final ids = [for (final x in p.chapters) x.id!];
        final i = ids.indexOf(c.id!);
        final j = item == 'up' ? i - 1 : i + 1;
        if (i >= 0 && j >= 0 && j < ids.length) {
          final tmp = ids[i];
          ids[i] = ids[j];
          ids[j] = tmp;
          await p.reorderChapters(ids);
        }
        break;
      case 'move':
        await _moveToVolumeDialog(p, c);
        break;
      case 'draft':
        await p.setChapterStatus(c, AppConstants.chapterDraft);
        break;
      case 'done':
        await p.setChapterStatus(c, AppConstants.chapterDone);
        break;
      case 'published':
        await p.setChapterStatus(c, AppConstants.chapterPublished);
        break;
      case 'delete':
        final ok = await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            title: const Text('删除章节'),
            content: Text('确定删除《${c.title}》吗？'),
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
        if (ok == true) {
          await p.deleteChapter(c);
          if (mounted) setState(_hydrateFromProvider);
        }
        break;
    }
    if (mounted) setState(() {});
  }

  Future<void> _moveToVolumeDialog(DocumentProvider p, Chapter c) async {
    final target = await showDialog<int?>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text('《${c.title}》移动到'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, -1),
            child: const Text('不归卷（单独章节）'),
          ),
          for (final v in p.volumes)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(ctx, v.id),
              child: Text(v.id == c.volumeId ? '${v.title}（当前卷）' : v.title),
            ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(ctx, 0),
            child: const Text('新建一卷并移入'),
          ),
        ],
      ),
    );
    if (target == null || !mounted) return;
    final provider = context.read<DocumentProvider>();
    if (target == -1) {
      await provider.moveChapterToVolume(c, null);
    } else if (target == 0) {
      await provider.addVolume();
      await provider.moveChapterToVolume(
          c, provider.volumes.isNotEmpty ? provider.volumes.last.id : null);
    } else {
      await provider.moveChapterToVolume(c, target);
    }
    if (mounted) setState(_hydrateFromProvider);
  }

  Future<void> _renameChapterDialog(Chapter c) async {
    final ctrl = TextEditingController(text: c.title);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('章节名'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '如：初入宗门'),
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
    if (name == null || name.trim().isEmpty || !mounted) return;
    final p = context.read<DocumentProvider>();
    await p.renameChapter(c, name.trim());
    if (mounted) {
      setState(() {
        if (p.currentChapterId == c.id) _chapterTitleCtrl.text = name.trim();
      });
    }
  }

  // ---------------- 阅读模式同步滚动 ----------------
  double _ratioOf(ScrollPosition pos) {
    final max = pos.maxScrollExtent;
    if (max <= 0) return 0;
    return (pos.pixels / max).clamp(0.0, 1.0);
  }

  /// 编辑区滚动 → 预览区按比例跟随
  void _syncPreviewFromEditor() {
    if (!_reading || !_syncScroll || _syncingScroll) return;
    final mdState = _mdKey.currentState;
    if (mdState == null || !_editorScroll.hasClients) return;
    if (!mdState.controller.hasClients) return;
    final previewPos = mdState.controller.position;
    final target = _ratioOf(_editorScroll.position) * previewPos.maxScrollExtent;
    if ((previewPos.pixels - target).abs() < 0.5) return;
    _syncingScroll = true;
    mdState.controller.jumpTo(target);
    _syncingScroll = false;
  }

  /// 预览区滚动 → 编辑区按比例跟随
  bool _onPreviewScroll(ScrollNotification n) {
    if (n.depth != 0) return false;
    if (!_reading || !_syncScroll || _syncingScroll) return false;
    if (!_editorScroll.hasClients) return false;
    final max = n.metrics.maxScrollExtent;
    if (max <= 0) return false;
    final target =
        (n.metrics.pixels / max).clamp(0.0, 1.0) * _editorScroll.position.maxScrollExtent;
    if ((_editorScroll.offset - target).abs() < 0.5) return false;
    _syncingScroll = true;
    _editorScroll.jumpTo(target);
    _syncingScroll = false;
    return false;
  }

  // ---------------- 正文编辑 ----------------
  Widget _editor(DocumentProvider p, Document doc) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      key: _editorKey,
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 860),
        child: Padding(
          padding: EdgeInsets.symmetric(
              horizontal: AppLayout.isPhone(context) ? 16 : 40, vertical: 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(_currentNumberLabel,
                style: TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface)),
              const SizedBox(height: 6),
              Text(_chapterTitleCtrl.text,
                  style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurfaceVariant)),
              const SizedBox(height: 16),
              Expanded(
                child: RepaintBoundary(
                  key: const ValueKey('novel-editor-tf'),
                  child: TextField(
                    controller: _contentCtrl,
                    focusNode: _editorFocus,
                    onChanged: _onContentChanged,
                    scrollController: _editorScroll,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    style: TextStyle(
                        fontSize: _fontSize,
                        height: _lineHeight,
                        color: scheme.onSurface,
                        fontFamily: 'Microsoft YaHei'),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      filled: false,
                      hintText: '从这里开始写…\n\n支持 Markdown 语法，右上角可切换阅读模式。',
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
        constraints: const BoxConstraints(maxWidth: 860),
        child: ValueListenableBuilder<int>(
          valueListenable: _previewTick,
          builder: (_, __, ___) {
            final text = _contentCtrl.text;
            if (text.trim().isEmpty) {
              return Padding(
                padding: EdgeInsets.symmetric(
                    horizontal: AppLayout.isPhone(context) ? 16 : 40,
                    vertical: 24),
                child: const Align(
                  alignment: Alignment.topLeft,
                  child: Text('暂无内容', style: TextStyle(color: Colors.grey)),
                ),
              );
            }
            // MarkdownWidget 内部就是一个可滚动的 ListView。
            // 不能再套一层 SingleChildScrollView：外层滚动会给内层 ListView
            // 无限高度 → "Vertical viewport was given unbounded height" 异常，
            // 阅读区因此一片空白。滚动交给 MarkdownWidget 自己。
            // NotificationListener：预览区滚动时按比例带动编辑区（同步滚动）。
            // RepaintBoundary：隔离预览区重绘，避免 Windows resize 时整页重绘
            // 引发的抖动（§20 Bug 6）。
            return RepaintBoundary(
              key: const ValueKey('novel-preview-md'),
              child: NotificationListener<ScrollNotification>(
                onNotification: _onPreviewScroll,
                child: MarkdownWidget(
                  key: _mdKey,
                  data: text,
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

  // ---------------- AI ----------------
  Widget _aiMenu(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return PopupMenuButton<AiAction>(
      tooltip: 'AI 写作助手',
      enabled: !_aiBusy,
      icon: _aiBusy
          ? const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2))
          : Icon(Icons.auto_awesome, color: scheme.primary),
      onSelected: _runAi,
      itemBuilder: (context) => [
        const PopupMenuItem(
            enabled: false,
            height: 34,
            child: Text('AI 写作助手',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
        const PopupMenuDivider(),
        ...aiActions.map(_item),
        const PopupMenuDivider(),
        const PopupMenuItem(
            enabled: false,
            height: 34,
            child: Text('本书专属',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600))),
        ...novelAiActions.map(_item),
      ],
    );
  }

  PopupMenuItem<AiAction> _item(AiAction a) => PopupMenuItem(
        value: a,
        height: 40,
        child: Row(children: [
          Icon(a.icon, size: 18),
          const SizedBox(width: 10),
          Text(a.label),
        ]),
      );

  Future<void> _runAi(AiAction action) async {
    switch (action.key) {
      case 'book_outline':
        return _runBookOutline();
      case 'write_by_outline':
        return _runWriteByOutline();
      case 'batch_write':
        return _runBatchWrite();
      case 'consistency':
        return _runConsistency();
    }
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
    await _streamDialog(
      title: action.label,
      stream: _ai.stream(
        action: action.key,
        text: text,
        style: action.key == 'style' ? extra : null,
        instruction: action.key == 'style' ? null : extra,
        context: _bookContext(compact: true),
      ),
      onApply: _applyToContent,
    );
  }

  Future<void> _runBookOutline() async {
    final doc = _doc;
    if (doc == null) return;
    await _streamDialog(
      title: '生成全书大纲',
      stream: _ai.stream(
        action: 'book_outline',
        text: _bookInfoText(),
        context: _bookContext(compact: true),
      ),
      applyLabel: '保存到本书设定',
      onApply: (result) async {
        final lp = context.read<LibraryProvider>();
        final old = lp
            .forDocument(doc.id!, type: AppConstants.libOutline)
            .toList();
        for (final e in old) {
          await lp.delete(e);
        }
        await lp.create(
          type: AppConstants.libOutline,
          title: '全书大纲',
          fields: {'raw': result},
          documentId: doc.id,
        );
        if (mounted) {
          _toast('大纲已保存到「本书设定」');
          _scaffoldKey.currentState?.openEndDrawer();
        }
      },
    );
  }

  Future<void> _runWriteByOutline() async {
    final doc = _doc;
    if (doc == null) return;
    final lp = context.read<LibraryProvider>();
    final outlineEntries =
        lp.forDocument(doc.id!, type: AppConstants.libOutline);
    final raw = outlineEntries.isEmpty
        ? ''
        : (outlineEntries.first.field('raw').isNotEmpty
            ? outlineEntries.first.field('raw')
            : outlineEntries.first.content);
    if (raw.trim().isEmpty) {
      _toast('先点「生成全书大纲」生成大纲，再按大纲写本章');
      return;
    }
    await _streamDialog(
      title: '按大纲写本章',
      stream: _ai.stream(
        action: 'write_by_outline',
        text: '本章编号：$_currentNumberLabel\n章节名：${_chapterTitleCtrl.text}\n\n全书大纲（节选）：\n$raw',
        context: _bookContext(compact: true, includePrevTail: true),
      ),
      applyLabel: '追加到本章',
      onApply: _applyToContent,
    );
  }

  // ---------------- 按大纲批量写作（功能 6A） ----------------
  Future<void> _runBatchWrite() async {
    final doc = _doc;
    if (doc == null) return;
    final lp = context.read<LibraryProvider>();
    final dp = context.read<DocumentProvider>();
    final outlineEntries =
        lp.forDocument(doc.id!, type: AppConstants.libOutline);
    final raw = outlineEntries.isEmpty
        ? ''
        : (outlineEntries.first.field('raw').isNotEmpty
            ? outlineEntries.first.field('raw')
            : outlineEntries.first.content);
    if (raw.trim().isEmpty) {
      _toast('请先点「生成全书大纲」，再按大纲批量写作');
      return;
    }

    // 目标：内容为空的章节（按当前排序）
    final targets =
        dp.chapters.where((c) => c.content.trim().isEmpty).toList();
    if (targets.isEmpty) {
      _toast('没有空章节需要生成');
      return;
    }

    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('按大纲批量写作'),
        content: Text('将为 $targets.length 个空章节依次按大纲生成正文，'
            '期间请勿关闭页面。是否继续？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('开始生成')),
        ],
      ),
    );
    if (go != true || !mounted) return;

    var cancelled = false;
    final progress = ValueNotifier<BatchProgress>(
        BatchProgress(0, targets.length, ''));

    // 进度对话框（可取消）
    unawaited(showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('正在批量生成'),
        content: ValueListenableBuilder<BatchProgress>(
          valueListenable: progress,
          builder: (_, v, __) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(
                  value: v.total == 0 ? 0 : v.done / v.total),
              const SizedBox(height: 12),
              Text('已完成 ${v.done} / ${v.total} 章',
                  style: const TextStyle(fontSize: 13)),
              if (v.current.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text('正在生成：${v.current}',
                    style: TextStyle(
                        fontSize: 12.5,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant)),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => cancelled = true,
            child: const Text('停止'),
          ),
        ],
      ),
    ));

    var done = 0;
    var failed = 0;
    for (final ch in targets) {
      if (cancelled || !mounted) break;
      final idx = dp.chapters.indexWhere((c) => c.id == ch.id);
      if (idx < 0) continue;
      final numLabel = ChapterNumber.label(idx + 1);
      progress.value = BatchProgress(done, targets.length, ch.title);
      try {
        final result = await _ai.run(
          action: 'write_by_outline',
          text: '$numLabel\n章节名：${ch.title}\n\n全书大纲（节选）：\n$raw',
          context: _bookContextForChapter(dp, idx),
        );
        if (!mounted) break;
        final fresh = dp.chapters.firstWhere((c) => c.id == ch.id,
            orElse: () => ch);
        await dp.updateChapterContent(fresh, result.trim());
        done++;
      } catch (_) {
        failed++;
      }
      progress.value = BatchProgress(done, targets.length, ch.title);
    }

    if (mounted) {
      Navigator.of(context).pop(); // 关闭进度对话框
      setState(_hydrateFromProvider);
      _toast(cancelled
          ? '已停止：完成 $done 章'
          : '批量生成完成：$done 章${failed > 0 ? '，失败 $failed 章' : ''}');
    }
    progress.dispose();
  }

  /// 为指定章节（按索引）构建 AI 上下文，含上一章结尾以保持衔接。
  String _bookContextForChapter(DocumentProvider dp, int idx) {
    final doc = _doc;
    if (doc == null) return '';
    final lp = context.read<LibraryProvider>();
    String? prevTail;
    if (idx > 0) {
      final prev = dp.chapters[idx - 1].content;
      if (prev.trim().isNotEmpty) {
        prevTail =
            prev.length > 500 ? prev.substring(prev.length - 500) : prev;
      }
    }
    return BookContext.build(
      characters: lp.forDocument(doc.id!, type: AppConstants.libCharacter),
      worlds: lp.forDocument(doc.id!, type: AppConstants.libWorld),
      outlines: lp.forDocument(doc.id!, type: AppConstants.libOutline),
      prevTail: prevTail,
      recap: _recapUntil(dp, idx),
      compact: true,
    );
  }

  /// 生成「前情提要」：把当前章之前（最多 6 章）的正文浓缩为一句摘要，
  /// 注入 AI 上下文，缓解长篇小说「记不住前文」的问题。
  String _recapUntil(DocumentProvider p, int idx) {
    final upto = idx < 0 ? p.chapters.length : idx;
    if (upto <= 0) return '';
    final start = (upto - 6).clamp(0, upto);
    final buf = StringBuffer();
    for (var i = start; i < upto; i++) {
      final c = p.chapters[i];
      final t = c.content.trim();
      if (t.isEmpty) continue;
      buf.writeln('第${i + 1}章 ${c.title}：${TextUtils.excerpt(t, length: 80)}');
    }
    var s = buf.toString().trim();
    if (s.length > 800) s = s.substring(s.length - 800);
    return s;
  }

  // ---------------- 设定一致性检查（功能 7A） ----------------
  Future<void> _runConsistency() async {
    final doc = _doc;
    if (doc == null) return;
    final p = context.read<DocumentProvider>();
    final buf = StringBuffer();
    for (var i = 0; i < p.chapters.length; i++) {
      final c = p.chapters[i];
      final body = c.content.length > 800
          ? c.content.substring(0, 800)
          : c.content;
      if (body.trim().isEmpty) continue;
      buf.writeln('【${i + 1}. ${c.title}】');
      buf.writeln(body);
      buf.writeln();
    }
    if (buf.toString().trim().isEmpty) {
      _toast('还没有可检查的章节内容');
      return;
    }

    setState(() => _aiBusy = true);
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const AlertDialog(
        content: Row(children: [
          SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2)),
          SizedBox(width: 16),
          Text('正在比对角色的 人名 / 设定 / 时间线…'),
        ]),
      ),
    );
    String report;
    try {
      report = await _ai.run(
        action: 'consistency',
        text: buf.toString(),
        context: _bookContext(compact: false),
      );
    } catch (e) {
      if (mounted) {
        Navigator.of(context).pop();
        setState(() => _aiBusy = false);
        _toast(e is AiException ? e.message : '一致性检查失败');
      }
      return;
    }
    if (!mounted) return;
    Navigator.of(context).pop();
    setState(() => _aiBusy = false);

    final issues = _parseConsistency(report, p.chapters);
    await showDialog<void>(
      context: context,
      builder: (ctx) => _consistencyReportDialog(report, issues),
    );
  }

  /// 解析 AI 输出为结构化问题卡片；无法解析的行作为原始文本保留。
  List<ConsistencyIssue> _parseConsistency(String report, List<Chapter> chs) {
    final issues = <ConsistencyIssue>[];
    for (final rawLine in report.split('\n')) {
      var line = rawLine.trim();
      if (line.isEmpty) continue;
      // 去掉列表/标题符号
      line = line.replaceFirst(RegExp(r'^[-*#\d.、)）\s]+'), '');
      if (line.isEmpty) continue;
      // 提取方括号内容
      final m = RegExp(r'[\[【](.+?)[\]】]').firstMatch(line);
      String? chapterRef, snippet, problem, suggestion;
      if (m != null) {
        final inner = m.group(1)!;
        final parts = inner
            .split(RegExp(r'[·｜|]'))
            .map((e) => e.trim())
            .where((e) => e.isNotEmpty)
            .toList();
        if (parts.isNotEmpty) chapterRef = parts[0];
        if (parts.length > 1) snippet = parts[1];
        if (parts.length > 2) problem = parts[2];
        if (parts.length > 3) suggestion = parts[3];
      }
      // 解析失败 → 原始行
      if (problem == null && chapterRef == null) {
        issues.add(ConsistencyIssue(raw: line));
        continue;
      }
      // 解析章节引用 → 章节 id
      int? chapterId;
      if (chapterRef != null && chapterRef.isNotEmpty) {
        for (var i = 0; i < chs.length; i++) {
          final label = ChapterNumber.label(i + 1);
          if (chapterRef.contains(label) ||
              (chs[i].title.isNotEmpty && chapterRef.contains(chs[i].title))) {
            chapterId = chs[i].id;
            break;
          }
        }
      }
      issues.add(ConsistencyIssue(
        chapterRef: chapterRef,
        snippet: snippet,
        problem: problem,
        suggestion: suggestion,
        chapterId: chapterId,
      ));
    }
    return issues;
  }

  Widget _consistencyReportDialog(String report, List<ConsistencyIssue> issues) {
    final scheme = Theme.of(context).colorScheme;
    final structured = issues.where((e) => e.problem != null).length;
    return AlertDialog(
      title: Row(children: [
        Icon(Icons.fact_check_outlined, color: scheme.primary, size: 20),
        const SizedBox(width: 8),
        const Expanded(child: Text('设定一致性检查')),
        Text('$structured 处问题',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
      ]),
      content: SizedBox(
        width: AppLayout.dialogWidth(context, 680),
        height: AppLayout.dialogHeight(context, 520),
        child: issues.isEmpty
            ? Center(
                child: Text('未发现明显矛盾，文气顺畅 👍',
                    style: TextStyle(color: scheme.onSurfaceVariant)))
            : ListView.separated(
                itemCount: issues.length,
                separatorBuilder: (_, __) => const SizedBox(height: 8),
                itemBuilder: (_, i) => _consistencyCard(issues[i]),
              ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () {
            Clipboard.setData(ClipboardData(text: report));
            _toast('报告已复制到剪贴板');
          },
          icon: const Icon(Icons.copy, size: 18),
          label: const Text('复制报告'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('关闭'),
        ),
      ],
    );
  }

  Widget _consistencyCard(ConsistencyIssue e) {
    final scheme = Theme.of(context).colorScheme;
    if (e.problem == null) {
      // 原始文本行
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerLow,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: SelectableText(e.raw ?? '',
            style: const TextStyle(fontSize: 13, height: 1.6)),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(children: [
            Icon(Icons.warning_amber_rounded,
                size: 16, color: scheme.error),
            const SizedBox(width: 6),
            if (e.chapterRef != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(e.chapterRef!,
                    style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.primary)),
              ),
            const Spacer(),
            if (e.chapterId != null)
              TextButton.icon(
                onPressed: () {
                  Navigator.pop(context);
                  _switchChapter(e.chapterId!);
                },
                icon: const Icon(Icons.my_location, size: 15),
                label: const Text('定位章节',
                    style: TextStyle(fontSize: 12)),
              ),
          ]),
          if (e.snippet != null && e.snippet!.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('原文：${e.snippet}',
                style: TextStyle(
                    fontSize: 12.5,
                    fontStyle: FontStyle.italic,
                    color: scheme.onSurfaceVariant)),
          ],
          const SizedBox(height: 6),
          Text('问题：${e.problem}',
              style: const TextStyle(fontSize: 13, height: 1.5)),
          if (e.suggestion != null && e.suggestion!.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('建议：${e.suggestion}',
                style: TextStyle(
                    fontSize: 12.5,
                    height: 1.5,
                    color: scheme.primary)),
          ],
        ],
      ),
    );
  }

  Future<void> _streamDialog({
    required String title,
    required Stream<String> stream,
    required void Function(String result) onApply,
    String applyLabel = '应用到本章',
  }) async {
    if (!mounted) return;
    setState(() => _aiBusy = true);
    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (_) => AiStreamDialog(
        title: title,
        stream: stream,
        onApply: onApply,
        applyLabel: applyLabel,
      ),
    );
    if (mounted) setState(() => _aiBusy = false);
  }

  void _applyToContent(String result) {
    final text = _contentCtrl.text;
    final sel = _contentCtrl.selection;
    if (sel.isValid && !sel.isCollapsed) {
      _contentCtrl.value = TextEditingValue(
        text: text.replaceRange(sel.start, sel.end, result),
        selection: TextSelection.collapsed(offset: sel.start + result.length),
      );
    } else {
      final offset = sel.isValid ? sel.end : text.length;
      final prefix = (offset > 0 && !text.endsWith('\n')) ? '\n\n' : '';
      _contentCtrl.value = TextEditingValue(
        text: text.replaceRange(offset, offset, '$prefix$result'),
        selection: TextSelection.collapsed(
            offset: offset + prefix.length + result.length),
      );
    }
    _onContentChanged(_contentCtrl.text);
    if (mounted) setState(() {});
  }

  String _bookInfoText() {
    final doc = _doc;
    if (doc == null) return '';
    final statusLabel = doc.status == AppConstants.statusSerial
        ? '连载中'
        : doc.status == AppConstants.statusCompleted
            ? '已完结'
            : '筹备中';
    return [
      '书名：${doc.title}',
      if (doc.genre.isNotEmpty) '题材：${doc.genre}',
      if (doc.summary.isNotEmpty) '简介：${doc.summary}',
      '状态：$statusLabel',
      if (doc.targetWords > 0) '目标字数：${doc.targetWords}',
    ].join('\n');
  }

  /// 组装本书上下文（人物/世界观/大纲 + 可选前一章结尾），超长自动压缩
  String _bookContext({required bool compact, bool includePrevTail = false}) {
    final doc = _doc;
    if (doc == null) return '';
    final lp = context.read<LibraryProvider>();
    final p = context.read<DocumentProvider>();
    String? prevTail;
    var curIdx = -1;
    final cur = p.currentChapter;
    if (cur != null) {
      curIdx = p.chapters.indexWhere((c) => c.id == cur.id);
    }
    if (includePrevTail && curIdx > 0) {
      final prev = p.chapters[curIdx - 1].content;
      if (prev.trim().isNotEmpty) {
        prevTail =
            prev.length > 500 ? prev.substring(prev.length - 500) : prev;
      }
    }
    return BookContext.build(
      characters: lp.forDocument(doc.id!, type: AppConstants.libCharacter),
      worlds: lp.forDocument(doc.id!, type: AppConstants.libWorld),
      outlines: lp.forDocument(doc.id!, type: AppConstants.libOutline),
      prevTail: prevTail,
      recap: _recapUntil(p, curIdx),
      compact: compact,
    );
  }

  // ---------------- 朗读（§25） ----------------
  Future<void> _toggleTts() async {
    if (_speaking) {
      await _tts.stop();
      if (mounted) setState(() => _speaking = false);
      return;
    }
    final text = _contentCtrl.text.trim();
    if (text.isEmpty) {
      _toast('当前章暂无内容，无法朗读');
      return;
    }
    if (!_tts.supported) {
      _toast('当前系统暂不支持朗读（仅支持 Windows 桌面端）');
      return;
    }
    setState(() => _speaking = true);
    try {
      await _tts.speak(text, rate: _ttsRate, onDone: () {
        if (mounted) setState(() => _speaking = false);
      });
    } on TtsException catch (e) {
      if (mounted) setState(() => _speaking = false);
      _toast(e.message);
    }
  }

  String _rateLabel(int r) => r <= -6
      ? '0.5x'
      : r <= -3
          ? '0.75x'
          : r <= 0
              ? '标准'
              : r <= 3
                  ? '1.25x'
                  : '1.5x';

  /// 朗读语速选择（§26-4）
  Future<void> _pickTtsRate() async {
    const rates = <int>[-6, -3, 0, 3, 6];
    final scheme = Theme.of(context).colorScheme;
    final sel = await showDialog<int>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('朗读语速'),
        children: [
          for (final r in rates)
            SimpleDialogOption(
              onPressed: () => Navigator.of(ctx).pop(r),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(_rateLabel(r),
                          style: const TextStyle(fontSize: 14)),
                    ),
                    if (r == _ttsRate)
                      Icon(Icons.check, size: 18, color: scheme.primary),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
    if (sel == null || !mounted) return;
    setState(() => _ttsRate = sel);
    if (_speaking) _toast('语速已调整，重新朗读后生效');
  }

  /// 编辑器字号 / 行距调整（§26-2），改完即存偏好
  Future<void> _showEditorDisplay() async {
    var fontSize = _fontSize;
    var lineHeight = _lineHeight;
    final scheme = Theme.of(context).colorScheme;
    await showDialog<void>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('编辑器显示'),
          content: SizedBox(
            width: AppLayout.dialogWidth(context, 360),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('字号  ${fontSize.toStringAsFixed(0)} pt',
                    style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                Slider(
                  value: fontSize,
                  min: 12,
                  max: 26,
                  divisions: 14,
                  label: fontSize.toStringAsFixed(0),
                  onChanged: (v) => setD(() => fontSize = v),
                ),
                const SizedBox(height: 4),
                Text('行距  ${lineHeight.toStringAsFixed(2)}',
                    style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                Slider(
                  value: lineHeight,
                  min: 1.4,
                  max: 3.0,
                  divisions: 8,
                  label: lineHeight.toStringAsFixed(2),
                  onChanged: (v) => setD(() => lineHeight = v),
                ),
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    '预览：这是第一章的正文，调整字号与行距后的显示效果。',
                    style: TextStyle(
                        fontSize: fontSize,
                        height: lineHeight,
                        color: scheme.onSurface,
                        fontFamily: 'Microsoft YaHei'),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                fontSize = 16;
                lineHeight = 1.9;
                setD(() {});
              },
              child: const Text('恢复默认'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                Navigator.of(ctx).pop();
                setState(() {
                  _fontSize = fontSize;
                  _lineHeight = lineHeight;
                });
                final sp = await SharedPreferences.getInstance();
                await sp.setDouble(_fontKey, fontSize);
                await sp.setDouble(_lineKey, lineHeight);
              },
              child: const Text('应用'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- 自动排版（§25） ----------------
  void _autoFormat() {
    final text = _contentCtrl.text;
    if (text.trim().isEmpty) {
      _toast('当前章暂无内容');
      return;
    }
    final out = TextFormatter.format(text, const FormatOptions());
    if (out == text) {
      _toast('排版已规范，无需调整');
      return;
    }
    setState(() {
      _contentCtrl.value = TextEditingValue(
        text: out,
        selection: const TextSelection.collapsed(offset: 0),
      );
      _dirty = true;
    });
    _toast('已自动排版，记得保存');
  }

  // ---------------- 版本分支（§25） ----------------
  static const _branchPrefix = '分支：';

  Future<void> _showBranches(DocumentProvider p) async {
    final nameCtrl = TextEditingController();
    final create = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('版本分支'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('把当前章节内容另存为一个分支快照，之后可随时读取回到该状态。'),
            const SizedBox(height: 16),
            TextField(
              controller: nameCtrl,
              autofocus: true,
              decoration: const InputDecoration(
                  labelText: '分支名称', hintText: '如：初稿 / 主角改名版'),
            ),
          ],
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('创建分支')),
        ],
      ),
    );
    if (create != true) return;
    final name = nameCtrl.text.trim();
    if (name.isEmpty) {
      _toast('请填写分支名称');
      return;
    }
    await _flushTitle();
    await p.saveCurrent(_contentCtrl.text);
    await p.createSnapshot('$_branchPrefix$name');
    _toast('已创建分支「$name」');

    if (!mounted) return;
    final all = await p.versions(chapterId: p.currentChapter?.id);
    final branches =
        all.where((v) => v.reason.startsWith(_branchPrefix)).toList();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('读取分支'),
        content: SizedBox(
          width: AppLayout.dialogWidth(context, 460),
          child: branches.isEmpty
              ? const Text('暂无分支快照')
              : ListView(
                  shrinkWrap: true,
                  children: branches.map((v) {
                    final label = v.reason.substring(_branchPrefix.length);
                    final when = v.createdAt.length > 16
                        ? v.createdAt.substring(0, 16)
                        : v.createdAt;
                    return ListTile(
                      leading: const Icon(Icons.account_tree_outlined),
                      title: Text(label),
                      subtitle: Text('$when · ${v.wordCount} 字'),
                      trailing: IconButton(
                        tooltip: '删除分支',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () async {
                          if (v.id != null) {
                            await p.deleteVersion(v.id!);
                          }
                          if (ctx.mounted) Navigator.pop(ctx);
                          _toast('已删除分支「$label」');
                        },
                      ),
                      onTap: () async {
                        Navigator.pop(ctx);
                        // §26-8：读取前先看差异，避免误用旧分支覆盖当前正文
                        await _previewBranch(label, v.content);
                      },
                    );
                  }).toList(),
                ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        ],
      ),
    );
  }

  /// 读取分支前先展示与当前正文的差异，确认后才覆盖编辑器。
  /// old = 当前正文，new = 分支内容（－ = 会被替换掉的行，＋ = 分支新增）。
  Future<void> _previewBranch(String label, String branchText) async {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final result = DiffUtils.diff(_contentCtrl.text, branchText);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('读取分支「$label」？'),
        content: SizedBox(
          width: AppLayout.dialogWidth(context, 640),
        height: AppLayout.dialogHeight(context, 460),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('当前正文 → 分支：＋${result.added} 行 / -${result.removed} 行，读取后编辑器内容会被整体替换。',
                  style: TextStyle(
                      fontSize: 12, color: scheme.onSurfaceVariant)),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: result.lines.isEmpty
                      ? Center(
                          child: Text('内容无差异',
                              style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant)),
                        )
                      : Scrollbar(
                          child: ListView.builder(
                            padding:
                                const EdgeInsets.symmetric(vertical: 4),
                            itemCount: result.lines.length,
                            itemBuilder: (_, i) {
                              final dl = result.lines[i];
                              Color? bg;
                              String prefix = '  ';
                              if (dl.type == DiffType.insert) {
                                bg = (isDark
                                        ? const Color(0xFF1B5E20)
                                        : const Color(0xFFE6F4EA))
                                    .withValues(alpha: isDark ? 0.45 : 1.0);
                                prefix = '+ ';
                              } else if (dl.type == DiffType.delete) {
                                bg = (isDark
                                        ? const Color(0xFF5C1A1A)
                                        : const Color(0xFFFCE8E6))
                                    .withValues(alpha: isDark ? 0.45 : 1.0);
                                prefix = '- ';
                              }
                              return Container(
                                color: bg,
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 8, vertical: 2),
                                child: Text(
                                  '$prefix${dl.text}',
                                  style: const TextStyle(
                                      fontSize: 13,
                                      height: 1.5,
                                      fontFamily: 'Consolas'),
                                ),
                              );
                            },
                          ),
                        ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('返回')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('读取该分支')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() {
      _contentCtrl.value = TextEditingValue(
        text: branchText,
        selection: const TextSelection.collapsed(offset: 0),
      );
      _dirty = true;
    });
    _toast('已读取分支「$label」，记得保存');
  }

  // ---------------- 错别字检查（§20 Bug 8） ----------------
  Future<void> _showTypoCheck() async {
    final scheme = Theme.of(context).colorScheme;
    final text = _contentCtrl.text;
    if (text.trim().isEmpty) {
      _toast('当前章暂无内容，无法检查');
      return;
    }
    var hits = TypoChecker.scan(text);
    if (hits.isEmpty) {
      _toast('未发现常见错别字');
      return;
    }
    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('错别字检查（${hits.length} 处）'),
          content: SizedBox(
            width: AppLayout.dialogWidth(context, 520),
        height: AppLayout.dialogHeight(context, 420),
            child: ListView.separated(
              itemCount: hits.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (_, i) {
                final h = hits[i];
                // 上下文：前后各 12 字
                final s = (h.start - 12).clamp(0, text.length);
                final e = (h.start + h.length + 12).clamp(0, text.length);
                final ctxStr = text.substring(s, e);
                return ListTile(
                  dense: true,
                  title: Text.rich(TextSpan(children: [
                    TextSpan(text: ctxStr.substring(0, h.start - s)),
                    TextSpan(
                        text: h.wrong,
                        style: TextStyle(
                            color: scheme.error,
                            fontWeight: FontWeight.w700)),
                    TextSpan(text: ctxStr.substring(h.start - s + h.length)),
                  ])),
                  subtitle: Text('建议替换为：${h.suggestion}',
                      style: TextStyle(color: scheme.primary)),
                  trailing: FilledButton.tonal(
                    onPressed: () {
                      // 替换当前命中（从后往前替换避免位移）
                      final updated = _contentCtrl.text.replaceRange(
                          h.start, h.start + h.length, h.suggestion);
                      _contentCtrl.text = updated;
                      _onContentChanged(updated);
                      hits = TypoChecker.scan(updated);
                      setD(() {});
                      if (hits.isEmpty) Navigator.pop(ctx);
                    },
                    child: const Text('替换'),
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
      ),
    );
  }

  // ---------------- 大纲视图（§20 Bug 10） ----------------
  Future<void> _showOutline(DocumentProvider p) async {
    final scheme = Theme.of(context).colorScheme;
    final lp = context.read<LibraryProvider>();
    final outlines = lp.forDocument(_doc?.id ?? p.current?.id ?? -1,
        type: AppConstants.libOutline);
    final vols = List<Volume>.from(p.volumes)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final chs = List<Chapter>.from(p.chapters)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    List<Chapter> chsOf(Volume v) =>
        chs.where((c) => c.volumeId == v.id).toList();
    final orphans = chs.where((c) => c.volumeId == null).toList();

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('大纲视图'),
        content: SizedBox(
          width: AppLayout.dialogWidth(context, 560),
        height: AppLayout.dialogHeight(context, 480),
          child: ListView(
            children: [
              // 全书大纲 / 故事脉络（写在大纲条目里的内容）
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    Icon(Icons.auto_stories_outlined,
                        size: 18, color: scheme.primary),
                    const SizedBox(width: 8),
                    Text('全书大纲 · 故事脉络',
                        style: TextStyle(
                            fontWeight: FontWeight.w700,
                            color: scheme.onSurface)),
                  ],
                ),
              ),
              if (outlines.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(left: 26, bottom: 8),
                  child: Text('尚未填写全书大纲。点击「本书设定 → 大纲」新增并填写故事脉络。',
                      style: TextStyle(
                          fontSize: 12.5, color: scheme.onSurfaceVariant)),
                )
              else
                for (final o in outlines)
                  Padding(
                    padding: const EdgeInsets.only(left: 4, bottom: 10),
                    child: Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(o.title,
                                      style: const TextStyle(
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700)),
                                ),
                                IconButton(
                                  iconSize: 18,
                                  tooltip: '编辑',
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () async {
                                    Navigator.pop(ctx);
                                    await Future<void>.delayed(
                                        const Duration(milliseconds: 180));
                                    if (!mounted) return;
                                    await _editPlainEntry(o);
                                  },
                                ),
                              ],
                            ),
                            if (o.content.trim().isEmpty)
                              Text('（未填写内容）',
                                  style: TextStyle(
                                      fontSize: 12.5,
                                      color: scheme.onSurfaceVariant))
                            else
                              Text(o.content.trim(),
                                  style: const TextStyle(
                                      fontSize: 12.5, height: 1.6)),
                          ],
                        ),
                      ),
                    ),
                  ),
              const Divider(height: 20),
              // 卷 → 章
              for (final v in vols) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(Icons.book_outlined,
                          size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(v.title,
                            style: TextStyle(
                                fontWeight: FontWeight.w700,
                                color: scheme.onSurface)),
                      ),
                      Text('${chsOf(v).length} 章',
                          style: TextStyle(
                              fontSize: 12,
                              color: scheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                for (final c in chsOf(v))
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 32),
                    leading: Icon(Icons.description_outlined,
                        size: 16, color: scheme.onSurfaceVariant),
                    title: Text(c.title,
                        style: const TextStyle(fontSize: 13.5)),
                    trailing: Text('${c.wordCount} 字',
                        style: TextStyle(
                            fontSize: 12, color: scheme.onSurfaceVariant)),
                    onTap: () {
                      Navigator.pop(ctx);
                      _switchChapter(c.id!);
                    },
                  ),
                const Divider(height: 12),
              ],
              // 无卷章节
              if (orphans.isNotEmpty) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Row(
                    children: [
                      Icon(Icons.folder_outlined,
                          size: 18, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Text('未分卷章节',
                          style: TextStyle(
                              fontWeight: FontWeight.w700,
                              color: scheme.onSurface)),
                    ],
                  ),
                ),
                for (final c in orphans)
                  ListTile(
                    dense: true,
                    contentPadding: const EdgeInsets.only(left: 32),
                    leading: Icon(Icons.description_outlined,
                        size: 16, color: scheme.onSurfaceVariant),
                    title: Text(c.title,
                        style: const TextStyle(fontSize: 13.5)),
                    trailing: Text('${c.wordCount} 字',
                        style: TextStyle(
                            fontSize: 12, color: scheme.onSurfaceVariant)),
                    onTap: () {
                      Navigator.pop(ctx);
                      _switchChapter(c.id!);
                    },
                  ),
              ],
              if (vols.isEmpty && orphans.isEmpty)
                const Center(
                    child: Padding(
                  padding: EdgeInsets.all(32),
                  child: Text('暂无章节'),
                )),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        ],
      ),
    );
  }

  // ---------------- 全局查找替换（§20 Bug 9） ----------------
  Future<void> _showFindReplace(DocumentProvider p) async {
    final scheme = Theme.of(context).colorScheme;
    final findCtrl = TextEditingController();
    final replCtrl = TextEditingController();
    bool useRegex = false;
    bool caseSensitive = false;
    String scope = 'all'; // all | volume | chapter
    int matchCount = 0;

    void recount() {
      final text = _contentCtrl.text;
      matchCount = FindReplaceUtils.findAll(
        text,
        findCtrl.text,
        caseSensitive: caseSensitive,
        useRegex: useRegex,
      ).length;
    }

    await showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('查找替换'),
          content: SizedBox(
            width: AppLayout.dialogWidth(context, 480),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: findCtrl,
                  onChanged: (_) => setD(recount),
                  decoration: const InputDecoration(
                    labelText: '查找',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: replCtrl,
                  decoration: const InputDecoration(
                    labelText: '替换为',
                    isDense: true,
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 6,
                  children: [
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Checkbox(
                        value: useRegex,
                        onChanged: (v) =>
                            setD(() { useRegex = v ?? false; recount(); }),
                      ),
                      const Text('正则'),
                    ]),
                    Row(mainAxisSize: MainAxisSize.min, children: [
                      Checkbox(
                        value: caseSensitive,
                        onChanged: (v) =>
                            setD(() { caseSensitive = v ?? false; recount(); }),
                      ),
                      const Text('区分大小写'),
                    ]),
                  ],
                ),
                const SizedBox(height: 8),
                Text('范围',
                    style: TextStyle(
                        fontSize: 12.5, color: scheme.onSurfaceVariant)),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('当前章'),
                      selected: scope == 'chapter',
                      onSelected: (_) => setD(() => scope = 'chapter'),
                    ),
                    ChoiceChip(
                      label: const Text('当前卷'),
                      selected: scope == 'volume',
                      onSelected: (_) => setD(() => scope = 'volume'),
                    ),
                    ChoiceChip(
                      label: const Text('整本'),
                      selected: scope == 'all',
                      onSelected: (_) => setD(() => scope = 'all'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  matchCount > 0 ? '当前章命中 $matchCount 处' : '无命中',
                  style: TextStyle(
                      fontSize: 12.5,
                      color: matchCount > 0 ? scheme.primary : scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
            FilledButton(
              onPressed: () async {
                final find = findCtrl.text;
                if (find.isEmpty) return;
                final repl = replCtrl.text;
                int replaced = 0;
                if (scope == 'chapter') {
                  final old = _contentCtrl.text;
                  final nw = FindReplaceUtils.replaceAll(
                    old, find, repl,
                    caseSensitive: caseSensitive, useRegex: useRegex);
                  if (nw != old) {
                    _contentCtrl.text = nw;
                    _onContentChanged(nw);
                    replaced = FindReplaceUtils.findAll(
                      old, find,
                      caseSensitive: caseSensitive, useRegex: useRegex,
                    ).length;
                  }
                } else {
                  // 当前卷 / 整本：遍历章节，逐章替换并写库
                  final chs = <Chapter>[];
                  if (scope == 'volume') {
                    final cur = p.currentChapter;
                    final vid = cur?.volumeId;
                    chs.addAll(p.chapters.where((c) => c.volumeId == vid));
                  } else {
                    chs.addAll(p.chapters);
                  }
                  for (final c in chs) {
                    final old = c.content;
                    final nw = FindReplaceUtils.replaceAll(
                      old, find, repl,
                      caseSensitive: caseSensitive, useRegex: useRegex);
                    if (nw != old) {
                      final nHits = FindReplaceUtils.findAll(
                        old, find,
                        caseSensitive: caseSensitive, useRegex: useRegex,
                      ).length;
                      replaced += nHits;
                      await p.updateChapterContent(c, nw);
                    }
                  }
                  // 若替换涉及当前章，同步编辑器
                  final cur2 = p.currentChapter;
                  if (cur2 != null && chs.any((c) => c.id == cur2.id)) {
                    final refreshed = p.chapters
                        .firstWhere((c) => c.id == cur2.id);
                    _contentCtrl.text = refreshed.content;
                    _onContentChanged(refreshed.content);
                  }
                }
                if (ctx.mounted) {
                  setD(recount);
                  ScaffoldMessenger.of(ctx).showSnackBar(
                      SnackBar(content: Text('已替换 $replaced 处')));
                }
              },
              child: const Text('全部替换'),
            ),
          ],
        ),
      ),
    );
  }

  // ---------------- 导出（§20 Bug 7） ----------------
  Future<void> _showExport(DocumentProvider p) async {
    final doc = _doc;
    if (doc == null) return;
    final scheme = Theme.of(context).colorScheme;
    String format = 'txt';
    String scope = 'all'; // all = 整本，current = 当前章

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: const Text('导出'),
          content: SizedBox(
            width: AppLayout.dialogWidth(context, 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('格式',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final f in ['txt', 'md', 'docx', 'pdf'])
                      ChoiceChip(
                        label: Text(f.toUpperCase()),
                        selected: format == f,
                        onSelected: (_) => setD(() => format = f),
                      ),
                  ],
                ),
                const SizedBox(height: 16),
                Text('范围',
                    style: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurfaceVariant)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    ChoiceChip(
                      label: const Text('整本'),
                      selected: scope == 'all',
                      onSelected: (_) => setD(() => scope = 'all'),
                    ),
                    ChoiceChip(
                      label: const Text('当前章'),
                      selected: scope == 'current',
                      onSelected: (_) => setD(() => scope = 'current'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('取消')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('导出')),
          ],
        ),
      ),
    );
    if (ok != true || !mounted) return;

    try {
      final onlyId = scope == 'current' ? p.currentChapterId : null;
      List<int> bytes;
      String ext;
      switch (format) {
        case 'md':
          bytes = ExportUtils.buildMarkdown(doc, p.volumes, p.chapters,
                  onlyChapterId: onlyId)
              .codeUnits;
          ext = 'md';
          break;
        case 'docx':
          bytes = await ExportUtils.buildDocx(doc, p.volumes, p.chapters,
              onlyChapterId: onlyId);
          ext = 'docx';
          break;
        case 'pdf':
          bytes = await ExportUtils.buildPdf(doc, p.volumes, p.chapters,
              onlyChapterId: onlyId);
          ext = 'pdf';
          break;
        default:
          bytes = ExportUtils.buildPlainText(doc, p.volumes, p.chapters,
                  onlyChapterId: onlyId)
              .codeUnits;
          ext = 'txt';
      }
      final name = ExportUtils.defaultFileName(doc.title, ext);
      final path = await ExportUtils.saveToLocal(name, bytes);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('已导出：$path')));
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('导出失败：$e')));
    }
  }

  // ---------------- 版本历史 ----------------
  Future<void> _showVersions(DocumentProvider p) async {
    final doc = _doc;
    if (doc == null) return;
    final list = await p.versions(chapterId: p.currentChapterId);
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('版本历史'),
        content: SizedBox(
          width: AppLayout.dialogWidth(context, 460),
        height: AppLayout.dialogHeight(context, 420),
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
                      onTap: () => showDialog(
                        context: context,
                        builder: (c2) => AlertDialog(
                          title: Text(t == null
                              ? '版本内容'
                              : '版本内容 · ${DateUtils2.format(t)}'),
                          content: SizedBox(
                            width: AppLayout.dialogWidth(context, 560),
        height: AppLayout.dialogHeight(context, 360),
                            child: SingleChildScrollView(
                              child: SelectableText(
                                v.content.isEmpty ? '（空）' : v.content,
                                style: const TextStyle(
                                    fontSize: 13.5, height: 1.7),
                              ),
                            ),
                          ),
                          actions: [
                            TextButton(
                                onPressed: () => Navigator.pop(c2),
                                child: const Text('关闭')),
                          ],
                        ),
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextButton(
                            onPressed: () =>
                                _showVersionDiff(v, t),
                            child: const Text('对比'),
                          ),
                          TextButton(
                            onPressed: () async {
                              final messenger = ScaffoldMessenger.of(context);
                              Navigator.pop(ctx);
                              // 回滚前先把当前内容备份一份快照
                              await p.saveCurrent(_contentCtrl.text);
                              await p.createSnapshot('回滚前备份');
                              if (!mounted) return;
                              _contentCtrl.text = v.content;
                              _wordCountVN.value =
                                  TextUtils.countWords(v.content);
                              _previewTick.value++;
                              await p.saveCurrent(v.content);
                              if (!mounted) return;
                              _wordBaseline =
                                  p.current?.wordCount ?? _wordBaseline;
                              _dirty = false;
                              _saveVN.value =
                                  '已回滚 ${DateUtils2.format(DateTime.now())}';
                              messenger.showSnackBar(SnackBar(
                                  content: Text(
                                      '已回滚到 ${t == null ? '' : DateUtils2.format(t)}，原内容已备份快照')));
                            },
                            child: const Text('回滚'),
                          ),
                        ],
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

  // ---------------- 版本对比 Diff（功能 2A） ----------------
  Future<void> _showVersionDiff(DocumentVersion v, DateTime? t) async {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final oldText = v.content;
    final newText = _contentCtrl.text;
    final result = DiffUtils.diff(oldText, newText);

    // 新文本替换旧文本：delete=旧有(=新增相对旧)，insert=当前有
    // 约定：old = 版本快照，new = 当前内容
    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(t == null
            ? '版本对比'
            : '版本对比 · ${DateUtils2.format(t)}'),
        content: SizedBox(
          width: AppLayout.dialogWidth(context, 720),
        height: AppLayout.dialogHeight(context, 520),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('旧版：${v.wordCount} 字',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant)),
                  const SizedBox(width: 16),
                  Text('当前：${TextUtils.countWords(newText)} 字',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant)),
                  const Spacer(),
                  Text('+${result.added} 行 / -${result.removed} 行',
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600)),
                ],
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Container(
                  width: double.infinity,
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: scheme.outlineVariant),
                  ),
                  child: Scrollbar(
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      itemCount: result.lines.length,
                      itemBuilder: (_, i) {
                        final dl = result.lines[i];
                        Color? bg;
                        String prefix = '  ';
                        if (dl.type == DiffType.insert) {
                          bg = (isDark
                                  ? const Color(0xFF1B5E20)
                                  : const Color(0xFFE6F4EA))
                              .withValues(alpha: isDark ? 0.45 : 1.0);
                          prefix = '+ ';
                        } else if (dl.type == DiffType.delete) {
                          bg = (isDark
                                  ? const Color(0xFF5C1A1A)
                                  : const Color(0xFFFCE8E6))
                              .withValues(alpha: isDark ? 0.45 : 1.0);
                          prefix = '- ';
                        }
                        return Container(
                          color: bg,
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 2),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              SizedBox(
                                width: 40,
                                child: Text(
                                  dl.type == DiffType.delete
                                      ? '${dl.oldLine ?? ''}'
                                      : '${dl.newLine ?? ''}',
                                  style: TextStyle(
                                      fontSize: 11,
                                      color: scheme.onSurfaceVariant),
                                ),
                              ),
                              Expanded(
                                child: SelectableText(
                                  '$prefix${dl.text}',
                                  style: const TextStyle(
                                      fontSize: 13, height: 1.5),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
        ],
      ),
    );
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  // ---------------- 右侧常驻参考面板（大纲 / 资料库） ----------------
  /// 仿作家助手：可一直展开，边写边看大纲与设定，也可随时收起。
  Widget _refPanelWidget(BuildContext context, Document doc,
      {double width = 300}) {
    final scheme = Theme.of(context).colorScheme;
    final lp = context.watch<LibraryProvider>();
    final entries = lp.forDocument(doc.id!);
    final tab = _refTabs[_refTab];
    final type = tab.$2;
    final list = entries.where((e) => e.type == type).toList();

    return Container(
      width: width,
      color: scheme.surfaceContainerLowest,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 4, 2),
            child: Row(
              children: [
                Icon(Icons.menu_book_outlined, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text('参考面板',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface)),
                const Spacer(),
                IconButton(
                  iconSize: 18,
                  tooltip: '收起',
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _refPanel = false),
                ),
              ],
            ),
          ),
          SizedBox(
            height: 44,
            child: Row(
              children: [
                IconButton(
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  tooltip: '向左滚动',
                  icon: const Icon(Icons.chevron_left),
                  onPressed: () => _scrollRefTabs(-140),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    controller: _refTabScroll,
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < _refTabs.length; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          ChoiceChip(
                            label: Text(_refTabs[i].$1,
                                style: const TextStyle(fontSize: 12)),
                            selected: _refTab == i,
                            visualDensity: VisualDensity.compact,
                            onSelected: (_) => setState(() => _refTab = i),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
                IconButton(
                  iconSize: 18,
                  visualDensity: VisualDensity.compact,
                  tooltip: '向右滚动',
                  icon: const Icon(Icons.chevron_right),
                  onPressed: () => _scrollRefTabs(140),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: list.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('暂无${tab.$1}，点击下方「新增」添加',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontSize: 12.5,
                              color: scheme.onSurfaceVariant)),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.all(8),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final e = list[i];
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(10, 8, 6, 10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(e.title,
                                        style: const TextStyle(
                                            fontSize: 13,
                                            fontWeight: FontWeight.w700)),
                                  ),
                                  IconButton(
                                    iconSize: 16,
                                    visualDensity: VisualDensity.compact,
                                    tooltip: '编辑',
                                    icon: const Icon(Icons.edit_outlined),
                                    onPressed: () => _openEntry(e),
                                  ),
                                ],
                              ),
                              Text(
                                _refEntryPreview(e),
                                maxLines:
                                    type == AppConstants.libOutline ? 40 : 6,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 12,
                                    height: 1.55,
                                    color: scheme.onSurfaceVariant),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Padding(
            padding: const EdgeInsets.all(8),
            child: SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () async {
                  if (type == AppConstants.libCharacter ||
                      type == AppConstants.libWorld) {
                    await _editEntryCard(type);
                  } else {
                    await _addEntry(type, '新增${tab.$1}');
                  }
                },
                icon: const Icon(Icons.add, size: 18),
                label: Text('新增${tab.$1}'),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _toggleAiFloat() async {
    if (_aiFloat) {
      setState(() => _aiFloat = false);
      return;
    }
    final store = context.read<AiConversationStore>();
    if (!store.loaded) await store.load();
    if (store.active == null) store.newConversation();
    if (mounted) setState(() => _aiFloat = true);
  }

  void _scrollRefTabs(double delta) {
    if (!_refTabScroll.hasClients) return;
    final max = _refTabScroll.position.maxScrollExtent;
    final target =
        (_refTabScroll.offset + delta).clamp(0.0, max).toDouble();
    _refTabScroll.animateTo(target,
        duration: const Duration(milliseconds: 160), curve: Curves.easeOut);
  }

  String _refEntryPreview(LibraryEntry e) {
    final c = e.content.trim();
    if (c.isNotEmpty) return c;
    switch (e.type) {
      case AppConstants.libCharacter:
        return e.field('role').isEmpty ? '（未填写）' : e.field('role');
      case AppConstants.libWorld:
        return e.field('category').isEmpty ? '（未填写）' : e.field('category');
      case AppConstants.libTimeline:
        return e.field('time').isEmpty ? '（未填写）' : e.field('time');
      default:
        return '（未填写）';
    }
  }

  // ---------------- 本书设定抽屉 ----------------
  Widget _settingsDrawer(BuildContext context, Document doc) {
    final scheme = Theme.of(context).colorScheme;
    final lp = context.watch<LibraryProvider>();
    final entries = lp.forDocument(doc.id!);

    Widget section(String title, String type, {VoidCallback? onAdd}) {
      final list = entries.where((e) => e.type == type).toList();
      return Padding(
        padding: const EdgeInsets.only(bottom: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text(title,
                    style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface)),
                const SizedBox(width: 6),
                Text('${list.length}',
                    style: TextStyle(
                        fontSize: 12, color: scheme.onSurfaceVariant)),
                const Spacer(),
                if (onAdd != null)
                  IconButton(
                    iconSize: 18,
                    tooltip: '新增$title',
                    icon: const Icon(Icons.add),
                    onPressed: onAdd,
                  ),
              ],
            ),
            if (list.isEmpty)
              Text('暂无', style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant))
            else
              ...list.map((e) => Card(
                    margin: const EdgeInsets.only(bottom: 6),
                    child: ListTile(
                      dense: true,
                      onTap: () => _openEntry(e),
                      title: Text(e.title,
                          style: const TextStyle(
                              fontSize: 13.5, fontWeight: FontWeight.w600)),
                      subtitle: Text(
                          e.type == AppConstants.libCharacter &&
                                  e.field('role').isNotEmpty
                              ? '${e.field('role')} · ${TextUtils.excerpt(e.content, length: 50)}'
                              : TextUtils.excerpt(e.content, length: 60),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12)),
                      trailing: PopupMenuButton<String>(
                        iconSize: 18,
                        padding: EdgeInsets.zero,
                        onSelected: (v) async {
                          final navigator = Navigator.of(context);
                          final dp = context.read<DocumentProvider>();
                          if (v == 'edit') await _editEntryCard(e.type, entry: e);
                          if (v == 'delete') await lp.delete(e);
                          if (v == 'insert') {
                            navigator.pop();
                            await Future<void>.delayed(
                                const Duration(milliseconds: 180));
                            if (!mounted) return;
                            _applyToContent(e.content.trim().isEmpty
                                ? e.title
                                : '${e.title}\n${e.content}');
                            _toast('已插入到正文光标处');
                          }
                          if (v == 'to_chapter') {
                            navigator.pop();
                            await Future<void>.delayed(
                                const Duration(milliseconds: 180));
                            if (!mounted) return;
                            await _flushTitle();
                            if (_dirty) await _doSave();
                            if (!mounted) return;
                            await dp.addChapter(
                                title: e.title,
                                volumeId: dp.volumes.isNotEmpty
                                    ? dp.volumes.first.id
                                    : null);
                            await dp.saveCurrent(e.content);
                            if (mounted) {
                              setState(_hydrateFromProvider);
                              _toast('已转为新章节《${e.title}》');
                            }
                          }
                          if (v == 'rename') {
                            if (!context.mounted) return;
                            final ctrl = TextEditingController(text: e.title);
                            final name = await showDialog<String>(
                              context: context,
                              builder: (ctx) => AlertDialog(
                                title: const Text('重命名'),
                                content: TextField(controller: ctrl),
                                actions: [
                                  TextButton(
                                      onPressed: () => Navigator.pop(ctx),
                                      child: const Text('取消')),
                                  FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(ctx, ctrl.text),
                                      child: const Text('确定')),
                                ],
                              ),
                            );
                            if (name != null && name.trim().isNotEmpty) {
                              await lp.update(e.copyWith(title: name.trim()));
                            }
                          }
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('编辑')),
                          PopupMenuItem(
                              value: 'insert', child: Text('插入到正文光标处')),
                          PopupMenuItem(
                              value: 'to_chapter', child: Text('转为新章节')),
                          PopupMenuDivider(),
                          PopupMenuItem(value: 'rename', child: Text('重命名')),
                          PopupMenuItem(value: 'delete', child: Text('删除')),
                        ],
                      ),
                    ),
                  )),
          ],
        ),
      );
    }

    return Drawer(
      width: MediaQuery.sizeOf(context).width < 420
          ? MediaQuery.sizeOf(context).width * 0.9
          : 380,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 24, 18, 30),
        children: [
          Row(
            children: [
              Text('本书设定',
                  style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface)),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _bookMetaCard(context, doc),
          const SizedBox(height: 14),
          section('人物', AppConstants.libCharacter,
              onAdd: () => _editEntryCard(AppConstants.libCharacter)),
          section('世界观', AppConstants.libWorld,
              onAdd: () => _editEntryCard(AppConstants.libWorld)),
          section('大纲', AppConstants.libOutline,
              onAdd: () => _addEntry(AppConstants.libOutline, '新增大纲',
                  hint: '手写大纲内容')),
          section('灵感', AppConstants.libInspiration,
              onAdd: () => _addEntry(AppConstants.libInspiration, '灵感速记',
                  hint: '随手记下的灵感')),
          const Divider(),
          const SizedBox(height: 8),
          Text('引用全局资料库',
              style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface)),
          const SizedBox(height: 6),
          Builder(builder: (context) {
            final lp = context.watch<LibraryProvider>();
            final globals = lp.globals();
            if (globals.isEmpty) {
              return Text('全局资料库暂无可引用条目',
                  style: TextStyle(
                      fontSize: 12.5, color: scheme.onSurfaceVariant));
            }
            return Wrap(
              spacing: 6,
              runSpacing: 6,
              children: globals
                  .map((e) => ActionChip(
                        avatar: const Icon(Icons.copy_all, size: 15),
                        label: Text(e.title,
                            style: const TextStyle(fontSize: 12.5)),
                        onPressed: () async {
                          await lp.copyToDocument(e, doc.id!);
                          if (mounted) _toast('已复制到本书');
                        },
                      ))
                  .toList(),
            );
          }),
        ],
      ),
    );
  }

  Widget _bookMetaCard(BuildContext context, Document doc) {
    final scheme = Theme.of(context).colorScheme;
    final p = context.read<DocumentProvider>();
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('基本信息',
                style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface)),
            const SizedBox(height: 10),
            Text('简介：${doc.summary.isEmpty ? '（未填写）' : doc.summary}',
                style: TextStyle(
                    fontSize: 12.5, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 10),
            Text('题材',
                style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurfaceVariant)),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (final g in AppConstants.novelGenres)
                  ChoiceChip(
                    label: Text(g, style: const TextStyle(fontSize: 12)),
                    selected: doc.genre == g,
                    onSelected: (_) async {
                      final updated = doc.copyWith(genre: g);
                      await p.updateMeta(updated);
                      if (!mounted) return;
                      setState(() {
                        if (p.current?.id == updated.id) {
                          _doc = p.current;
                        }
                      });
                    },
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Text(
                '状态：${doc.status == AppConstants.statusSerial ? '连载中' : doc.status == AppConstants.statusCompleted ? '已完结' : '筹备中'}　'
                '目标：${doc.targetWords > 0 ? '${doc.targetWords} 字' : '未设置'}',
                style: TextStyle(
                    fontSize: 12.5, color: scheme.onSurfaceVariant)),
            const SizedBox(height: 4),
            Row(
              children: [
                Text('每日目标：',
                    style: TextStyle(
                        fontSize: 12.5, color: scheme.onSurfaceVariant)),
                SizedBox(
                  width: 90,
                  child: TextFormField(
                    initialValue: doc.dailyGoal > 0 ? '${doc.dailyGoal}' : '',
                    key: ValueKey('daily-${doc.id}-${doc.dailyGoal}'),
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                        isDense: true, hintText: '0=不设'),
                    onFieldSubmitted: (v) async {
                      final goal = int.tryParse(v.trim()) ?? 0;
                      final updated = doc.copyWith(dailyGoal: goal);
                      await p.updateMeta(updated);
                      if (!mounted) return;
                      setState(() {
                        if (p.current?.id == updated.id) {
                          _doc = p.current;
                        }
                      });
                    },
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _addEntry(String type, String title, {String hint = ''}) async {
    final ctrl = TextEditingController();
    final content = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              decoration: InputDecoration(labelText: '名称', hintText: hint),
            ),
          ],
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
    if (content == null || content.trim().isEmpty || !mounted) return;
    final lp = context.read<LibraryProvider>();
    await lp.create(
      type: type,
      title: content.trim(),
      documentId: _doc?.id,
    );
    if (mounted) setState(() {});
  }

  /// 点击条目：人物/世界观用结构卡片，大纲/灵感用纯文本编辑器
  Future<void> _openEntry(LibraryEntry e) async {
    if (e.type == AppConstants.libCharacter ||
        e.type == AppConstants.libWorld) {
      await _editEntryCard(e.type, entry: e);
    } else {
      await _editPlainEntry(e);
    }
  }

  /// 大纲 / 灵感：标题 + 多行内容直接编辑
  Future<void> _editPlainEntry(LibraryEntry e) async {
    final isOutline = e.type == AppConstants.libOutline;
    final titleCtrl = TextEditingController(text: e.title);
    final contentCtrl = TextEditingController(text: e.content);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isOutline ? '本书大纲' : '灵感 / 素材'),
        content: SizedBox(
          width: AppLayout.dialogWidth(context, 560),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: InputDecoration(
                      labelText: '标题',
                      hintText: isOutline ? '如：全书大纲 / 第一卷主线' : '灵感标题'),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: contentCtrl,
                  minLines: 8,
                  maxLines: 18,
                  decoration: InputDecoration(
                    labelText: isOutline ? '大纲内容（故事脉络）' : '内容',
                    hintText: isOutline
                        ? '写下整本书的走向、主线与关键转折…'
                        : '随手记录…',
                    alignLabelWithHint: true,
                  ),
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
    );
    if (ok != true || !mounted) {
      titleCtrl.dispose();
      contentCtrl.dispose();
      return;
    }
    final lp = context.read<LibraryProvider>();
    final title =
        titleCtrl.text.trim().isEmpty ? e.title : titleCtrl.text.trim();
    await lp.update(e.copyWith(title: title, content: contentCtrl.text));
    titleCtrl.dispose();
    contentCtrl.dispose();
    if (mounted) {
      _toast('已保存');
      setState(() {});
    }
  }

  // ---------------- 结构化人设 / 世界观卡片编辑（功能 4A / 5A） ----------------
  Future<void> _editEntryCard(String type, {LibraryEntry? entry}) async {
    final isChar = type == AppConstants.libCharacter;
    final titleCtrl = TextEditingController(text: entry?.title ?? '');
    final contentCtrl = TextEditingController(text: entry?.content ?? '');
    // 字段定义：(key, label, hint)
    final defs = isChar
        ? const [
            ('role', '角色定位', '主角 / 配角 / 反派'),
            ('gender', '性别', ''),
            ('age', '年龄', ''),
            ('appearance', '外貌', ''),
            ('personality', '性格', ''),
            ('relationships', '人物关系', '与其他人物的关系'),
          ]
        : const [
            ('category', '分类', '地理 / 势力 / 规则 / 历史'),
            ('keywords', '关键词', ''),
          ];
    final ctrls = <String, TextEditingController>{
      for (final d in defs) d.$1: TextEditingController(text: entry?.field(d.$1) ?? '')
    };

    var aiBusy = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(entry == null
              ? (isChar ? '新增人物' : '新增世界观')
              : (isChar ? '编辑人物' : '编辑世界观')),
          content: SizedBox(
            width: AppLayout.dialogWidth(context, 460),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Spacer(),
                      TextButton.icon(
                        onPressed: aiBusy
                            ? null
                            : () async {
                                final name = titleCtrl.text.trim();
                                if (name.isEmpty) {
                                  _toast(isChar ? '请先填写姓名' : '请先填写名称');
                                  return;
                                }
                                setD(() => aiBusy = true);
                                try {
                                  final result = await _ai.run(
                                    action:
                                        isChar ? 'character_card' : 'world_card',
                                    text: name,
                                    context: _bookContext(compact: true),
                                  );
                                  if (!ctx.mounted) return;
                                  _applyCardResult(
                                      result, defs, ctrls, contentCtrl);
                                  setD(() => aiBusy = false);
                                  _toast('AI 已生成，可继续修改');
                                } catch (e) {
                                  if (!ctx.mounted) return;
                                  setD(() => aiBusy = false);
                                  _toast(e is AiException
                                      ? e.message
                                      : 'AI 生成失败');
                                }
                              },
                        icon: aiBusy
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2))
                            : const Icon(Icons.auto_awesome, size: 18),
                        label: Text(aiBusy ? '生成中…' : 'AI 生成'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  TextField(
                    controller: titleCtrl,
                    autofocus: true,
                    decoration: InputDecoration(
                        labelText: isChar ? '姓名' : '名称',
                        isDense: true),
                  ),
                  const SizedBox(height: 12),
                  for (final d in defs) ...[
                    TextField(
                      controller: ctrls[d.$1],
                      decoration: InputDecoration(
                          labelText: d.$2,
                          hintText: d.$3.isEmpty ? null : d.$3,
                          isDense: true),
                    ),
                    const SizedBox(height: 12),
                  ],
                  TextField(
                    controller: contentCtrl,
                    maxLines: 4,
                    decoration: InputDecoration(
                        labelText: isChar ? '人物简介' : '详细设定',
                        hintText: '补充描述…',
                        isDense: true),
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
    if (ok != true || !mounted) {
      for (final c in ctrls.values) {
        c.dispose();
      }
      titleCtrl.dispose();
      contentCtrl.dispose();
      return;
    }
    final title = titleCtrl.text.trim();
    if (title.isEmpty) {
      _toast(isChar ? '姓名不能为空' : '名称不能为空');
      for (final c in ctrls.values) {
        c.dispose();
      }
      titleCtrl.dispose();
      contentCtrl.dispose();
      return;
    }
    final fields = <String, dynamic>{
      for (final d in defs)
        if (ctrls[d.$1]!.text.trim().isNotEmpty)
          d.$1: ctrls[d.$1]!.text.trim(),
    };
    final lp = context.read<LibraryProvider>();
    if (entry == null) {
      await lp.create(
        type: type,
        title: title,
        content: contentCtrl.text.trim(),
        fields: fields,
        documentId: _doc?.id,
      );
    } else {
      await lp.update(entry.copyWith(
        title: title,
        content: contentCtrl.text.trim(),
        fields: fields,
      ));
    }
    for (final c in ctrls.values) {
      c.dispose();
    }
    titleCtrl.dispose();
    contentCtrl.dispose();
    if (mounted) {
      setState(() {});
      _toast(entry == null ? '已新增' : '已更新');
    }
  }

  /// 解析 AI 生成的「字段：内容」文本，回填到卡片输入框（功能 4A / 5A）
  void _applyCardResult(
    String result,
    List<(String, String, String)> defs,
    Map<String, TextEditingController> ctrls,
    TextEditingController contentCtrl,
  ) {
    // 标签 → 字段 key
    final labelToKey = {for (final d in defs) d.$2: d.$1};
    const contentLabels = ['简介', '详细设定', '描述', '详细描述'];
    final bufContent = StringBuffer();
    String? curKey;
    var collectingContent = false;
    for (final raw in result.split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) continue;
      // 去掉 markdown 列表符号
      final clean = line.replaceFirst(RegExp(r'^[-*#\d.、\s]+'), '');
      final idx = clean.indexOf('：');
      final idx2 = clean.indexOf(':');
      final sep = idx >= 0 ? idx : idx2;
      if (sep > 0 && sep <= 8) {
        final label = clean.substring(0, sep).trim();
        final value = clean.substring(sep + 1).trim();
        final key = labelToKey[label];
        if (key != null) {
          ctrls[key]?.text = value;
          curKey = key;
          collectingContent = false;
          continue;
        }
        for (final cl in contentLabels) {
          if (label == cl) {
            bufContent.write(value);
            collectingContent = true;
            curKey = null;
            break;
          }
        }
        if (collectingContent) continue;
      }
      // 续行
      if (collectingContent) {
        if (bufContent.isNotEmpty) bufContent.write('\n');
        bufContent.write(line);
      } else if (curKey != null && ctrls[curKey]!.text.isNotEmpty) {
        ctrls[curKey]!.text = '${ctrls[curKey]!.text} $line';
      } else {
        // 无字段格式：整体作为详细设定兜底
        if (bufContent.isNotEmpty) bufContent.write('\n');
        bufContent.write(line);
      }
    }
    if (bufContent.isNotEmpty) {
      contentCtrl.text = bufContent.toString();
    }
  }
}

/// 批量写作进度（功能 6A）
class BatchProgress {
  final int done;
  final int total;
  final String current;
  const BatchProgress(this.done, this.total, this.current);
}

/// 一致性检查问题卡片（功能 7A）
class ConsistencyIssue {
  final String? chapterRef;
  final String? snippet;
  final String? problem;
  final String? suggestion;
  final int? chapterId;
  final String? raw; // 无法结构化解析时的原始行
  const ConsistencyIssue({
    this.chapterRef,
    this.snippet,
    this.problem,
    this.suggestion,
    this.chapterId,
    this.raw,
  });
}

// ---------------- §26-3 全局快捷键 ----------------
class _SaveIntent extends Intent {
  const _SaveIntent();
}

class _FindIntent extends Intent {
  const _FindIntent();
}

class _ContinueIntent extends Intent {
  const _ContinueIntent();
}
