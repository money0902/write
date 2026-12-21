/// 章节自动编号：阿拉伯数字 → 中文（第一章 / 第十一章 / 第二十一章 …）
class ChapterNumber {
  ChapterNumber._();

  static const List<String> _d = [
    '零',
    '一',
    '二',
    '三',
    '四',
    '五',
    '六',
    '七',
    '八',
    '九',
  ];

  /// 1 → 一，11 → 十一，21 → 二十一，100 → 一百
  static String chinese(int n) {
    if (n <= 0) return '零';
    if (n < 10) return _d[n];
    if (n < 20) return '十${n == 10 ? '' : _d[n % 10]}';
    if (n < 100) {
      final t = _d[n ~/ 10];
      final o = n % 10;
      return '$t十${o == 0 ? '' : _d[o]}';
    }
    if (n < 1000) {
      final h = n ~/ 100;
      final rest = n % 100;
      var s = '${_d[h]}百';
      if (rest == 0) return s;
      if (rest < 10) return '$s零${_d[rest]}';
      return '$s${chinese(rest)}';
    }
    return n.toString();
  }

  /// 序号（从 1 开始）→ 「第一章」
  static String label(int index1Based, {String unit = '章'}) =>
      '第${chinese(index1Based)}$unit';
}
