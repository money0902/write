import 'package:flutter_test/flutter_test.dart';
import 'package:write/core/utils/text_utils.dart';

void main() {
  group('TextUtils.countWords', () {
    test('空文本返回 0', () {
      expect(TextUtils.countWords(''), 0);
      expect(TextUtils.countWords('   '), 0);
    });

    test('中文按字计数', () {
      expect(TextUtils.countWords('你好世界'), 4);
    });

    test('英文按单词计数', () {
      expect(TextUtils.countWords('hello world'), 2);
    });

    test('中英文混排', () {
      expect(TextUtils.countWords('你好 hello 世界'), 5);
    });
  });

  group('TextUtils.excerpt', () {
    test('超长文本截断并加省略号', () {
      final result = TextUtils.excerpt('a' * 100, length: 10);
      expect(result.endsWith('…'), true);
      expect(result.length, 11);
    });
  });
}
