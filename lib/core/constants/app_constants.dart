import 'package:flutter/material.dart';

/// 应用常量
class AppConstants {
  AppConstants._();

  static const String appName = 'Write';
  static const String appFullName = 'Write · 智能写作助手';
  static const String version = '1.0.0';

  static const String dbFileName = 'write.db';
  static const int dbVersion = 6;

  // 文档结构类型
  static const String structureFlat = 'flat';
  static const String structureChaptered = 'chaptered';

  // 文稿类型
  static const String docTypeNovel = 'novel'; // 小说
  static const String docTypeEssay = 'essay'; // 作文
  static const String docTypeGeneral = 'general'; // 普通文稿

  // 文稿状态
  static const String statusDraft = 'draft'; // 草稿
  static const String statusSerial = 'serial'; // 连载中
  static const String statusCompleted = 'completed'; // 已完结

  // 章节状态
  static const String chapterDraft = 'draft'; // 草稿
  static const String chapterDone = 'done'; // 已完稿
  static const String chapterPublished = 'published'; // 已发布

  // 设定资料库条目类型
  static const String libCharacter = 'character'; // 人物角色卡
  static const String libWorld = 'world'; // 世界观设定
  static const String libInspiration = 'inspiration'; // 灵感素材
  static const String libTimeline = 'timeline'; // 剧情时间线
  static const String libOutline = 'outline'; // 本书大纲
  static const String libClue = 'clue'; // 伏笔 / 线索追踪

  /// 小说题材（用于创建向导与书架标签）
  static const List<String> novelGenres = [
    '玄幻',
    '仙侠',
    '都市',
    '言情',
    '悬疑',
    '科幻',
    '历史',
    '游戏',
    '校园',
    '其他',
  ];
}

/// 默认主题色（墨绿）
class AppColors {
  AppColors._();

  static const int defaultSeed = 0xFF2F5D50; // 墨绿

  static const Color riceWhite = Color(0xFFF6F2E9); // 米白背景
  static const Color riceWhiteDark = Color(0xFF1B1F1D); // 深色背景
  static const Color inkGreen = Color(0xFF2F5D50); // 墨绿主色
  static const Color olive = Color(0xFF8A9A5B);
  static const Color gold = Color(0xFFB08D57);

  /// 可选主题色预设
  static const List<ThemeColorOption> presets = [
    ThemeColorOption('墨绿', Color(0xFF2F5D50)),
    ThemeColorOption('竹青', Color(0xFF4A7C6F)),
    ThemeColorOption('黛蓝', Color(0xFF3A5A78)),
    ThemeColorOption('朱砂', Color(0xFFA4472F)),
    ThemeColorOption('琥珀', Color(0xFFB07A2F)),
    ThemeColorOption('紫檀', Color(0xFF6B4E71)),
    ThemeColorOption('墨黑', Color(0xFF3A3A3A)),
  ];
}

class ThemeColorOption {
  final String name;
  final Color color;
  const ThemeColorOption(this.name, this.color);
}
