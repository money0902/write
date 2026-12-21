import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';

/// 登录 / 注册共用的页面外观：柔和背景 + 品牌 + 居中卡片。
class AuthScaffold extends StatelessWidget {
  final String title;
  final String subtitle;
  final Widget child;
  const AuthScaffold({
    super.key,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final isPhone = MediaQuery.sizeOf(context).width < 600;
    return Scaffold(
      body: Stack(
        children: [
          // 背景渐变
          Positioned.fill(
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: isDark
                      ? const [Color(0xFF1B1F1D), Color(0xFF212A26)]
                      : const [Color(0xFFF7F3EA), Color(0xFFEFEADD)],
                ),
              ),
            ),
          ),
          // 主题色柔光
          Positioned(
            top: -140,
            right: -100,
            child: _glow(scheme.primary.withValues(alpha: 0.16), 380),
          ),
          Positioned(
            bottom: -160,
            left: -120,
            child: _glow(scheme.primary.withValues(alpha: 0.10), 420),
          ),
          Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.all(isPhone ? 16 : 24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _brand(scheme, compact: isPhone),
                    SizedBox(height: isPhone ? 22 : 30),
                    Container(
                      padding: EdgeInsets.fromLTRB(
                          isPhone ? 20 : 32,
                          isPhone ? 22 : 30,
                          isPhone ? 20 : 32,
                          isPhone ? 22 : 30),
                      decoration: BoxDecoration(
                        color: scheme.surface,
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: scheme.outlineVariant),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(
                                alpha: isDark ? 0.3 : 0.06),
                            blurRadius: 30,
                            offset: const Offset(0, 14),
                          ),
                        ],
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Text(title,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 22,
                                  fontWeight: FontWeight.w700,
                                  color: scheme.onSurface)),
                          const SizedBox(height: 6),
                          Text(subtitle,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                  fontSize: 13,
                                  color: scheme.onSurfaceVariant)),
                          const SizedBox(height: 26),
                          child,
                        ],
                      ),
                    ),
                    const SizedBox(height: 20),
                    Text('Write · 智能文章辅助创作',
                        style: TextStyle(
                            fontSize: 12, color: scheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _brand(ColorScheme scheme, {bool compact = false}) {
    final logo = compact ? 56.0 : 66.0;
    return Column(
      children: [
        Container(
          width: logo,
          height: logo,
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [scheme.primary, Color.lerp(scheme.primary, Colors.black, 0.18)!],
            ),
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: scheme.primary.withValues(alpha: 0.35),
                blurRadius: 20,
                offset: const Offset(0, 10),
              ),
            ],
          ),
          child: const Icon(Icons.edit_note_rounded,
              size: 38, color: Colors.white),
        ),
        const SizedBox(height: 16),
        Text(AppConstants.appName,
            style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.5,
                color: scheme.onSurface)),
        const SizedBox(height: 4),
        Text('智能文章辅助创作',
            style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
      ],
    );
  }

  Widget _glow(Color color, double size) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        gradient: RadialGradient(
          colors: [color, color.withValues(alpha: 0)],
        ),
      ),
    );
  }
}
