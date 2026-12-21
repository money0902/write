/// 文本差异对比工具（§20 功能 2A）
/// 基于行的 LCS 动态规划，输出 DiffLine 列表供 UI 渲染。
enum DiffType { equal, insert, delete }

class DiffLine {
  final DiffType type;
  final String text;
  final int? oldLine;
  final int? newLine;
  const DiffLine(this.type, this.text, {this.oldLine, this.newLine});
}

class DiffResult {
  final List<DiffLine> lines;
  final int added;
  final int removed;
  const DiffResult(this.lines, this.added, this.removed);
}

class DiffUtils {
  DiffUtils._();

  static DiffResult diff(String oldText, String newText) {
    final a = oldText.split('\n');
    final b = newText.split('\n');
    final n = a.length;
    final m = b.length;

    // LCS 表
    final lcs = List.generate(n + 1, (_) => List<int>.filled(m + 1, 0));
    for (var i = n - 1; i >= 0; i--) {
      for (var j = m - 1; j >= 0; j--) {
        if (a[i] == b[j]) {
          lcs[i][j] = lcs[i + 1][j + 1] + 1;
        } else {
          lcs[i][j] = lcs[i + 1][j] > lcs[i][j + 1]
              ? lcs[i + 1][j]
              : lcs[i][j + 1];
        }
      }
    }

    final out = <DiffLine>[];
    var i = 0;
    var j = 0;
    var added = 0;
    var removed = 0;
    while (i < n && j < m) {
      if (a[i] == b[j]) {
        out.add(DiffLine(DiffType.equal, a[i], oldLine: i + 1, newLine: j + 1));
        i++;
        j++;
      } else if (lcs[i + 1][j] >= lcs[i][j + 1]) {
        out.add(DiffLine(DiffType.delete, a[i], oldLine: i + 1));
        removed++;
        i++;
      } else {
        out.add(DiffLine(DiffType.insert, b[j], newLine: j + 1));
        added++;
        j++;
      }
    }
    while (i < n) {
      out.add(DiffLine(DiffType.delete, a[i], oldLine: i + 1));
      removed++;
      i++;
    }
    while (j < m) {
      out.add(DiffLine(DiffType.insert, b[j], newLine: j + 1));
      added++;
      j++;
    }
    return DiffResult(out, added, removed);
  }
}
