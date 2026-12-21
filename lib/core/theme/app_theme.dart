import 'package:flutter/material.dart';

/// 应用主题构建：米白 + 墨绿（书卷风），支持自定义主题色与深色模式
class AppTheme {
  AppTheme._();

  static ThemeData light(Color seed) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
    ).copyWith(
      surface: const Color(0xFFFFFCF5),
      surfaceContainerLowest: const Color(0xFFFFFDF9),
      surfaceContainerLow: const Color(0xFFFBF7ED),
      surfaceContainer: const Color(0xFFF6F2E9),
      surfaceContainerHigh: const Color(0xFFF0EADD),
      outlineVariant: const Color(0xFFE3DCCB),
      onSurface: const Color(0xFF2B2B28),
    );

    return _base(scheme, const Color(0xFFF6F2E9));
  }

  static ThemeData dark(Color seed) {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.dark,
    ).copyWith(
      surface: const Color(0xFF232825),
      surfaceContainerLowest: const Color(0xFF181B19),
      surfaceContainerLow: const Color(0xFF1E211F),
      surfaceContainer: const Color(0xFF232825),
      surfaceContainerHigh: const Color(0xFF2A2F2C),
      outlineVariant: const Color(0xFF3A403C),
      onSurface: const Color(0xFFE8E4DA),
    );

    return _base(scheme, const Color(0xFF1B1F1D));
  }

  static ThemeData _base(ColorScheme scheme, Color scaffoldBg) {
    final isLight = scheme.brightness == Brightness.light;
    return ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      scaffoldBackgroundColor: scaffoldBg,
      splashFactory: InkSparkle.splashFactory,
      visualDensity: VisualDensity.standard,
      fontFamily: 'Microsoft YaHei',
      appBarTheme: AppBarTheme(
        backgroundColor: scaffoldBg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
        titleTextStyle: TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w600,
          color: scheme.onSurface,
        ),
        iconTheme: IconThemeData(color: scheme.onSurfaceVariant),
      ),
      cardTheme: CardThemeData(
        color: isLight ? const Color(0xFFFFFCF5) : const Color(0xFF232825),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: scheme.outlineVariant, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: scheme.outlineVariant,
        thickness: 1,
        space: 1,
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: isLight ? const Color(0xFFFFFFFF) : const Color(0xFF1E211F),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.outlineVariant),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        hintStyle: TextStyle(color: scheme.onSurfaceVariant.withValues(alpha: 0.6)),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle:
              const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          side: BorderSide(color: scheme.outlineVariant),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: scheme.primary,
          textStyle: const TextStyle(fontWeight: FontWeight.w600),
        ),
      ),
      listTileTheme: ListTileThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        iconColor: scheme.onSurfaceVariant,
      ),
      chipTheme: ChipThemeData(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
        // 深色模式：默认 chip 背景几乎与卡片同色，边框太淡导致不可见。
        // 显式给可见的标签色 + 深色下略亮的边框，保证对比度（§20 Bug 4）。
        labelStyle: TextStyle(
          fontSize: 12.5,
          color: scheme.onSurface,
        ),
        backgroundColor: isLight
            ? scheme.surfaceContainerLow
            : scheme.surfaceContainerHigh,
        selectedColor: scheme.primary.withValues(alpha: isLight ? 0.14 : 0.28),
        side: BorderSide(
          color: scheme.outlineVariant,
          width: 1,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: isLight ? const Color(0xFFFFFCF5) : const Color(0xFF232825),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
      scrollbarTheme: const ScrollbarThemeData(
        thumbVisibility: WidgetStatePropertyAll(false),
        thickness: WidgetStatePropertyAll(8),
        radius: Radius.circular(4),
      ),
    );
  }
}
