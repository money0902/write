import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:provider/provider.dart';

import '../../core/constants/app_constants.dart';
import '../../core/responsive/app_layout.dart';
import '../../providers/auth_provider.dart';
import '../../providers/document_provider.dart';
import '../../providers/library_provider.dart';
import '../../providers/theme_provider.dart';

class HomeShell extends StatefulWidget {
  final Widget child;
  const HomeShell({super.key, required this.child});

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  bool _inited = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_inited) {
      _inited = true;
      final uid = context.read<AuthProvider>().user?.id;
      if (uid != null) {
        // 构建期调用 init → loadAll 会同步 notifyListeners → "setState
        // during build" 红屏，推迟到首帧之后
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          context.read<DocumentProvider>().init(uid).catchError((_) {});
          context.read<LibraryProvider>().init(uid).catchError((_) {});
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final location = GoRouterState.of(context).uri.path;
    if (location.startsWith('/novel/')) {
      // 全屏工作台（无侧边栏）。必须保留一层 Scaffold：
      // 路由切换瞬间旧页面（书架）还在退场动画中，若直接裸返回 child，
      // 旧页面会丢失 Material 祖先与正常约束 → 连环 "No Material" 红屏
      // 警告 + 转场卡顿（用户反馈的"进入警告卡半秒"根因）。
      // SafeArea：Android 15+ 强制边到边，顶栏需要避开状态栏/挖孔。
      return Scaffold(body: SafeArea(child: widget.child));
    }

    final sizeClass = AppLayout.sizeOf(context);

    // 手机端编辑页隐藏底部导航，把高度留给编辑器与键盘。
    if (sizeClass == AppSizeClass.phone && location.startsWith('/editor')) {
      return Scaffold(body: SafeArea(child: widget.child));
    }

    // 桌面端：保持原有 236px 侧边栏布局，不做任何改动。
    if (sizeClass == AppSizeClass.desktop) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              const _Sidebar(),
              Expanded(child: widget.child),
            ],
          ),
        ),
      );
    }

    // 平板端：窄侧栏（图标 + 文字）+ 内容区，便于双栏页面并排。
    if (sizeClass == AppSizeClass.tablet) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              _TabletRail(location: location),
              Expanded(child: widget.child),
            ],
          ),
        ),
      );
    }

    // 手机端：底部导航 + 单栏内容。底部安全区交给 NavigationBar 自己处理。
    return Scaffold(
      body: SafeArea(bottom: false, child: widget.child),
      bottomNavigationBar: _PhoneNav(location: location),
    );
  }
}

class _NavItem {
  final String label;
  final IconData icon;
  final String path;
  const _NavItem(this.label, this.icon, this.path);
}

const _navItems = [
  _NavItem('书架', Icons.auto_stories_outlined, '/documents'),
  _NavItem('设定资料库', Icons.library_books_outlined, '/library'),
  _NavItem('全文搜索', Icons.search, '/search'),
  _NavItem('AI 助手', Icons.auto_awesome_outlined, '/ai'),
  _NavItem('码字日历', Icons.calendar_month_outlined, '/stats'),
  _NavItem('设置', Icons.settings_outlined, '/settings'),
  // 用户要求：加在导航栏最后一项的下面
  _NavItem('角色扮演', Icons.theater_comedy_outlined, '/roleplay'),
];

class _Sidebar extends StatelessWidget {
  const _Sidebar();

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeProvider>();
    final location = GoRouterState.of(context).uri.path;

