import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/responsive/app_layout.dart';
import '../../providers/library_provider.dart';

/// 白板 / Canvas（功能 12A）
/// 用 CustomPainter 实现自由手绘：画笔、橡皮、颜色、粗细、撤销、清空，
/// 并把笔画以 JSON 存进设定资料库（type=whiteboard）持久化。
class WhiteboardPage extends StatefulWidget {
  final int? documentId;
  const WhiteboardPage({super.key, this.documentId});

  @override
  State<WhiteboardPage> createState() => _WhiteboardPageState();
}

class _Stroke {
  final Color color;
  final double width;
  final List<Offset> points;
  _Stroke(this.color, this.width, this.points);

  Map<String, dynamic> toJson() => {
        'c': color.toARGB32(),
        'w': width,
        'p': points.map((o) => [o.dx, o.dy]).toList(),
      };

  static _Stroke fromJson(Map<String, dynamic> j) => _Stroke(
        Color(j['c'] as int),
        (j['w'] as num).toDouble(),
        (j['p'] as List)
            .map((e) => Offset((e[0] as num).toDouble(), (e[1] as num).toDouble()))
            .toList(),
      );
}

class _WhiteboardPageState extends State<WhiteboardPage> {
  static const _palette = [
    Colors.black,
    Color(0xFFE53935), // 红
    Color(0xFF1E88E5), // 蓝
    Color(0xFF43A047), // 绿
    Color(0xFFFB8C00), // 橙
    Color(0xFF8E24AA), // 紫
    Color(0xFF6D4C41), // 棕
  ];

