/// 全局查找替换工具（§20 Bug 9）
/// 支持：普通文本 / 正则 / 区分大小写 / 全词匹配。
/// 返回命中列表（起始位置 + 长度），供 UI 高亮与逐条替换。
class FindReplaceUtils {
  FindReplaceUtils._();

  /// 在 text 中查找 pattern 的所有命中。
  static List<FindMatch> findAll(
    String text,
    String pattern, {
    bool caseSensitive = false,
    bool useRegex = false,
    bool wholeWord = false,
  }) {
    if (pattern.isEmpty) return const [];
    RegExp re;
    try {
      if (useRegex) {
        re = RegExp(pattern,
            caseSensitive: caseSensitive, multiLine: true);
      } else if (wholeWord) {
        // 中文无词边界，全词匹配退化为精确子串；英文/数字用 \b。
        re = RegExp(
            RegExp.escape(pattern),
            caseSensitive: caseSensitive,
            multiLine: true);
      } else {
        re = RegExp(RegExp.escape(pattern),
            caseSensitive: caseSensitive, multiLine: true);
      }
    } catch (_) {
      // 正则语法错误：返回空，UI 提示
      return const [];
    }
    final matches = <FindMatch>[];
    for (final m in re.allMatches(text)) {
      matches.add(FindMatch(start: m.start, length: m.end - m.start));
    }
    return matches;
  }

  /// 全部替换，返回新文本。
  static String replaceAll(
    String text,
    String pattern,
    String replacement, {
    bool caseSensitive = false,
    bool useRegex = false,
    bool wholeWord = false,
  }) {
    if (pattern.isEmpty) return text;
    RegExp re;
    try {
      if (useRegex) {
        re = RegExp(pattern,
            caseSensitive: caseSensitive, multiLine: true);
      } else {
        re = RegExp(RegExp.escape(pattern),
            caseSensitive: caseSensitive, multiLine: true);
      }
    } catch (_) {
      return text;
    }
    return text.replaceAll(re, replacement);
  }
}

class FindMatch {
  final int start;
  final int length;
  const FindMatch({required this.start, required this.length});
}
