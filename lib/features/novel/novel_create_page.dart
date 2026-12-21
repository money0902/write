import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/responsive/app_layout.dart';
import '../../providers/document_provider.dart';

/// 新建小说向导：基本信息 → 题材与目标 → 设定 → 大纲
/// 只有书名必填，其余步骤全部可跳过（留空即不创建对应内容）。
class NovelCreatePage extends StatefulWidget {
  const NovelCreatePage({super.key});

  @override
  State<NovelCreatePage> createState() => _NovelCreatePageState();
}

class _DraftEntry {
  final nameCtrl = TextEditingController();
  final descCtrl = TextEditingController();
  void dispose() {
    nameCtrl.dispose();
    descCtrl.dispose();
  }
}

class _NovelCreatePageState extends State<NovelCreatePage> {
  final _pageCtrl = PageController();
  int _step = 0;

  final _titleCtrl = TextEditingController();
  final _summaryCtrl = TextEditingController();
  final _outlineCtrl = TextEditingController();

  String _genre = AppConstants.novelGenres.first;
  String _status = AppConstants.statusSerial;
  final _targetCtrl = TextEditingController();
  final _dailyCtrl = TextEditingController();

  final List<_DraftEntry> _characters = [_DraftEntry()];
  final List<_DraftEntry> _worlds = [_DraftEntry()];

  bool _creating = false;

  static const _steps = ['基本信息', '题材与目标', '人物与世界观', '全书大纲'];

