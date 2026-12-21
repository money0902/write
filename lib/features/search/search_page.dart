import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/responsive/app_layout.dart';
import '../../data/models/document.dart';
import '../../data/models/library_entry.dart';
import '../../providers/document_provider.dart';
import '../../providers/library_provider.dart';

/// 全文搜索：跨「文稿标题/简介」「章节正文」「设定资料库」统一检索并跳转。
class SearchPage extends StatefulWidget {
  const SearchPage({super.key});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _ChapterHit {
  final int chapterId;
  final String chapterTitle;
  final int documentId;
  final String documentTitle;
  final String content;
  /// 关键词在该章正文中的首次出现位置（-1 表示未命中），
  /// 跳转后工作台据此把光标与滚动定位到匹配处（§26-6）。
  final int matchOffset;
  _ChapterHit(this.chapterId, this.chapterTitle, this.documentId,
      this.documentTitle, this.content, this.matchOffset);
}

class _SearchPageState extends State<SearchPage> {
  final _ctrl = TextEditingController();
  Timer? _debounce;
  bool _searching = false;
  String _kw = '';

  List<Document> _docs = [];
  List<_ChapterHit> _chapters = [];
  List<LibraryEntry> _entries = [];

  @override
  void dispose() {
    _debounce?.cancel();
    _ctrl.dispose();
    super.dispose();
  }

