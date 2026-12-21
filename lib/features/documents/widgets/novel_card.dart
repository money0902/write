import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/text_utils.dart';
import '../../../data/models/document.dart';

/// 书架里的小说卡片：封面 / 书名 / 题材标签 / 进度条 / 章节数 / 状态徽标
class NovelCard extends StatelessWidget {
  final Document doc;
  final int chapterCount;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final VoidCallback onRestore;
  final VoidCallback onDeleteForever;
  final bool inTrash;

  const NovelCard({
    super.key,
    required this.doc,
    required this.chapterCount,
    required this.onTap,
    required this.onToggleFavorite,
    required this.onRename,
    required this.onDelete,
    required this.onRestore,
    required this.onDeleteForever,
    this.inTrash = false,
  });

  String get _statusLabel {
    switch (doc.status) {
      case AppConstants.statusSerial:
        return '连载中';
      case AppConstants.statusCompleted:
        return '已完结';
      default:
        return '筹备中';
    }
  }

  Color get _statusColor {
    switch (doc.status) {
      case AppConstants.statusSerial:
        return const Color(0xFF2E7D32);
      case AppConstants.statusCompleted:
        return const Color(0xFF1565C0);
      default:
        return const Color(0xFF8A9A5B);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final updated = DateUtils2.parse(doc.updatedAt);
    final pct =
        doc.targetWords > 0 ? (doc.wordCount / doc.targetWords).clamp(0.0, 1.0) : null;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _cover(scheme),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                doc.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 15.5,
                                    fontWeight: FontWeight.w700,
                                    color: scheme.onSurface),
                              ),
                            ),
                            if (!inTrash)
                              IconButton(
                                visualDensity: VisualDensity.compact,
                                iconSize: 18,
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(
                                    minWidth: 26, minHeight: 26),
                                icon: Icon(
                                  doc.isFavorite
                                      ? Icons.star
                                      : Icons.star_border,
                                  color: doc.isFavorite
                                      ? const Color(0xFFE0A400)
                                      : scheme.onSurfaceVariant,
                                ),
                                onPressed: onToggleFavorite,
                              ),
                            _menu(context),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 2),
                              decoration: BoxDecoration(
                                color:
                                    _statusColor.withValues(alpha: 0.12),
                                borderRadius: BorderRadius.circular(4),
                              ),
                              child: Text(_statusLabel,
                                  style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: FontWeight.w600,
                                      color: _statusColor)),
                            ),
                            if (doc.genre.isNotEmpty)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color:
                                      scheme.primary.withValues(alpha: 0.10),
                                  borderRadius: BorderRadius.circular(4),
                                ),
                                child: Text(doc.genre,
                                    style: TextStyle(
                                        fontSize: 11,
                                        color: scheme.primary,
                                        fontWeight: FontWeight.w600)),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const Spacer(),
              // 进度条
              // pct 为 null（未设目标）时必须给 0：传 null 会变成
              // 不定进度条，永远来回滚动，看起来像"一直在加载"。
              Row(
                children: [
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        value: pct ?? 0,
                        minHeight: 5,
                        backgroundColor:
                            scheme.primary.withValues(alpha: 0.12),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    doc.targetWords > 0
                        ? '${(pct! * 100).toStringAsFixed(0)}%'
                        : '未设目标',
                    style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.9)),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(Icons.text_fields,
                      size: 13, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Text('${doc.wordCount} 字',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant)),
                  const SizedBox(width: 12),
                  Icon(Icons.list_alt,
                      size: 13, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Text('$chapterCount 章',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant)),
                  const Spacer(),
                  Text(
                    updated == null ? '' : DateUtils2.relative(updated),
                    style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant
                            .withValues(alpha: 0.7)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _cover(ColorScheme scheme) {
    final ch = doc.title.trim().isEmpty ? '书' : doc.title.trim()[0];
    return Container(
      width: 46,
      height: 64,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [scheme.primary, scheme.primary.withValues(alpha: 0.72)],
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.28),
            blurRadius: 6,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      alignment: Alignment.center,
      child: Text(
        ch,
        style: TextStyle(
            fontSize: 24,
            fontWeight: FontWeight.w700,
            color: scheme.onPrimary),
      ),
    );
  }

  Widget _menu(BuildContext context) {
    return PopupMenuButton<String>(
      iconSize: 18,
      padding: EdgeInsets.zero,
      tooltip: '更多',
      icon: const Icon(Icons.more_horiz),
      onSelected: (v) {
        switch (v) {
          case 'rename':
            onRename();
            break;
          case 'fav':
            onToggleFavorite();
            break;
          case 'delete':
            onDelete();
            break;
          case 'restore':
            onRestore();
            break;
          case 'forever':
            onDeleteForever();
            break;
        }
      },
      itemBuilder: (context) {
        if (inTrash) {
          return const [
            PopupMenuItem(value: 'restore', child: Text('恢复')),
            PopupMenuItem(value: 'forever', child: Text('彻底删除')),
          ];
        }
        return [
          const PopupMenuItem(value: 'rename', child: Text('重命名')),
          PopupMenuItem(
              value: 'fav', child: Text(doc.isFavorite ? '取消收藏' : '收藏')),
          const PopupMenuDivider(),
          const PopupMenuItem(value: 'delete', child: Text('移入回收站')),
        ];
      },
    );
  }
}
