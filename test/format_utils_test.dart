import 'package:flutter_test/flutter_test.dart';
import 'package:write/core/utils/format_utils.dart';

void main() {
  group('TextFormatter.format', () {
    test('首行缩进两格，非空白段统一缩进', () {
      final out = TextFormatter.format('第一段\n第二段', const FormatOptions());
      expect(out, '${TextFormatter.indent}第一段\n${TextFormatter.indent}第二段');
    });

    test('标题/引用/列表不缩进', () {
      final out = TextFormatter.format(
        '# 标题\n> 引用\n- 列表项\n1. 有序',
        const FormatOptions(),
      );
      final lines = out.split('\n');
      expect(lines[0], '# 标题');
      expect(lines[1], '> 引用');
      expect(lines[2], '- 列表项');
      expect(lines[3], '1. 有序');
    });

    test('连续省略号归一为中文省略号', () {
      final out = TextFormatter.format('他说...然后走了....结束', const FormatOptions());
      expect(out.contains('……'), isTrue);
      expect(out.contains('...'), isFalse);
    });

    test('成对 ASCII 引号转中文弯引号，且换行后重置', () {
      final out = TextFormatter.format('他说"你好"。\n她答"嗯"。', const FormatOptions());
      expect(out.contains('“你好”'), isTrue);
      expect(out.contains('“嗯”'), isTrue);
    });

    test('多余空行折叠为一个，并去掉文首空行', () {
      final out = TextFormatter.format('\n\n\nA\n\n\n\n\nB', const FormatOptions());
      expect(out, '${TextFormatter.indent}A\n\n${TextFormatter.indent}B');
    });

    test('行尾空白被裁掉', () {
      final out = TextFormatter.format('正文   \t', const FormatOptions());
      expect(out, '${TextFormatter.indent}正文');
    });

    test('已带全角缩进的行不重复缩进', () {
      final out = TextFormatter.format('${TextFormatter.indent}已有缩进', const FormatOptions());
      expect(out, '${TextFormatter.indent}已有缩进');
    });

    test('关闭所有选项时仅保留原文（除换行归一）', () {
      const off = FormatOptions(
        trimTrailing: false,
        collapseBlank: false,
        indentParagraphs: false,
        normalizeEllipsis: false,
        normalizeQuotes: false,
      );
      const src = '他说"a"...\n\n\n  尾  ';
      final out = TextFormatter.format(src, off);
      expect(out.contains('...'), isTrue);
      expect(out.contains('"a"'), isTrue);
      expect(out.contains(TextFormatter.indent), isFalse);
    });

    test('空串返回空串', () {
      expect(TextFormatter.format('', const FormatOptions()), '');
    });

    test('CRLF 归一为 LF', () {
      final out = TextFormatter.format('A\r\nB', const FormatOptions());
      expect(out.contains('\r'), isFalse);
    });
  });

  group('FormatOptions.copyWith', () {
    test('只覆盖指定字段', () {
      const base = FormatOptions();
      final modified = base.copyWith(indentParagraphs: false);
      expect(modified.indentParagraphs, isFalse);
      expect(modified.trimTrailing, base.trimTrailing);
      expect(modified.normalizeQuotes, base.normalizeQuotes);
    });
  });
}
