import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/responsive/app_layout.dart';
import '../../providers/library_provider.dart';

class _Module {
  final String title;
  final String desc;
  final IconData icon;
  final String route;
  final String? countType;
  const _Module(this.title, this.desc, this.icon, this.route, {this.countType});
}

const List<_Module> _modules = [
  _Module('人物角色卡', '记录角色姓名、性格、外貌、人物关系', Icons.people_alt_outlined,
      '/library/character',
      countType: AppConstants.libCharacter),
  _Module('世界观设定集', '背景、势力、地理、规则体系', Icons.public_outlined,
      '/library/world',
      countType: AppConstants.libWorld),
  _Module('灵感本 / 素材库', '随手记录灵感、片段、金句素材', Icons.lightbulb_outline,
      '/library/inspiration',
      countType: AppConstants.libInspiration),
  _Module('剧情时间线', '按时间线梳理剧情走向与伏笔', Icons.timeline_outlined,
      '/library/timeline',
      countType: AppConstants.libTimeline),
  _Module('时间线可视化', '把时间线节点排成可视化时间轴', Icons.view_timeline_outlined,
      '/tools/timeline'),
  _Module('角色关系图谱', '依据人物关系自动生成关系网', Icons.hub_outlined,
      '/tools/graph'),
  _Module('伏笔追踪', '记录埋点与回收，提醒未回收伏笔', Icons.gesture_outlined,
      '/tools/clues',
      countType: AppConstants.libClue),
  _Module('随机起名器', '一键生成人名 / 地名 / 功法名', Icons.casino_outlined,
      '/tools/names'),
  _Module('本章大纲提取', '从正文智能提炼本章大纲', Icons.list_alt, '/tools/outline'),
  _Module('白板 / Canvas', '自由手绘梳理剧情、画人物关系图', Icons.brush_outlined,
      '/tools/whiteboard'),
];

class LibraryPage extends StatelessWidget {
  const LibraryPage({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final library = context.watch<LibraryProvider>();
    return Padding(
      padding: AppLayout.isPhone(context)
          ? const EdgeInsets.fromLTRB(16, 12, 16, 16)
          : const EdgeInsets.fromLTRB(24, 20, 24, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('设定资料库',
              style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface)),
          const SizedBox(height: 4),
          Text('为长篇创作沉淀人物、世界观与灵感素材',
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
          const SizedBox(height: 20),
          Expanded(
            child: GridView.builder(
              gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                maxCrossAxisExtent: 320,
                mainAxisExtent: 164,
                crossAxisSpacing: 16,
                mainAxisSpacing: 16,
              ),
              itemCount: _modules.length,
              itemBuilder: (context, i) {
                final m = _modules[i];
                final count =
                    m.countType == null ? null : library.countOf(m.countType!);
                return _ModuleCard(
                  title: m.title,
                  desc: m.desc,
                  icon: m.icon,
                  count: count,
                  onTap: () => context.go(m.route),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ModuleCard extends StatefulWidget {
  final String title;
  final String desc;
  final IconData icon;
  final int? count;
  final VoidCallback onTap;
  const _ModuleCard({
    required this.title,
    required this.desc,
    required this.icon,
    required this.onTap,
    this.count,
  });

  @override
  State<_ModuleCard> createState() => _ModuleCardState();
}

class _ModuleCardState extends State<_ModuleCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      cursor: SystemMouseCursors.click,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        decoration: BoxDecoration(
          color:
              _hover ? scheme.primary.withValues(alpha: 0.04) : scheme.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: _hover
                ? scheme.primary.withValues(alpha: 0.5)
                : scheme.outlineVariant,
          ),
          boxShadow: _hover
              ? [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.12),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                ]
              : null,
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: widget.onTap,
          child: Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            scheme.primary.withValues(alpha: 0.18),
                            scheme.primary.withValues(alpha: 0.08),
                          ],
                        ),
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child:
                          Icon(widget.icon, color: scheme.primary, size: 22),
                    ),
                    const Spacer(),
                    if (widget.count != null)
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 4),
                        decoration: BoxDecoration(
                          color: scheme.primary.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Text('${widget.count}',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                                color: scheme.primary)),
                      )
                    else
                      Icon(Icons.auto_awesome,
                          size: 16,
                          color: scheme.primary.withValues(alpha: 0.6)),
                  ],
                ),
                const SizedBox(height: 12),
                Text(widget.title,
                    style: TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w600,
                        color: scheme.onSurface)),
                const SizedBox(height: 6),
                Expanded(
                  child: Text(widget.desc,
                      style: TextStyle(
                          fontSize: 12.5,
                          height: 1.5,
                          color: scheme.onSurfaceVariant)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
