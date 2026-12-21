import 'dart:math';

/// 文本/字数工具
class TextUtils {
  TextUtils._();

  /// 统计字数：中文按字计，英文按单词计，忽略空白
  static int countWords(String text) {
    if (text.trim().isEmpty) return 0;
    final cjk = RegExp(r'[\u4e00-\u9fff\u3400-\u4dbf\uf900-\ufaff]');
    final word = RegExp(r'[A-Za-z0-9]+');
    int count = 0;
    count += cjk.allMatches(text).length;
    final withoutCjk = text.replaceAll(cjk, ' ');
    count += word.allMatches(withoutCjk).length;
    // 标点符号计入少量（可选，此处不额外计）
    return count;
  }

  /// 生成摘要
  static String excerpt(String text, {int length = 60}) {
    final clean = text.replaceAll(RegExp(r'[#*>`\-\n\r]'), ' ').trim();
    if (clean.length <= length) return clean;
    return '${clean.substring(0, length)}…';
  }

  /// 简单随机字符串
  static String randomId([int length = 8]) {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rand = Random();
    return List.generate(length, (_) => chars[rand.nextInt(chars.length)])
        .join();
  }
}

/// 日期工具
class DateUtils2 {
  DateUtils2._();

  static String now() => DateTime.now().toIso8601String();

  static String format(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${dt.year}-${two(dt.month)}-${two(dt.day)} ${two(dt.hour)}:${two(dt.minute)}';
  }

  /// 相对时间
  static String relative(DateTime dt) {
    final diff = DateTime.now().difference(dt);
    if (diff.inSeconds < 60) return '刚刚';
    if (diff.inMinutes < 60) return '${diff.inMinutes} 分钟前';
    if (diff.inHours < 24) return '${diff.inHours} 小时前';
    if (diff.inDays < 30) return '${diff.inDays} 天前';
    return '${dt.year}-${dt.month.toString().padLeft(2, '0')}-${dt.day.toString().padLeft(2, '0')}';
  }

  static DateTime? parse(String? s) => s == null ? null : DateTime.tryParse(s);
}
