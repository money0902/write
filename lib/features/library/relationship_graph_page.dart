import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/responsive/app_layout.dart';
import '../../data/models/library_entry.dart';
import '../../providers/document_provider.dart';
import '../../providers/library_provider.dart';

/// 角色关系图谱：把人物卡里「人物关系 / 简介」中出现的其它角色名解析成连线，
/// 用环形布局画出关系网。点击节点查看该角色详情并高亮其连线。
class RelationshipGraphPage extends StatefulWidget {
  const RelationshipGraphPage({super.key});

  @override
  State<RelationshipGraphPage> createState() => _RelationshipGraphPageState();
}

class _GraphEdge {
  final int a;
  final int b;
  const _GraphEdge(this.a, this.b);
}

class _RelationshipGraphPageState extends State<RelationshipGraphPage> {
  int? _scopeDocId; // null = 全部
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final lp = context.watch<LibraryProvider>();
    final dp = context.watch<DocumentProvider>();

    final all = <LibraryEntry>[
      ...lp.globals(type: AppConstants.libCharacter),
      ...dp.documents.where((d) => !d.isDeleted).expand(
          (d) => lp.forDocument(d.id!, type: AppConstants.libCharacter)),
    ];
    final scoped = _scopeDocId == null
        ? all
        : all.where((e) => e.documentId == _scopeDocId).toList();

    final edges = _buildEdges(scoped);

    return Padding(
      padding: AppLayout.isPhone(context)
          ? const EdgeInsets.fromLTRB(16, 12, 16, 16)
          : const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text('角色关系图谱',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                        fontSize: AppLayout.isPhone(context) ? 22 : 24,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface)),
              ),
              const Spacer(),
              _scopeSelector(scheme, dp, all),
            ],
          ),
          const SizedBox(height: 4),
          Text('依据人物卡中的「人物关系 / 简介」自动连线；点击节点查看资料',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 16),
          Expanded(
            child: scoped.isEmpty
                ? _empty(scheme)
                : (AppLayout.isPhone(context)
                    // 手机：图谱在上，选中详情在下，避免 280px 侧栏压扁画布。
                    ? Column(
                        children: [
                          Expanded(
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: _canvas(scheme, scoped, edges),
                              ),
                            ),
                          ),
                          if (_selected != null) ...[
                            const SizedBox(height: 10),
                            SizedBox(
                              height: 220,
                              child:
                                  _detail(scheme, scoped[_selected!], scoped),
                            ),
                          ],
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(8),
                                child: _canvas(scheme, scoped, edges),
                              ),
                            ),
                          ),
                          if (_selected != null) ...[
                            const SizedBox(width: 16),
                            SizedBox(
                                width: 280,
                                child:
                                    _detail(scheme, scoped[_selected!], scoped)),
                          ],
                        ],
                      )),
          ),
        ],
      ),
    );
  }

  Widget _scopeSelector(
      ColorScheme scheme, DocumentProvider dp, List<LibraryEntry> all) {
    final docIds = <int>{
      for (final e in all)
        if (e.documentId != null) e.documentId!,
    };
    final options = dp.documents
        .where((d) => !d.isDeleted && docIds.contains(d.id))
        .toList();
    return SizedBox(
      width: 200,
      child: DropdownButtonFormField<int?>(
        initialValue: _scopeDocId,
        isDense: true,
        decoration: const InputDecoration(
            labelText: '范围', isDense: true, border: OutlineInputBorder()),
        items: [
          const DropdownMenuItem<int?>(value: null, child: Text('全部作品')),
          ...options.map((d) => DropdownMenuItem<int?>(
              value: d.id, child: Text(d.title, overflow: TextOverflow.ellipsis))),
        ],
        onChanged: (v) => setState(() {
          _scopeDocId = v;
          _selected = null;
        }),
      ),
    );
  }

  Widget _empty(ColorScheme scheme) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.hub_outlined,
              size: 54, color: scheme.primary.withValues(alpha: 0.4)),
          const SizedBox(height: 12),
          Text('还没有人物卡，先去「人物角色卡」添加角色',
              style: TextStyle(fontSize: 14, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _canvas(ColorScheme scheme, List<LibraryEntry> nodes, List<_GraphEdge> edges) {
    return LayoutBuilder(
      builder: (context, c) {
        final positions = _layout(nodes.length, Size(c.maxWidth, c.maxHeight));
        return GestureDetector(
          onTapUp: (d) {
            final hit = _hitTest(positions, d.localPosition);
            setState(() => _selected = hit);
          },
          child: CustomPaint(
            size: Size(c.maxWidth, c.maxHeight),
            painter: _GraphPainter(
              positions: positions,
              labels: nodes.map((e) => e.title).toList(),
              edges: edges,
              selected: _selected,
              scheme: scheme,
            ),
          ),
        );
      },
    );
  }

  Widget _detail(ColorScheme scheme, LibraryEntry e, List<LibraryEntry> nodes) {
    final rel = e.field('relationships');
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.person_outline, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(e.title,
                      style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface)),
                ),
                IconButton(
                  tooltip: '关闭',
                  iconSize: 18,
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() => _selected = null),
                ),
              ],
            ),
            Divider(color: scheme.outlineVariant),
            Expanded(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _kv(scheme, '定位', e.field('role')),
                    _kv(scheme, '性别', e.field('gender')),
                    _kv(scheme, '年龄', e.field('age')),
                    _kv(scheme, '外貌', e.field('appearance')),
                    _kv(scheme, '性格', e.field('personality')),
                    _kv(scheme, '关系', rel),
                    if (e.content.trim().isNotEmpty)
                      _kv(scheme, '简介', e.content.trim()),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _kv(ColorScheme scheme, String k, String v) {
    if (v.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(k,
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: scheme.primary)),
          const SizedBox(height: 3),
          Text(v,
              style: TextStyle(
                  fontSize: 13, height: 1.5, color: scheme.onSurface)),
        ],
      ),
    );
  }

  List<_GraphEdge> _buildEdges(List<LibraryEntry> nodes) {
    final result = <_GraphEdge>[];
    final seen = <String>{};
    for (var i = 0; i < nodes.length; i++) {
      final text = '${nodes[i].field('relationships')} ${nodes[i].content}';
      for (var j = 0; j < nodes.length; j++) {
        if (i == j) continue;
        final name = nodes[j].title.trim();
        if (name.isEmpty || !text.contains(name)) continue;
        final key = i < j ? '$i-$j' : '$j-$i';
        if (seen.add(key)) {
          result.add(_GraphEdge(i < j ? i : j, i < j ? j : i));
        }
      }
    }
    return result;
  }

  List<Offset> _layout(int n, Size size) {
    if (n == 0) return const [];
    final cx = size.width / 2;
    final cy = size.height / 2;
    final r = math.max(40.0,
        math.min(size.width, size.height) / 2 - 56);
    return List.generate(n, (i) {
      final angle = -math.pi / 2 + 2 * math.pi * i / n;
      return Offset(cx + r * math.cos(angle), cy + r * math.sin(angle));
    });
  }

  int? _hitTest(List<Offset> positions, Offset p) {
    for (var i = 0; i < positions.length; i++) {
      if ((positions[i] - p).distance <= 30) return i;
    }
    return null;
  }
}

