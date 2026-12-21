import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants/app_constants.dart';

/// 主题状态：深色模式 + 自定义主题色（持久化）
class ThemeProvider extends ChangeNotifier {
  static const _kModeKey = 'theme_mode';
  static const _kSeedKey = 'theme_seed';

  ThemeMode _mode = ThemeMode.light;
  Color _seed = const Color(AppColors.defaultSeed);
  bool _loaded = false;

  ThemeMode get mode => _mode;
  Color get seed => _seed;
  bool get loaded => _loaded;
  bool get isDark => _mode == ThemeMode.dark;

  ThemeProvider() {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final mode = prefs.getString(_kModeKey);
    if (mode == 'dark') _mode = ThemeMode.dark;
    if (mode == 'light') _mode = ThemeMode.light;
    if (mode == 'system') _mode = ThemeMode.system;
    final seed = prefs.getInt(_kSeedKey);
    if (seed != null) _seed = Color(seed);
    _loaded = true;
    notifyListeners();
  }

  Future<void> setMode(ThemeMode mode) async {
    _mode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kModeKey, mode.name);
  }

  Future<void> toggleDark() async {
    await setMode(isDark ? ThemeMode.light : ThemeMode.dark);
  }

  Future<void> setSeed(Color color) async {
    _seed = color;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kSeedKey, color.toARGB32());
  }
}