  void _onChanged(String v) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () => _run(v));
  }

  Future<void> _run(String raw) async {
    final kw = raw.trim();
    setState(() {
      _kw = kw;
      _searching = kw.isNotEmpty;
    });
    if (kw.isEmpty) {
      setState(() {
        _docs = [];
        _chapters = [];
        _entries = [];
        _searching = false;
      });
      return;
    }
    final dp = context.read<DocumentProvider>();
    final lp = context.read<LibraryProvider>();
    final docs = await dp.searchDocuments(kw);
    final chRows = await dp.searchChapters(kw);
    final entries = lp.search(kw);
    if (!mounted || _kw != kw) return;
    setState(() {
      _docs = docs;
      _chapters = chRows
          .map((r) {
            final content = (r['content'] as String?) ?? '';
            return _ChapterHit(
              (r['chapter_id'] as num).toInt(),
              (r['chapter_title'] as String?) ?? '',
              (r['document_id'] as num).toInt(),
              (r['document_title'] as String?) ?? '',
              content,
              content.toLowerCase().indexOf(kw.toLowerCase()),
            );
          })
          .toList();
      _entries = entries;
      _searching = false;
    });
  }

  String _snippet(String text, String kw, {int span = 40}) {
    final idx = text.toLowerCase().indexOf(kw.toLowerCase());
    if (idx < 0) {
      return text.length <= span * 2
          ? text.replaceAll('\n', ' ')
          : '${text.substring(0, span * 2).replaceAll('\n', ' ')}…';
    }
    final start = (idx - span).clamp(0, text.length);
    final end = (idx + kw.length + span).clamp(0, text.length);
    final pre = start > 0 ? '…' : '';
    final post = end < text.length ? '…' : '';
    return '$pre${text.substring(start, end).replaceAll('\n', ' ')}$post';
  }

  Future<void> _openDoc(Document doc) async {
    final dp = context.read<DocumentProvider>();
    await dp.openDocument(doc);
    if (!mounted) return;
    if (doc.docType == AppConstants.docTypeNovel && doc.isChaptered) {
      context.go('/novel/${doc.id}');
    } else {
      context.go('/editor');
    }
  }

  Future<void> _openChapter(_ChapterHit h) async {
    final dp = context.read<DocumentProvider>();
    final doc = dp.documents
        .where((d) => d.id == h.documentId && !d.isDeleted)
        .cast<Document?>()
        .firstWhere((d) => d != null, orElse: () => null);
    if (doc == null) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('该章节所属作品已不存在')));
      }
      return;
    }
    await dp.openDocument(doc);
    if (!mounted) return;
    final buf = StringBuffer('/novel/${doc.id}?chapter=${h.chapterId}');
    // 正文命中时带上关键词与偏移，工作台定位到该处（§26-6）
    if (h.matchOffset >= 0) {
      buf.write('&q=${Uri.encodeComponent(_kw)}&off=${h.matchOffset}');
    }
    context.go(buf.toString());
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final total = _docs.length + _chapters.length + _entries.length;
    return Padding(
      padding: AppLayout.isPhone(context)
          ? const EdgeInsets.fromLTRB(16, 12, 16, 16)
          : const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('全文搜索',
              style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface)),
          const SizedBox(height: 4),
          Text('跨所有作品的标题、章节正文与设定资料库检索',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 18),
          TextField(
            controller: _ctrl,
            autofocus: true,
            onChanged: _onChanged,
            onSubmitted: _run,
            decoration: InputDecoration(
              hintText: '输入关键词，回车或输入即搜…',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _ctrl.text.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.clear),
                      onPressed: () {
                        _ctrl.clear();
                        _run('');
                      },
                    ),
            ),
          ),
          const SizedBox(height: 16),
          Expanded(child: _results(scheme, total)),
        ],
      ),
    );
  }

  Widget _results(ColorScheme scheme, int total) {
    if (_searching) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_kw.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.manage_search,
                size: 54, color: scheme.primary.withValues(alpha: 0.4)),
            const SizedBox(height: 12),
            Text('输入关键词开始搜索',
                style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)),
          ],
        ),
      );
    }
    if (total == 0) {
      return Center(
        child: Text('没有找到与「$_kw」相关的内容',
            style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)),
      );
    }
    return ListView(
      children: [
        if (_docs.isNotEmpty) ...[
          _sectionHeader(scheme, '文稿', _docs.length),
          ..._docs.map((d) => _tile(
                scheme,
                icon: Icons.article_outlined,
                title: d.title,
                subtitle: _snippet(
                        '${d.summary}\n${d.content}', _kw,
                        span: 30)
                    .trim(),
                onTap: () => _openDoc(d),
              )),
        ],
        if (_chapters.isNotEmpty) ...[
          _sectionHeader(scheme, '章节正文', _chapters.length),
          ..._chapters.map((h) => _tile(
                scheme,
                icon: Icons.menu_book_outlined,
                title: '${h.documentTitle} · ${h.chapterTitle}',
                subtitle: _snippet(h.content, _kw),
                onTap: () => _openChapter(h),
              )),
        ],
        if (_entries.isNotEmpty) ...[
          _sectionHeader(scheme, '设定资料库', _entries.length),
          ..._entries.map((e) => _tile(
                scheme,
                icon: Icons.library_books_outlined,
                title: '${e.title}（${_typeLabel(e.type)}）',
                subtitle: _snippet('${e.content} ${e.fields.values.join(' ')}', _kw),
                onTap: () => context.go('/library/${e.type}'),
              )),
        ],
        const SizedBox(height: 12),
      ],
    );
  }

  String _typeLabel(String type) {
    switch (type) {
      case AppConstants.libCharacter:
        return '人物';
      case AppConstants.libWorld:
        return '世界观';
      case AppConstants.libInspiration:
        return '灵感';
      case AppConstants.libTimeline:
        return '时间线';
      case AppConstants.libOutline:
        return '大纲';
      case AppConstants.libClue:
        return '伏笔';
      default:
        return type;
    }
  }

  Widget _sectionHeader(ColorScheme scheme, String title, int count) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 14, 4, 6),
      child: Row(
        children: [
          Text(title,
              style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: scheme.primary)),
          const SizedBox(width: 6),
          Text('$count',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _tile(
    ColorScheme scheme, {
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      child: ListTile(
        leading: Icon(icon, color: scheme.primary),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: subtitle.trim().isEmpty
            ? null
            : Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis),
        onTap: onTap,
      ),
    );
  }
}
