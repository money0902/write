/// 自动排版：把中文写作里常见的格式问题一次性规范。
///
/// 纯函数实现，便于单元测试与在工作台/编辑器复用。
class FormatOptions {
  final bool trimTrailing;
  final bool collapseBlank;
  final bool indentParagraphs;
  final bool normalizeEllipsis;
  final bool normalizeQuotes;

  const FormatOptions({
    this.trimTrailing = true,
    this.collapseBlank = true,
    this.indentParagraphs = true,
    this.normalizeEllipsis = true,
    this.normalizeQuotes = true,
  });

  FormatOptions copyWith({
    bool? trimTrailing,
    bool? collapseBlank,
    bool? indentParagraphs,
    bool? normalizeEllipsis,
    bool? normalizeQuotes,
  }) =>
      FormatOptions(
        trimTrailing: trimTrailing ?? this.trimTrailing,
        collapseBlank: collapseBlank ?? this.collapseBlank,
        indentParagraphs: indentParagraphs ?? this.indentParagraphs,
        normalizeEllipsis: normalizeEllipsis ?? this.normalizeEllipsis,
        normalizeQuotes: normalizeQuotes ?? this.normalizeQuotes,
      );
}

class TextFormatter {
  TextFormatter._();

  /// 全角缩进：两个全角空格（中文小说首行缩进惯例）。
  static const String indent = '\u3000\u3000';

  static String format(String input, FormatOptions o) {
    if (input.isEmpty) return input;
    var text = input.replaceAll('\r\n', '\n').replaceAll('\r', '\n');

    if (o.normalizeEllipsis) {
      text = text.replaceAll(RegExp(r'\.{2,}'), '……');
    }
    if (o.normalizeQuotes) {
      text = _quotes(text);
    }

    var lines = text.split('\n');
    if (o.trimTrailing) {
      lines = lines.map((l) => l.replaceAll(RegExp(r'[ \t]+$'), '')).toList();
    }

    final out = <String>[];
    var blankRun = 0;
    for (var line in lines) {
      final trimmed = line.trim();
      if (trimmed.isEmpty) {
        blankRun++;
        if (o.collapseBlank && blankRun > 1) continue;
        out.add('');
        continue;
      }
      blankRun = 0;
      if (o.indentParagraphs && _shouldIndent(trimmed)) {
        // 注意：不能用 trimmed.startsWith(...) 判断——String.trim() 会把
        // 全角空格 U+3000 也去掉，导致永远判断为"未缩进"而重复叠加/漏加。
        if (!line.startsWith(indent)) {
          line = '$indent$trimmed';
        } else {
          line = line.trimRight();
        }
      } else {
        line = line.trimRight();
      }
      out.add(line);
    }
    // 去掉文首多余空行
    while (out.isNotEmpty && out.first.isEmpty) {
      out.removeAt(0);
    }
    return out.join('\n');
  }

  /// 不应缩进的行：Markdown 标题/列表/引用、已经带缩进的行、纯符号分隔线。
  static bool _shouldIndent(String trimmed) {
    final c = trimmed[0];
    if ('#>-*+`|'.contains(c)) return false;
    if (RegExp(r'^\d+[.、)）]').hasMatch(trimmed)) return false;
    if (RegExp(r'^[-=*_~]{3,}$').hasMatch(trimmed)) return false;
    return true;
  }

  /// 把成对的 ASCII 引号转成中文弯引号。
  static String _quotes(String s) {
    final buf = StringBuffer();
    var dq = true; // 下一个双引号是 "开"
    var sq = true;
    for (var i = 0; i < s.length; i++) {
      final ch = s[i];
      if (ch == '"') {
        buf.write(dq ? '\u201C' : '\u201D');
        dq = !dq;
      } else if (ch == "'") {
        buf.write(sq ? '\u2018' : '\u2019');
        sq = !sq;
      } else {
        buf.write(ch);
        // 换行重置配对状态，避免跨段落错配
        if (ch == '\n') {
          dq = true;
          sq = true;
        }
      }
    }
    return buf.toString();
  }
}