    return Container(
      width: 236,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(right: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _brand(scheme),
          const SizedBox(height: 6),
          Expanded(
            child: ListView(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              children: _navItems
                  .map((item) => _navTile(context, scheme, item,
                      selected: _isSelected(location, item.path)))
                  .toList(),
            ),
          ),
          Divider(height: 1, color: scheme.outlineVariant),
          _darkTile(context, scheme, theme),
          _userCard(context, scheme),
        ],
      ),
    );
  }

  bool _isSelected(String location, String path) {
    if (location == path) return true;
    return location.startsWith('$path/');
  }

  Widget _brand(ColorScheme scheme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 26, 20, 18),
      child: Row(
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  scheme.primary,
                  Color.lerp(scheme.primary, Colors.black, 0.2)!,
                ],
              ),
              borderRadius: BorderRadius.circular(12),
              boxShadow: [
                BoxShadow(
                  color: scheme.primary.withValues(alpha: 0.3),
                  blurRadius: 12,
                  offset: const Offset(0, 6),
                ),
              ],
            ),
            child: const Icon(Icons.edit_note_rounded,
                color: Colors.white, size: 23),
          ),
          const SizedBox(width: 11),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(AppConstants.appName,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1,
                      height: 1.1,
                      color: scheme.onSurface)),
              const SizedBox(height: 2),
              Text('智能写作助手',
                  style: TextStyle(
                      fontSize: 10.5, color: scheme.onSurfaceVariant)),
            ],
          ),
        ],
      ),
    );
  }

  Widget _navTile(BuildContext context, ColorScheme scheme, _NavItem item,
      {required bool selected}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => context.go(item.path),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(item.icon,
                    size: 20,
                    color:
                        selected ? scheme.primary : scheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Text(
                  item.label,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight:
                        selected ? FontWeight.w600 : FontWeight.w500,
                    color:
                        selected ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _darkTile(
      BuildContext context, ColorScheme scheme, ThemeProvider theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 0),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => theme.toggleDark(),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(
                    theme.isDark
                        ? Icons.light_mode_outlined
                        : Icons.dark_mode_outlined,
                    size: 20,
                    color: scheme.onSurfaceVariant),
                const SizedBox(width: 12),
                Text(theme.isDark ? '浅色模式' : '深色模式',
                    style: TextStyle(
                        fontSize: 14.5, color: scheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _userCard(BuildContext context, ColorScheme scheme) {
    final auth = context.watch<AuthProvider>();
    final name = auth.user?.username ?? '';
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.15),
                shape: BoxShape.circle,
              ),
              child: Text(
                name.isNotEmpty ? name.substring(0, 1).toUpperCase() : '?',
                style: TextStyle(
                    color: scheme.primary, fontWeight: FontWeight.w700),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: scheme.onSurface),
              ),
            ),
            IconButton(
              tooltip: '退出账号',
              iconSize: 18,
              visualDensity: VisualDensity.compact,
              icon: Icon(Icons.logout, color: scheme.onSurfaceVariant),
              onPressed: () async {
                final confirm = await showDialog<bool>(
                  context: context,
                  builder: (ctx) => AlertDialog(
                    title: const Text('退出账号'),
                    content: const Text('确定要退出当前账号吗？'),
                    actions: [
                      TextButton(
                          onPressed: () => Navigator.pop(ctx, false),
                          child: const Text('取消')),
                      FilledButton(
                          onPressed: () => Navigator.pop(ctx, true),
                          child: const Text('退出')),
                    ],
                  ),
                );
                if (confirm == true && context.mounted) {
                  await context.read<AuthProvider>().logout();
                  if (context.mounted) context.go('/login');
                }
              },
            ),
          ],
        ),
      ),
    );
  }
}

/// 手机端底部导航：5 个主入口。
///
/// 其余页面按语义映射到最接近的 Tab（编辑器/搜索/工具 → 书架，
/// 角色扮演 → AI），避免出现“没有选中项”的视觉断裂。
class _PhoneNav extends StatelessWidget {
  final String location;
  const _PhoneNav({required this.location});

  static const _tabs = <_NavItem>[
    _NavItem('书架', Icons.auto_stories_outlined, '/documents'),
    _NavItem('资料库', Icons.library_books_outlined, '/library'),
    _NavItem('AI', Icons.auto_awesome_outlined, '/ai'),
    _NavItem('统计', Icons.calendar_month_outlined, '/stats'),
    _NavItem('设置', Icons.settings_outlined, '/settings'),
  ];

