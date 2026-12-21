import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/responsive/app_layout.dart';
import '../../data/services/ai_service.dart';
import '../../providers/library_provider.dart';

class NameGeneratorPage extends StatefulWidget {
  const NameGeneratorPage({super.key});

  @override
  State<NameGeneratorPage> createState() => _NameGeneratorPageState();
}

class _NameGeneratorPageState extends State<NameGeneratorPage> {
  static const _ai = AiService();
  final _reqCtrl = TextEditingController();
  final _resultCtrl = TextEditingController();
  bool _busy = false;

  static const _presets = [
    '仙侠人名，男女各 5 个',
    '现代都市人名 8 个',
    '西方奇幻人名 8 个',
    '地名 / 城池名 8 个',
    '宗门 / 门派名 8 个',
    '功法 / 法宝名 8 个',
    '章节名 6 个',
  ];

  @override
  void dispose() {
    _reqCtrl.dispose();
    _resultCtrl.dispose();
    super.dispose();
  }

  Future<void> _generate() async {
    final req = _reqCtrl.text.trim();
    if (req.isEmpty) {
      _toast('请先描述起名需求');
      return;
    }
    setState(() {
      _busy = true;
      _resultCtrl.text = '';
    });
    try {
      await for (final chunk in _ai.stream(
        action: 'naming',
        text: req,
        instruction: '请根据以下需求生成名称：',
      )) {
        if (!mounted) break;
        setState(() {
          _resultCtrl.text = _resultCtrl.text + chunk;
        });
      }
    } on AiException catch (e) {
      if (mounted) _toast(e.message);
    } catch (e) {
      if (mounted) _toast('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveToLibrary() async {
    final text = _resultCtrl.text.trim();
    if (text.isEmpty) {
      _toast('暂无可保存的内容');
      return;
    }
    final title = _reqCtrl.text.trim().isEmpty ? '起名结果' : _reqCtrl.text.trim();
    await context.read<LibraryProvider>().create(
          type: AppConstants.libInspiration,
          title: title,
          content: text,
        );
    if (mounted) _toast('已保存到「灵感本」');
  }

  void _toast(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: AppLayout.isPhone(context)
          ? const EdgeInsets.fromLTRB(16, 12, 16, 12)
          : const EdgeInsets.fromLTRB(24, 20, 24, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back),
                tooltip: '返回',
              ),
              const SizedBox(width: 4),
              Text('随机起名器',
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface)),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: AppLayout.isPhone(context)
                // 手机：表单在上、结果在下，纵向滚动。
                ? ListView(
                    children: [
                      _form(scheme),
                      const SizedBox(height: 16),
                      SizedBox(height: 420, child: _resultPanel(scheme)),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 340, child: _form(scheme)),
                      const SizedBox(width: 20),
                      Expanded(child: _resultPanel(scheme)),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _form(ColorScheme scheme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('起名需求',
            style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface)),
        const SizedBox(height: 10),
        TextField(
          controller: _reqCtrl,
          minLines: 3,
          maxLines: 5,
          decoration: const InputDecoration(
            hintText: '例如：为玄幻小说生成 5 个女主角名字，气质清冷',
          ),
        ),
        const SizedBox(height: 14),
        Text('快捷模板',
            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _presets
              .map((p) => ActionChip(
                    label: Text(p, style: const TextStyle(fontSize: 12)),
                    onPressed: () => setState(() => _reqCtrl.text = p),
                  ))
              .toList(),
        ),
        if (AppLayout.isPhone(context))
          const SizedBox(height: 18)
        else
          const Spacer(),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton.icon(
            onPressed: _busy ? null : _generate,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.casino_outlined),
            label: Text(_busy ? '生成中…' : '生成名称'),
          ),
        ),
      ],
    );
  }

  Widget _resultPanel(ColorScheme scheme) {
    return Container(
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 10, 10),
            child: Row(
              children: [
                Icon(Icons.auto_awesome, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text('生成结果',
                    style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface)),
                const Spacer(),
                TextButton.icon(
                  onPressed: _resultCtrl.text.trim().isEmpty
                      ? null
                      : () {
                          Clipboard.setData(
                              ClipboardData(text: _resultCtrl.text));
                          _toast('已复制');
                        },
                  icon: const Icon(Icons.copy, size: 16),
                  label: const Text('复制'),
                ),
                TextButton.icon(
                  onPressed: _resultCtrl.text.trim().isEmpty
                      ? null
                      : _saveToLibrary,
                  icon: const Icon(Icons.bookmark_add_outlined, size: 16),
                  label: const Text('存到灵感本'),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: _resultCtrl.text.trim().isEmpty
                  ? Center(
                      child: Text('填写需求后点击「生成名称」',
                          style: TextStyle(
                              fontSize: 13, color: scheme.onSurfaceVariant)),
                    )
                  : SingleChildScrollView(
                      child: SelectableText(_resultCtrl.text,
                          style: const TextStyle(fontSize: 14, height: 1.8)),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}