  @override
  void dispose() {
    _pageCtrl.dispose();
    _titleCtrl.dispose();
    _summaryCtrl.dispose();
    _outlineCtrl.dispose();
    _targetCtrl.dispose();
    _dailyCtrl.dispose();
    for (final e in _characters) {
      e.dispose();
    }
    for (final e in _worlds) {
      e.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.go('/documents'),
        ),
        title: const Text('新建小说'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(46),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: AppLayout.isPhone(context)
                // 手机：步骤条横向滚动，避免 4 个步骤挤成溢出。
                ? SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        for (var i = 0; i < _steps.length; i++) ...[
                          if (i > 0) const SizedBox(width: 6),
                          _stepChip(context, i, scheme),
                        ],
                      ],
                    ),
                  )
                : Row(
                    children: [
                      for (var i = 0; i < _steps.length; i++) ...[
                        _stepChip(context, i, scheme),
                        if (i < _steps.length - 1)
                          Expanded(
                            child: Container(
                              height: 2,
                              margin:
                                  const EdgeInsets.symmetric(horizontal: 8),
                              color: i < _step
                                  ? scheme.primary
                                  : scheme.outlineVariant,
                            ),
                          ),
                      ],
                    ],
                  ),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: PageView(
            controller: _pageCtrl,
            physics: const NeverScrollableScrollPhysics(),
            children: [
              _stepBasic(scheme),
              _stepTarget(scheme),
              _stepSettings(scheme),
              _stepOutline(scheme),
            ],
          ),
        ),
      ),
      bottomNavigationBar: _bottomBar(scheme),
    );
  }

  Widget _stepChip(BuildContext context, int i, ColorScheme scheme) {
    final active = i == _step;
    final done = i < _step;
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _goto(i),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active
              ? scheme.primary.withValues(alpha: 0.14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircleAvatar(
              radius: 9,
              backgroundColor:
                  done || active ? scheme.primary : scheme.outlineVariant,
              child: Text('${i + 1}',
                  style: TextStyle(
                      fontSize: 10.5,
                      fontWeight: FontWeight.w700,
                      color: done || active
                          ? scheme.onPrimary
                          : scheme.onSurfaceVariant)),
            ),
            const SizedBox(width: 6),
            Text(_steps[i],
                style: TextStyle(
                    fontSize: 12.5,
                    fontWeight:
                        active ? FontWeight.w700 : FontWeight.w500,
                    color: active
                        ? scheme.primary
                        : scheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }

  void _goto(int i) {
    if (i < 0 || i >= _steps.length) return;
    setState(() => _step = i);
    _pageCtrl.animateToPage(i,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic);
  }

  void _next() => _goto(_step + 1);

  // ---------------- 四步内容 ----------------
  Widget _stepBasic(ColorScheme scheme) {
    return ListView(
      padding: EdgeInsets.symmetric(
          horizontal: AppLayout.isPhone(context) ? 16 : 28, vertical: 24),
      children: [
        Text('起个书名', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        Text('只有书名必填，其余都可以随时补上。',
            style: TextStyle(
                fontSize: 13, color: scheme.onSurfaceVariant)),
        const SizedBox(height: 20),
        TextField(
          controller: _titleCtrl,
          autofocus: true,
          maxLength: 60,
          decoration: const InputDecoration(
            labelText: '书名 *',
            hintText: '如：《长夜余火》',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) => _next(),
        ),
        const SizedBox(height: 18),
        TextField(
          controller: _summaryCtrl,
          maxLines: 5,
          maxLength: 500,
          decoration: const InputDecoration(
            labelText: '简介（可选）',
            hintText: '一两句话讲清楚这是一个什么故事',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
        ),
      ],
    );
  }

  Widget _stepTarget(ColorScheme scheme) {
    return ListView(
      padding: EdgeInsets.symmetric(
          horizontal: AppLayout.isPhone(context) ? 16 : 28, vertical: 24),
      children: [
        Text('题材与目标', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        Text('题材',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final g in AppConstants.novelGenres)
              ChoiceChip(
                label: Text(g),
                selected: _genre == g,
                onSelected: (_) => setState(() => _genre = g),
              ),
          ],
        ),
        const SizedBox(height: 20),
        Text('状态',
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(
                value: AppConstants.statusDraft,
                label: Text('筹备中'),
                icon: Icon(Icons.edit_note, size: 17)),
            ButtonSegment(
                value: AppConstants.statusSerial,
                label: Text('连载中'),
                icon: Icon(Icons.autorenew, size: 17)),
            ButtonSegment(
                value: AppConstants.statusCompleted,
                label: Text('已完结'),
                icon: Icon(Icons.check_circle_outline, size: 17)),
          ],
          selected: {_status},
          onSelectionChanged: (s) => setState(() => _status = s.first),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _targetCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '目标字数（可选）',
                  hintText: '如：200000',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: TextField(
                controller: _dailyCtrl,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(
                  labelText: '每日目标（可选）',
                  hintText: '如：3000',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _stepSettings(ColorScheme scheme) {
    return ListView(
      padding: EdgeInsets.symmetric(
          horizontal: AppLayout.isPhone(context) ? 16 : 28, vertical: 24),
      children: [
        Text('人物与世界观', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        Text('可以先留空，之后在工作台「本书设定」里随时补充。',
            style:
                TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
        const SizedBox(height: 18),
        _entrySection(scheme, '人物', _characters, '姓名', '身份 / 性格 / 关系'),
        const SizedBox(height: 14),
        _entrySection(scheme, '世界观', _worlds, '设定名称', '时代背景 / 势力体系 / 规则'),
      ],
    );
  }

  Widget _entrySection(ColorScheme scheme, String title,
      List<_DraftEntry> list, String nameHint, String descHint) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w700,
                    color: scheme.onSurface)),
            const SizedBox(width: 6),
            Text('${list.where((e) => e.nameCtrl.text.trim().isNotEmpty).length}',
                style:
                    TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            const Spacer(),
            TextButton.icon(
              onPressed: () =>
                  setState(() => list.add(_DraftEntry())),
              icon: const Icon(Icons.add, size: 17),
              label: Text('添加$title'),
            ),
          ],
        ),
        for (var i = 0; i < list.length; i++)
          Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 6, 10),
              child: Column(
                children: [
                  TextField(
                    controller: list[i].nameCtrl,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: nameHint,
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: list[i].descCtrl,
                    maxLines: 2,
                    decoration: InputDecoration(
                      isDense: true,
                      labelText: descHint,
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  Align(
                    alignment: Alignment.centerRight,
                    child: IconButton(
                      tooltip: '删除',
                      icon: const Icon(Icons.delete_outline, size: 18),
                      onPressed: list.length == 1
                          ? null
                          : () => setState(() {
                                list[i].dispose();
                                list.removeAt(i);
                              }),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _stepOutline(ColorScheme scheme) {
    return ListView(
      padding: EdgeInsets.symmetric(
          horizontal: AppLayout.isPhone(context) ? 16 : 28, vertical: 24),
      children: [
        Text('全书大纲', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 6),
        Text('留空即可跳过。之后在工作台也能一键让 AI 生成大纲。',
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
        const SizedBox(height: 18),
        TextField(
          controller: _outlineCtrl,
          maxLines: 12,
          decoration: const InputDecoration(
            hintText:
                '主线：…\n第一卷：…\n第二卷：…\n\n也可以只写一句话：\n少年…最终…',
            border: OutlineInputBorder(),
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Icon(Icons.lightbulb_outline,
                size: 16, color: scheme.primary),
            const SizedBox(width: 6),
            Expanded(
              child: Text('大纲写得越清楚，「按大纲写本章」的效果越好。',
                  style:
                      TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
            ),
          ],
        ),
      ],
    );
  }

  // ---------------- 底栏 ----------------
  Widget _bottomBar(ColorScheme scheme) {
    final last = _step == _steps.length - 1;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: scheme.outlineVariant)),
        ),
        child: Row(
          children: [
            if (_step > 0)
              OutlinedButton.icon(
                onPressed: () => _goto(_step - 1),
                icon: const Icon(Icons.chevron_left, size: 18),
                label: const Text('上一步'),
              )
            else
              TextButton(
                onPressed: () => context.go('/documents'),
                child: const Text('取消'),
              ),
            const Spacer(),
            if (!last)
              FilledButton.icon(
                onPressed: () => _goto(_step + 1),
                label: const Text('下一步'),
                icon: const Icon(Icons.chevron_right, size: 18),
              )
            else
              FilledButton.icon(
                onPressed: _creating
                    ? null
                    : () async {
                        if (_titleCtrl.text.trim().isEmpty) {
                          _toast('请先填写书名');
                          _goto(0);
                          return;
                        }
                        await _create();
                      },
                icon: _creating
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.menu_book_outlined, size: 18),
                label: Text(_creating ? '创建中…' : '创建并开始写作'),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _create() async {
    setState(() => _creating = true);
    try {
      final p = context.read<DocumentProvider>();
      final characters = <Map<String, String>>[
        for (final e in _characters)
          if (e.nameCtrl.text.trim().isNotEmpty)
            {
              'name': e.nameCtrl.text.trim(),
              'desc': e.descCtrl.text.trim(),
            },
      ];
      final worlds = <Map<String, String>>[
        for (final e in _worlds)
          if (e.nameCtrl.text.trim().isNotEmpty)
            {
              'name': e.nameCtrl.text.trim(),
              'content': e.descCtrl.text.trim(),
            },
      ];
      final outline = _outlineCtrl.text.trim();
      final doc = await p.createNovel(
        title: _titleCtrl.text.trim(),
        genre: _genre,
        status: _status,
        targetWords: int.tryParse(_targetCtrl.text.trim()) ?? 0,
        dailyGoal: int.tryParse(_dailyCtrl.text.trim()) ?? 0,
        summary: _summaryCtrl.text.trim(),
        characters: characters,
        worlds: worlds,
        outline:
            outline.isEmpty ? null : {'raw': outline, 'content': outline},
      );
      if (!mounted) return;
      context.go('/novel/${doc.id}');
      _toast('《${doc.title}》已创建');
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(msg)));
  }
}