  final List<_Stroke> _strokes = [];
  final List<_Stroke> _redo = [];
  Color _color = Colors.black;
  double _width = 3;
  bool _eraser = false;
  bool _saving = false;
  int? _entryId;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final provider = context.read<LibraryProvider>();
    await provider.loadAll();
    if (!mounted) return;
    final all = provider.byType('whiteboard');
    var match = widget.documentId == null
        ? all.where((e) => e.documentId == null).toList()
        : all.where((e) => e.documentId == widget.documentId).toList();
    if (match.isEmpty) return;
    final e = match.first;
    _entryId = e.id;
    try {
      final data = jsonDecode(e.content) as List;
      _strokes
          .addAll(data.map((j) => _Stroke.fromJson(j as Map<String, dynamic>)));
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final provider = context.read<LibraryProvider>();
    final content =
        jsonEncode(_strokes.map((s) => s.toJson()).toList());
    try {
      if (_entryId == null) {
        final e = await provider.create(
          type: 'whiteboard',
          title: '白板草稿',
          content: content,
          documentId: widget.documentId,
        );
        _entryId = e.id;
      } else {
        final old = provider.entries.firstWhere((e) => e.id == _entryId);
        await provider.update(old.copyWith(content: content));
      }
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('白板已保存')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('保存失败：$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _undo() {
    if (_strokes.isEmpty) return;
    setState(() => _redo.add(_strokes.removeLast()));
  }

  void _redoFn() {
    if (_redo.isEmpty) return;
    setState(() => _strokes.add(_redo.removeLast()));
  }

  void _clear() {
    if (_strokes.isEmpty) return;
    setState(() {
      _redo.addAll(_strokes);
      _strokes.clear();
    });
  }

  void _addPoint(Offset p) {
    setState(() {
      if (_eraser) {
        _strokes.removeWhere((s) => s.points.any((o) => (o - p).distance < 14));
        return;
      }
      _strokes.add(_Stroke(_color, _width, [p]));
    });
  }

  void _extendPoint(Offset p) {
    if (_strokes.isEmpty) return;
    setState(() {
      if (_eraser) {
        _strokes.removeWhere((s) => s.points.any((o) => (o - p).distance < 14));
        return;
      }
      _strokes.last.points.add(p);
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('白板 / Canvas'),
        actions: [
          IconButton(
            tooltip: '撤销',
            onPressed: _strokes.isEmpty ? null : _undo,
            icon: const Icon(Icons.undo),
          ),
          IconButton(
            tooltip: '重做',
            onPressed: _redo.isEmpty ? null : _redoFn,
            icon: const Icon(Icons.redo),
          ),
          IconButton(
            tooltip: '清空',
            onPressed: _strokes.isEmpty ? null : _clear,
            icon: const Icon(Icons.delete_sweep_outlined),
          ),
          const SizedBox(width: 4),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton.icon(
              onPressed: _saving ? null : _save,
              icon: const Icon(Icons.save_outlined, size: 18),
              label: const Text('保存'),
            ),
          ),
        ],
      ),
      body: Column(
        children: [
          _toolbar(scheme),
          Expanded(
            child: GestureDetector(
              onPanStart: (d) => _addPoint(d.localPosition),
              onPanUpdate: (d) => _extendPoint(d.localPosition),
              onPanEnd: (_) => setState(() {}),
              child: CustomPaint(
                painter: _BoardPainter(_strokes, scheme.surface),
                size: Size.infinite,
                willChange: true,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _toolbar(ColorScheme scheme) {
    final tools = <Widget>[
      // 画笔 / 橡皮切换
      SegmentedButton<bool>(
        segments: const [
          ButtonSegment(
              value: false, icon: Icon(Icons.draw, size: 18), label: Text('画笔')),
          ButtonSegment(
              value: true,
              icon: Icon(Icons.cleaning_services_outlined, size: 18),
              label: Text('橡皮')),
        ],
        selected: {_eraser},
        onSelectionChanged: (s) => setState(() => _eraser = s.first),
      ),
      // 颜色
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final c in _palette)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: GestureDetector(
                onTap: () => setState(() {
                  _color = c;
                  _eraser = false;
                }),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: c,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: _color == c && !_eraser
                          ? scheme.primary
                          : scheme.outlineVariant,
                      width: _color == c && !_eraser ? 2.5 : 1,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      // 粗细
      Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.line_weight, size: 18),
          SizedBox(
            width: 140,
            child: Slider(
              value: _width,
              min: 1,
              max: 14,
              divisions: 13,
              label: _width.toStringAsFixed(0),
              onChanged: (v) => setState(() => _width = v),
            ),
          ),
        ],
      ),
    ];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      // 手机：工具条换行排布，避免横向溢出。
      child: AppLayout.isPhone(context)
          ? Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Wrap(
                  spacing: 10,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: tools,
                ),
                const SizedBox(height: 2),
                Text('${_strokes.length} 笔',
                    style:
                        TextStyle(fontSize: 11.5, color: scheme.onSurfaceVariant)),
              ],
            )
          : Row(
              children: [
                tools[0],
                const SizedBox(width: 14),
                tools[1],
                const SizedBox(width: 10),
                tools[2],
                const Spacer(),
                Text('${_strokes.length} 笔',
                    style:
                        TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
              ],
            ),
    );
  }
}

class _BoardPainter extends CustomPainter {
  final List<_Stroke> strokes;
  final Color background;
  _BoardPainter(this.strokes, this.background);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = background);
    // 网格
    final grid = Paint()
      ..color = const Color(0x11000000)
      ..strokeWidth = 1;
    const step = 32.0;
    for (double x = 0; x < size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (double y = 0; y < size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    for (final s in strokes) {
      if (s.points.isEmpty) continue;
      final paint = Paint()
        ..color = s.color
        ..strokeWidth = s.width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..style = PaintingStyle.stroke;
      final path = Path()..moveTo(s.points.first.dx, s.points.first.dy);
      for (var i = 1; i < s.points.length; i++) {
        path.lineTo(s.points[i].dx, s.points[i].dy);
      }
      // 单点画一个圆点
      if (s.points.length == 1) {
        canvas.drawCircle(s.points.first, s.width / 2, Paint()..color = s.color);
      } else {
        canvas.drawPath(path, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _BoardPainter old) => true;
}
