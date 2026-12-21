import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';
import '../../../core/utils/text_utils.dart';
import '../../../data/models/document.dart';

class DocumentCard extends StatelessWidget {
  final Document doc;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback onRename;
  final VoidCallback onDelete;
  final VoidCallback onRestore;
  final VoidCallback onDeleteForever;
  final bool inTrash;
  final String? categoryName;

  const DocumentCard({
    super.key,
    required this.doc,
    required this.onTap,
    required this.onToggleFavorite,
    required this.onRename,
    required this.onDelete,
    required this.onRestore,
    required this.onDeleteForever,
    this.inTrash = false,
    this.categoryName,
  });

  String get _typeLabel {
    switch (doc.docType) {
      case AppConstants.docTypeNovel:
        return doc.isChaptered ? '小说 · 分章' : '小说';
      case AppConstants.docTypeEssay:
        return '作文';
      default:
        return '文稿';
    }
  }

  IconData get _typeIcon {
    switch (doc.docType) {
      case AppConstants.docTypeNovel:
        return Icons.menu_book_outlined;
      case AppConstants.docTypeEssay:
        return Icons.school_outlined;
      default:
        return Icons.description_outlined;
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final updated = DateUtils2.parse(doc.updatedAt);
    final excerpt = doc.summary.isNotEmpty
        ? doc.summary
        : TextUtils.excerpt(doc.content);

    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Row(
                      children: [
                        Icon(_typeIcon, size: 12, color: scheme.primary),
                        const SizedBox(width: 4),
                        Text(_typeLabel,
                            style: TextStyle(
                                fontSize: 11,
                                color: scheme.primary,
                                fontWeight: FontWeight.w600)),
                      ],
                    ),
                  ),
                  const Spacer(),
                  if (!inTrash)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      padding: EdgeInsets.zero,
                      constraints:
                          const BoxConstraints(minWidth: 28, minHeight: 28),
                      icon: Icon(
                        doc.isFavorite ? Icons.star : Icons.star_border,
                        color: doc.isFavorite
                            ? const Color(0xFFE0A400)
                            : scheme.onSurfaceVariant,
                      ),
                      onPressed: onToggleFavorite,
                    ),
                  _menu(context),
                ],
              ),
              const SizedBox(height: 10),
              Text(
                doc.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: Text(
                  excerpt.isEmpty ? '暂无内容' : excerpt,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      color: scheme.onSurfaceVariant.withValues(alpha: 0.85)),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  if (categoryName != null) ...[
                    Icon(Icons.folder_outlined,
                        size: 13, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 4),
                    Text(categoryName!,
                        style: TextStyle(
                            fontSize: 12, color: scheme.onSurfaceVariant)),
                    const SizedBox(width: 10),
                  ],
                  Icon(Icons.text_fields,
                      size: 13, color: scheme.onSurfaceVariant),
                  const SizedBox(width: 4),
                  Text('${doc.wordCount} 字',
                      style: TextStyle(
                          fontSize: 12, color: scheme.onSurfaceVariant)),
                  const Spacer(),
                  Text(
                    updated == null ? '' : DateUtils2.relative(updated),
                    style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant.withValues(alpha: 0.7)),
                  ),
                ],
              ),
            ],
          ),
        ),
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
