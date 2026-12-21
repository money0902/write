import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/responsive/app_layout.dart';
import '../../data/models/document.dart';
import '../../data/services/ai_service.dart';
import '../../providers/document_provider.dart';
import '../../providers/library_provider.dart';

class OutlineExtractPage extends StatefulWidget {
  const OutlineExtractPage({super.key});

  @override
  State<OutlineExtractPage> createState() => _OutlineExtractPageState();
}

class _OutlineExtractPageState extends State<OutlineExtractPage> {
  static const _ai = AiService();
  final _resultCtrl = TextEditingController();
  Document? _selected;
  String _fullText = '';
  bool _busy = false;

  @override
  void dispose() {
    _resultCtrl.dispose();
    super.dispose();
  }

  Future<void> _selectDoc(Document? d) async {
    setState(() {
      _selected = d;
      _fullText = '';
    });
    if (d == null) return;
    final t = await context.read<DocumentProvider>().fullTextOf(d);
    if (mounted) setState(() => _fullText = t);
  }

  Future<void> _extract() async {
    final doc = _selected;
    if (doc == null) {
      _toast('请先选择一篇文稿');
      return;
    }
    final text =
        (_fullText.isEmpty ? doc.content : _fullText).trim();
    if (text.isEmpty) {
      _toast('该文稿内容为空，无法提取大纲');
      return;
    }
    setState(() {
      _busy = true;
      _resultCtrl.text = '';
    });
    try {
      await for (final chunk in _ai.stream(
        action: 'extract_outline',
        text: text,
        instruction: '请提取以下文章的大纲：',
      )) {
        if (!mounted) break;
        setState(() => _resultCtrl.text = _resultCtrl.text + chunk);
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
    final type = await _pickType();
    if (type == null || !mounted) return;
    final base = _selected?.title ?? '大纲';
    await context.read<LibraryProvider>().create(
          type: type,
          title: '《$base》大纲',
          content: text,
        );
    if (mounted) _toast('已保存到设定资料库');
  }

  Future<String?> _pickType() async {
    const options = {
      AppConstants.libInspiration: '灵感本 / 素材库',
      AppConstants.libWorld: '世界观设定集',
      AppConstants.libTimeline: '剧情时间线',
    };
    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('保存到'),
        children: options.entries
            .map((e) => SimpleDialogOption(
                  onPressed: () => Navigator.pop(ctx, e.key),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Text(e.value),
                  ),
                ))
            .toList(),
      ),
    );
  }

  void _toast(String msg) =>
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final docs = context
        .watch<DocumentProvider>()
        .documents
        .where((d) => !d.isDeleted)
        .toList();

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
              Text('本章大纲提取',
                  style: TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      color: scheme.onSurface)),
            ],
          ),
          const SizedBox(height: 16),
          Expanded(
            child: AppLayout.isPhone(context)
                // 手机：选择区在上、结果在下，纵向滚动。
                ? ListView(
                    children: [
                      _form(scheme, docs),
                      const SizedBox(height: 16),
                      SizedBox(height: 420, child: _resultPanel(scheme)),
                    ],
                  )
                : Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      SizedBox(width: 340, child: _form(scheme, docs)),
                      const SizedBox(width: 20),
                      Expanded(child: _resultPanel(scheme)),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  Widget _form(ColorScheme scheme, List<Document> docs) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('选择文稿',
            style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
                color: scheme.onSurface)),
        const SizedBox(height: 10),
        DropdownButtonFormField<Document>(
          initialValue: _selected,
          isExpanded: true,
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.article_outlined),
          ),
          hint: const Text('请选择文稿'),
          items: docs
              .map((d) => DropdownMenuItem(
                    value: d,
                    child: Text(d.title, overflow: TextOverflow.ellipsis),
                  ))
              .toList(),
          onChanged: _selectDoc,
        ),
        const SizedBox(height: 16),
        if (_selected != null)
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('内容预览',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: scheme.primary)),
                const SizedBox(height: 6),
                Text(
                  (_fullText.isEmpty ? _selected!.content : _fullText)
                          .trim()
                          .isEmpty
                      ? '（该文稿暂无正文内容）'
                      : (_fullText.isEmpty
                              ? _selected!.content
                              : _fullText)
                          .trim(),
                  maxLines: 6,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12.5,
                      height: 1.6,
                      color: scheme.onSurfaceVariant),
                ),
              ],
            ),
          ),
        if (AppLayout.isPhone(context))
          const SizedBox(height: 18)
        else
          const Spacer(),
        SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton.icon(
            onPressed: _busy ? null : _extract,
            icon: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.list_alt),
            label: Text(_busy ? '提取中…' : '提取大纲'),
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
                Icon(Icons.list_alt, size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Text('提取结果',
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
                  label: const Text('保存'),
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
                      child: Text('选择文稿后点击「提取大纲」',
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
