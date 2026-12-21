import 'package:flutter/material.dart';

/// 窗口尺寸分级。
///
/// 手机：宽度 < 600dp
/// 平板：600dp <= 宽度 < 1024dp
/// 桌面：宽度 >= 1024dp（保持原有 Windows 布局不变）
enum AppSizeClass { phone, tablet, desktop }

/// 全局响应式断点与尺寸工具。
///
/// 约定：桌面端（>= 1024dp）必须走原有布局，窄屏才启用新布局，
/// 避免影响已经完成的 PC 端体验。
abstract final class AppLayout {
  static const double phoneMaxWidth = 600;
  static const double tabletMaxWidth = 1024;

  static AppSizeClass sizeOf(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width < phoneMaxWidth) return AppSizeClass.phone;
    if (width < tabletMaxWidth) return AppSizeClass.tablet;
    return AppSizeClass.desktop;
  }

  static bool isPhone(BuildContext context) =>
      sizeOf(context) == AppSizeClass.phone;

  static bool isTablet(BuildContext context) =>
      sizeOf(context) == AppSizeClass.tablet;

  static bool isDesktop(BuildContext context) =>
      sizeOf(context) == AppSizeClass.desktop;

  /// 页面左右内边距：手机更紧凑。
  static EdgeInsets pagePadding(BuildContext context) => isPhone(context)
      ? const EdgeInsets.fromLTRB(16, 12, 16, 0)
      : const EdgeInsets.fromLTRB(24, 20, 24, 0);

  /// 对话框内容宽度：不超过屏幕可用宽度。
  static double dialogWidth(BuildContext context, double preferred) {
    final available = MediaQuery.sizeOf(context).width - 72;
    return preferred < available ? preferred : available;
  }

  /// 对话框内容高度：横屏或小屏幕时避免超出可用高度。
  static double dialogHeight(BuildContext context, double preferred) {
    final available = MediaQuery.sizeOf(context).height * 0.6;
    return preferred < available ? preferred : available;
  }

  /// 内容最大宽度（阅读类页面用，避免平板上过于松散）。
  static double readingWidth(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= tabletMaxWidth) return 980;
    return width;
  }

  /// 底部安全区 + 导航栏占位后的可用高度。
  static double keyboardInset(BuildContext context) =>
      MediaQuery.viewInsetsOf(context).bottom;
}