class _GraphPainter extends CustomPainter {
  final List<Offset> positions;
  final List<String> labels;
  final List<_GraphEdge> edges;
  final int? selected;
  final ColorScheme scheme;

  _GraphPainter({
    required this.positions,
    required this.labels,
    required this.edges,
    required this.selected,
    required this.scheme,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final edgePaint = Paint()
      ..strokeWidth = 1.6
      ..style = PaintingStyle.stroke
      ..color = scheme.outlineVariant;
    final hiPaint = Paint()
      ..strokeWidth = 2.6
      ..style = PaintingStyle.stroke
      ..color = scheme.primary;

    for (final e in edges) {
      final a = positions[e.a];
      final b = positions[e.b];
      final hot = selected == e.a || selected == e.b;
      canvas.drawLine(a, b, hot ? hiPaint : edgePaint);
    }

    final nodeFill = Paint()..style = PaintingStyle.fill;
    for (var i = 0; i < positions.length; i++) {
      final isSel = i == selected;
      nodeFill.color = isSel
          ? scheme.primary
          : scheme.primary.withValues(alpha: 0.14);
      canvas.drawCircle(positions[i], 22, nodeFill);
      final border = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSel ? 2.6 : 1.4
        ..color = scheme.primary.withValues(alpha: isSel ? 1 : 0.6);
      canvas.drawCircle(positions[i], 22, border);

      final tp = TextPainter(
        text: TextSpan(
          text: _short(labels[i]),
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: isSel ? scheme.onPrimary : scheme.onSurface,
          ),
        ),
        textDirection: TextDirection.ltr,
        textAlign: TextAlign.center,
      )..layout(maxWidth: 84);
      tp.paint(
          canvas,
          positions[i] +
              Offset(-tp.width / 2, tp.height + 8));
    }
  }

  String _short(String s) => s.length <= 6 ? s : '${s.substring(0, 6)}…';

  @override
  bool shouldRepaint(covariant _GraphPainter old) =>
      old.positions != positions ||
      old.selected != selected ||
      old.labels.length != labels.length;
}