  static const _activeIcons = <IconData>[
    Icons.auto_stories,
    Icons.library_books,
    Icons.auto_awesome,
    Icons.calendar_month,
    Icons.settings,
  ];

  int get _index {
    if (location.startsWith('/library')) return 1;
    if (location.startsWith('/ai') || location.startsWith('/roleplay')) {
      return 2;
    }
    if (location.startsWith('/stats')) return 3;
    if (location.startsWith('/settings')) return 4;
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    return NavigationBar(
      height: 66,
      selectedIndex: _index,
      labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
      onDestinationSelected: (i) {
        final path = _tabs[i].path;
        if (location != path) context.go(path);
      },
      destinations: [
        for (var i = 0; i < _tabs.length; i++)
          NavigationDestination(
            icon: Icon(_tabs[i].icon),
            selectedIcon: Icon(_activeIcons[i]),
            label: _tabs[i].label,
            tooltip: _tabs[i].label,
          ),
      ],
    );
  }
}

/// 平板端窄侧边导航（图标在上、文字在下）。
///
/// 用 ListView 承载，避免横屏或小高度平板上 7 个入口溢出。
class _TabletRail extends StatelessWidget {
  final String location;
  const _TabletRail({required this.location});

  bool _selected(String path) =>
      location == path || location.startsWith('$path/');

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = context.watch<ThemeProvider>();
    final auth = context.watch<AuthProvider>();
    final name = auth.user?.username ?? '?';

    return Container(
      width: 88,
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        border: Border(right: BorderSide(color: scheme.outlineVariant)),
      ),
      child: SafeArea(
        child: Column(
          children: [
            const SizedBox(height: 14),
            Tooltip(
              message: AppConstants.appName,
              child: Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [
                      scheme.primary,
                      Color.lerp(scheme.primary, Colors.black, 0.2)!,
                    ],
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.edit_note_rounded,
                    color: Colors.white, size: 23),
              ),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                children: [
                  for (final item in _navItems)
                    _tile(context, scheme, item, _selected(item.path)),
                ],
              ),
            ),
            Divider(height: 1, color: scheme.outlineVariant),
            _iconTile(
              scheme,
              icon: theme.isDark
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              label: theme.isDark ? '浅色' : '深色',
              onTap: theme.toggleDark,
            ),
            _userTile(context, scheme, name),
            const SizedBox(height: 10),
          ],
        ),
      ),
    );
  }

  Widget _tile(
      BuildContext context, ColorScheme scheme, _NavItem item, bool selected) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected
            ? scheme.primary.withValues(alpha: 0.12)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => context.go(item.path),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(item.icon,
                    size: 21,
                    color: selected ? scheme.primary : scheme.onSurfaceVariant),
                const SizedBox(height: 4),
                Text(
                  item.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    fontSize: 10.5,
                    height: 1.2,
                    fontWeight:
                        selected ? FontWeight.w600 : FontWeight.w500,
                    color: selected ? scheme.primary : scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _iconTile(
    ColorScheme scheme, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 20, color: scheme.onSurfaceVariant),
              const SizedBox(height: 3),
              Text(label,
                  style: TextStyle(
                      fontSize: 10.5, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _userTile(BuildContext context, ColorScheme scheme, String name) {
    return Semantics(
      label: '当前账号 $name，点击退出',
      button: true,
      child: InkWell(
        onTap: () => _confirmLogout(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.15),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  name.isNotEmpty ? name.substring(0, 1).toUpperCase() : '?',
                  style: TextStyle(
                      color: scheme.primary, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 3),
              Text('退出',
                  style: TextStyle(
                      fontSize: 10.5, color: scheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

/// 退出账号确认（手机/平板共用）。
Future<void> _confirmLogout(BuildContext context) async {
  final confirm = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('退出账号'),
      content: const Text('确定要退出当前账号吗？'),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
        FilledButton(
            onPressed: () => Navigator.pop(ctx, true), child: const Text('退出')),
      ],
    ),
  );
  if (confirm == true && context.mounted) {
    await context.read<AuthProvider>().logout();
    if (context.mounted) context.go('/login');
  }
}
