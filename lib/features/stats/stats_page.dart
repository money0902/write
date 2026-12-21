import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../core/responsive/app_layout.dart';
import '../../data/models/document.dart';
import '../../providers/document_provider.dart';

String _dateKey(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

int _streak(Map<String, int> data) {
  var d = DateTime.now();
  if ((data[_dateKey(d)] ?? 0) == 0) {
    d = d.subtract(const Duration(days: 1));
  }
  var count = 0;
  while ((data[_dateKey(d)] ?? 0) > 0) {
    count++;
    d = d.subtract(const Duration(days: 1));
  }
  return count;
}

/// 趋势图窗口（§26-11）：默认近 30 天，但如果最早的有字记录比 30 天
/// 更近，就把窗口收到首个活跃日起（至少 7 天），避免左侧大片空白。
/// 完全没有记录时取 7，配空态提示。
int _trendWindow(Map<String, int> data) {
  DateTime? first;
  for (final e in data.entries) {
    if (e.value <= 0) continue;
    final d = DateTime.tryParse(e.key);
    if (d == null) continue;
    final day = DateTime(d.year, d.month, d.day);
    if (first == null || day.isBefore(first)) first = day;
  }
  if (first == null) return 7;
  final today = DateTime.now();
  final span =
      today.difference(DateTime(first.year, first.month, first.day)).inDays + 1;
  if (span >= 30) return 30;
  if (span <= 7) return 7;
  return span;
}

int _longestStreak(Map<String, int> data) {
  final days = data.entries.where((e) => e.value > 0).map((e) => e.key).toSet();
  if (days.isEmpty) return 0;
  final parsed = days
      .map(DateTime.tryParse)
      .whereType<DateTime>()
      .map((d) => DateTime(d.year, d.month, d.day))
      .toList()
    ..sort();
  var best = 1;
  var cur = 1;
  for (var i = 1; i < parsed.length; i++) {
    final diff = parsed[i].difference(parsed[i - 1]).inDays;
    if (diff == 1) {
      cur++;
      best = math.max(best, cur);
    } else if (diff > 1) {
      cur = 1;
    }
  }
  return best;
}

class StatsPage extends StatelessWidget {
  const StatsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final provider = context.watch<DocumentProvider>();
    final scheme = Theme.of(context).colorScheme;

    return Padding(
      padding: AppLayout.isPhone(context)
          ? const EdgeInsets.fromLTRB(16, 12, 16, 16)
          : const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('写作统计',
              style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface)),
          const SizedBox(height: 4),
          Text('记录每一天的创作积累',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 20),
          Expanded(
            child: FutureBuilder<Map<String, int>>(
              future: provider.writingStats(),
              builder: (context, snap) {
                final data = snap.data ?? {};
                final today = data[_dateKey(DateTime.now())] ?? 0;
                final days = _streak(data);
                final err = snap.hasError;
                final total = data.values.fold<int>(0, (s, v) => s + v);
                final activeDays =
                    data.values.where((v) => v > 0).length;
                final avg = activeDays > 0 ? total ~/ activeDays : 0;
                final month = '${DateTime.now().year}-'
                    '${DateTime.now().month.toString().padLeft(2, '0')}';
                final monthWords = data.entries
                    .where((e) => e.key.startsWith(month))
                    .fold<int>(0, (s, e) => s + e.value);
                final best = _longestStreak(data);
                // 每日目标：取所有未删除作品中最大的 daily_goal（0 = 不设）
                final goal = provider.documents
                    .where((d) => !d.isDeleted)
                    .fold<int>(0, (m, d) => d.dailyGoal > m ? d.dailyGoal : m);
                final progress = goal > 0 ? (today / goal).clamp(0.0, 1.0) : null;
                final cards = <Widget Function()>[
                  () => _statCard(context, '文稿总数', '${provider.totalCount}',
                      '篇', Icons.article_outlined),
                  () => _statCard(context, '累计字数', '${provider.totalWords}',
                      '字', Icons.text_fields),
                  () => _statCard(context, '今日码字', '$today', '字',
                      Icons.today_outlined,
                      progress: progress, goal: goal),
                  () => _statCard(context, '连续天数', '$days', '天',
                      Icons.local_fire_department_outlined),
                  () => _statCard(context, '本月码字', '$monthWords', '字',
                      Icons.date_range_outlined),
                  () => _statCard(context, '平均每日', '$avg', '字',
                      Icons.speed_outlined),
                  () => _statCard(context, '最长连续', '$best', '天',
                      Icons.emoji_events_outlined),
                  () => _statCard(context, '累计打卡', '$activeDays', '天',
                      Icons.event_available_outlined),
                ];
                // 手机两列，桌面/平板四列。
                final perRow = AppLayout.isPhone(context) ? 2 : 4;
                final grid = <Widget>[];
                for (var i = 0; i < cards.length; i += perRow) {
                  final chunk =
                      cards.sublist(i, math.min(i + perRow, cards.length));
                  if (grid.isNotEmpty) grid.add(const SizedBox(height: 16));
                  grid.add(Row(
                    children: [
                      for (var j = 0; j < chunk.length; j++) ...[
                        if (j > 0) const SizedBox(width: 16),
                        chunk[j](),
                      ],
                    ],
                  ));
                }
                return ListView(
                  children: [
                    Column(children: grid),
                    if (err) ...[
                      const SizedBox(height: 12),
                      Text('统计加载失败：${snap.error}',
                          style: TextStyle(fontSize: 12, color: scheme.error)),
                    ],
                    const SizedBox(height: 16),
                    _section(
                        context,
                        '近 ${_trendWindow(data)} 天码字趋势',
                        SizedBox(
                            height: 160,
                            child: activeDays == 0
                                ? _chartEmpty(
                                    context, '还没有码字记录，写一点就会出现在这里')
                                : _bars(context, data, _trendWindow(data)))),
                    const SizedBox(height: 16),
                    _section(
                        context,
                        '近 12 周热力图',
                        SizedBox(
                            height: 170,
                            child: activeDays == 0
                                ? _chartEmpty(
                                    context, '坚持写下去，热力图会被一天天点亮')
                                : _heatmap(context, data))),
                    const SizedBox(height: 16),
                    _section(context, '作品字数排行',
                        _ranking(context, provider.documents)),
                    const SizedBox(height: 8),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String title, Widget child) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(title,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface)),
            const SizedBox(height: 16),
            child,
          ],
        ),
      ),
    );
  }

  /// 图表空态（§26-11）：没有数据时不画空白格子，直接给提示。
  Widget _chartEmpty(BuildContext context, String msg) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.insights_outlined,
              size: 38,
              color: scheme.primary.withValues(alpha: 0.35)),
          const SizedBox(height: 10),
          Text(msg,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
        ],
      ),
    );
  }

  Widget _bars(BuildContext context, Map<String, int> data, int days) {
    final scheme = Theme.of(context).colorScheme;
    final today = DateTime.now();
    final values = List.generate(days, (i) {
      final d = today.subtract(Duration(days: days - 1 - i));
      return data[_dateKey(d)] ?? 0;
    });
    final maxV = values.fold<int>(1, (m, v) => v > m ? v : m);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: List.generate(days, (i) {
        final v = values[i];
        final h = v <= 0 ? 2.0 : (v / maxV) * 120 + 4;
        final d = today.subtract(Duration(days: days - 1 - i));
        return Expanded(
          child: Tooltip(
            message: '${_dateKey(d)} · $v 字',
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 1),
              child: Container(
                height: h,
                decoration: BoxDecoration(
                  color: v <= 0
                      ? scheme.surfaceContainerHigh
                      : scheme.primary.withValues(alpha: 0.7),
                  borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(3)),
                ),
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _ranking(BuildContext context, List<Document> docs) {
    final scheme = Theme.of(context).colorScheme;
    final list = docs.where((d) => !d.isDeleted).toList()
      ..sort((a, b) => b.wordCount.compareTo(a.wordCount));
    final top = list.take(8).toList();
    if (top.isEmpty) {
      return Text('暂无作品',
          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant));
    }
    final max = top.first.wordCount == 0 ? 1 : top.first.wordCount;
    return Column(
      children: top.map((d) {
        final ratio = (d.wordCount / max).clamp(0.0, 1.0);
        return Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            children: [
              SizedBox(
                width: 120,
                child: Text(d.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: scheme.onSurface)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: LinearProgressIndicator(
                    value: ratio,
                    minHeight: 10,
                    backgroundColor: scheme.surfaceContainerHigh,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              SizedBox(
                width: 64,
                child: Text('${d.wordCount}',
                    textAlign: TextAlign.right,
                    style: TextStyle(
                        fontSize: 12.5, color: scheme.onSurfaceVariant)),
              ),
            ],
          ),
        );
      }).toList(),
    );
  }

  Widget _statCard(BuildContext context, String label, String value, String unit,
      IconData icon,
      {double? progress, int goal = 0}) {
    final scheme = Theme.of(context).colorScheme;
    // 手机两列布局，卡片只有 ~160dp 宽，需要压缩内边距与字号。
    final phone = AppLayout.isPhone(context);
    final pad = phone ? 12.0 : 18.0;
    final iconPad = phone ? 7.0 : 10.0;
    final iconSize = phone ? 18.0 : 22.0;
    final gap = phone ? 10.0 : 14.0;
    final ring = phone ? 34.0 : 46.0;
    return Expanded(
      child: Card(
        child: Padding(
          padding: EdgeInsets.all(pad),
          child: Row(
            children: [
              Container(
                padding: EdgeInsets.all(iconPad),
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(icon, color: scheme.primary, size: iconSize),
              ),
              SizedBox(width: gap),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                            fontSize: phone ? 11.5 : 12.5,
                            color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 4),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.baseline,
                      textBaseline: TextBaseline.alphabetic,
                      children: [
                        Flexible(
                          child: Text(value,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                  fontSize: phone ? 18 : 22,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface)),
                        ),
                        const SizedBox(width: 4),
                        Text(unit,
                            style: TextStyle(
                                fontSize: 12, color: scheme.onSurfaceVariant)),
                        if (goal > 0 && !phone)
                          Text(' / $goal',
                              style: TextStyle(
                                  fontSize: 12,
                                  color: scheme.onSurfaceVariant
                                      .withValues(alpha: 0.8))),
                      ],
                    ),
                    if (phone && progress != null) ...[
                      const SizedBox(height: 2),
                      Text(
                          '${(progress * 100).round()}%${goal > 0 ? ' · 目标 $goal' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w600,
                              color: scheme.primary)),
                    ],
                  ],
                ),
              ),
              if (progress != null && !phone) ...[
                const SizedBox(width: 10),
                SizedBox(
                  width: ring,
                  height: ring,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      SizedBox(
                        width: ring,
                        height: ring,
                        child: CircularProgressIndicator(
                          value: progress,
                          strokeWidth: 4.5,
                          backgroundColor:
                              scheme.primary.withValues(alpha: 0.14),
                        ),
                      ),
                      Text('${(progress * 100).round()}%',
                          style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: scheme.primary)),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _heatmap(BuildContext context, Map<String, int> data) {
    final scheme = Theme.of(context).colorScheme;
    const weeks = 12;
    final today = DateTime.now();
    final end = today;
    final start = end.subtract(const Duration(days: weeks * 7 - 1));

    int level(int w) {
      if (w <= 0) return 0;
      if (w < 500) return 1;
      if (w < 1500) return 2;
      if (w < 3000) return 3;
      return 4;
    }

    Color cellColor(int lv) {
      switch (lv) {
        case 0:
          return scheme.surfaceContainerHigh;
        case 1:
          return scheme.primary.withValues(alpha: 0.25);
        case 2:
          return scheme.primary.withValues(alpha: 0.45);
        case 3:
          return scheme.primary.withValues(alpha: 0.7);
        default:
          return scheme.primary;
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              // 方格尺寸同时受可用宽、高约束：只看宽度会让 7 行（含间距）
              // 超过分区高度，触发 RenderFlex 纵向溢出（§25 bug）。
              final byWidth = (constraints.maxWidth - weeks * 6) / weeks;
              final byHeight = (constraints.maxHeight - 7 * 6) / 7;
              final cell = math.min(byWidth, byHeight).clamp(6.0, 24.0);
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: List.generate(weeks, (wi) {
                    return Column(
                      children: List.generate(7, (di) {
                        final date = start.add(Duration(days: wi * 7 + di));
                        if (date.isAfter(end.add(const Duration(days: 1)))) {
                          return SizedBox(width: cell, height: cell + 6);
                        }
                        final words = data[_dateKey(date)] ?? 0;
                        return Tooltip(
                          message: '${_dateKey(date)} · $words 字',
                          child: Container(
                            width: cell,
                            height: cell,
                            margin: const EdgeInsets.only(right: 6, bottom: 6),
                            decoration: BoxDecoration(
                              color: cellColor(level(words)),
                              borderRadius: BorderRadius.circular(4),
                            ),
                          ),
                        );
                      }),
                    );
                  }),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Text('少',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
            const SizedBox(width: 6),
            ...List.generate(
              5,
              (i) => Container(
                width: 12,
                height: 12,
                margin: const EdgeInsets.only(right: 4),
                decoration: BoxDecoration(
                  color: cellColor(i),
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
            const SizedBox(width: 6),
            Text('多',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant)),
          ],
        ),
      ],
    );
  }
}
