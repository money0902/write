import 'package:flutter_test/flutter_test.dart';
import 'package:write/core/utils/book_context.dart';
import 'package:write/data/models/library_entry.dart';

LibraryEntry _entry(String type, String title, {String content = ''}) =>
    LibraryEntry(
      userId: 'u',
      type: type,
      title: title,
      content: content,
      createdAt: '2024-01-01 00:00:00',
      updatedAt: '2024-01-01 00:00:00',
    );

void main() {
  group('BookContext.build', () {
    test('注入人物/世界观/大纲', () {
      final out = BookContext.build(
        characters: [_entry('character', '林澈', content: '男主角')],
        worlds: [_entry('world', '青云宗')],
        outlines: [_entry('outline', '主线纲要', content: '第一卷大纲')],
      );
      expect(out.contains('【人物设定】'), isTrue);
      expect(out.contains('林澈'), isTrue);
      expect(out.contains('【世界观设定】'), isTrue);
      expect(out.contains('青云宗'), isTrue);
      expect(out.contains('【全书大纲】'), isTrue);
      expect(out.contains('第一卷大纲'), isTrue);
    });

    test('前情提要为空/空白时不出现在结果里', () {
      final out = BookContext.build(
        characters: const [],
        worlds: const [],
        outlines: const [],
        recap: '   ',
      );
      expect(out.contains('【前情提要】'), isFalse);
    });

    test('前情提要与上一章结尾被注入且顺序为 结尾→提要', () {
      final out = BookContext.build(
        characters: const [],
        worlds: const [],
        outlines: const [],
        prevTail: '上一章最后一句。',
        recap: '第1章 开端：主角登场；第2章 转折：危机降临。',
      );
      expect(out.contains('【上一章结尾】'), isTrue);
      expect(out.contains('【前情提要】'), isTrue);
      expect(out.indexOf('【上一章结尾】') < out.indexOf('【前情提要】'), isTrue);
      expect(out.contains('主角登场'), isTrue);
    });

    test('超过上限时截断到 maxLength', () {
      final long = '啊' * 5000;
      final out = BookContext.build(
        characters: [_entry('character', '甲', content: long)],
        worlds: const [],
        outlines: const [],
        compact: false,
      );
      expect(out.length, BookContext.maxLength);
    });
  });
}
