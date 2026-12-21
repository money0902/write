import '../../data/models/library_entry.dart';
import 'text_utils.dart';

/// 本书设定（人物 / 世界观 / 大纲）注入 AI 提示词的统一构建器。
///
/// §20 功能 5A：世界观设定注入。
/// 保持纯函数（仅依赖模型与文本工具），便于在小说工作台、
/// 通用文稿编辑器等多处复用，确保各处 AI 写作都能读到同一份设定。
///
/// [compact] = true 时压缩为「名称（定位/分类）：简介节选」用于常规续写；
/// 为 false 时展开全部结构化字段，供一致性检查等深度任务使用。
class BookContext {
  BookContext._();

  /// 硬上限，避免超长设定挤占正文/指令的上下文预算。
  static const int maxLength = 3000;

  static String build({
    required List<LibraryEntry> characters,
    required List<LibraryEntry> worlds,
    required List<LibraryEntry> outlines,
    String? prevTail,
    String? recap,
    bool compact = true,
  }) {
    final sb = StringBuffer();

    if (characters.isNotEmpty) {
      sb.writeln('【人物设定】');
      for (final e in characters) {
        if (compact) {
          final bits = <String>[
            if (e.field('role').isNotEmpty) e.field('role'),
            if (e.field('personality').isNotEmpty) e.field('personality'),
          ].join('，');
          final desc = e.content.trim();
          sb.writeln('${e.title}${bits.isNotEmpty ? '（$bits）' : ''}'
              '${desc.isNotEmpty ? '：${TextUtils.excerpt(desc, length: 60)}' : ''}');
        } else {
          sb.writeln(e.title);
          void kv(String label, String key) {
            final v = e.field(key);
            if (v.isNotEmpty) sb.writeln('  $label：$v');
          }

          kv('角色定位', 'role');
          kv('性别', 'gender');
          kv('年龄', 'age');
          kv('外貌', 'appearance');
          kv('性格', 'personality');
          kv('关系', 'relationships');
          if (e.content.trim().isNotEmpty) {
            sb.writeln('  简介：${e.content.trim()}');
          }
        }
      }
    }

    if (worlds.isNotEmpty) {
      sb.writeln('【世界观设定】');
      for (final e in worlds) {
        if (compact) {
          final cat = e.field('category');
          final desc = e.content.trim();
          sb.writeln('${e.title}${cat.isNotEmpty ? '（$cat）' : ''}'
              '${desc.isNotEmpty ? '：${TextUtils.excerpt(desc, length: 60)}' : ''}');
        } else {
          sb.writeln(e.title);
          final cat = e.field('category');
          if (cat.isNotEmpty) sb.writeln('  分类：$cat');
          final kw = e.field('keywords');
          if (kw.isNotEmpty) sb.writeln('  关键词：$kw');
          if (e.content.trim().isNotEmpty) sb.writeln('  ${e.content.trim()}');
        }
      }
    }

    if (outlines.isNotEmpty && compact) {
      final raw = outlines.first.field('raw').isNotEmpty
          ? outlines.first.field('raw')
          : outlines.first.content;
      if (raw.trim().isNotEmpty) {
        sb.writeln('【全书大纲】');
        sb.writeln(TextUtils.excerpt(raw, length: 600));
      }
    }

    if (prevTail != null && prevTail.trim().isNotEmpty) {
      sb.writeln('【上一章结尾】');
      sb.writeln(prevTail);
    }

    if (recap != null && recap.trim().isNotEmpty) {
      sb.writeln('【前情提要】');
      sb.writeln(recap.trim());
    }

    var s = sb.toString();
    if (s.length > maxLength) s = s.substring(0, maxLength);
    return s;
  }
}
