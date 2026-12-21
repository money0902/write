import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../data/models/document.dart';
import '../../data/models/volume_chapter.dart';

/// 导出工具：TXT / Markdown / DOCX / PDF（§20 Bug 7）
/// 支持整本（多章节拼接）与单章导出。
class ExportUtils {
  ExportUtils._();

  /// 生成整本书的纯文本（TXT）：按卷→章拼接，卷/章标题单独成行。
  static String buildPlainText(Document doc, List<Volume> volumes,
      List<Chapter> chapters, {int? onlyChapterId}) {
    final buf = StringBuffer();
    buf.writeln(doc.title);
    if (doc.summary.isNotEmpty) {
      buf.writeln();
      buf.writeln(doc.summary);
    }
    buf.writeln();
    buf.writeln('=' * 30);
    buf.writeln();

    final sorted = List<Chapter>.from(chapters)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final volById = {for (final v in volumes) v.id: v};
    final volOrder = <int?, List<Chapter>>{};
    for (final c in sorted) {
      if (onlyChapterId != null && c.id != onlyChapterId) continue;
      volOrder.putIfAbsent(c.volumeId, () => []).add(c);
    }

    for (final entry in volOrder.entries) {
      final vol = entry.key != null ? volById[entry.key] : null;
      if (vol != null) {
        buf.writeln('【${vol.title}】');
        buf.writeln();
      }
      for (final c in entry.value) {
        buf.writeln('  ${c.title}');
        buf.writeln();
        buf.writeln(c.content);
        buf.writeln();
      }
    }
    return buf.toString();
  }

  /// 生成整本书的 Markdown：卷为 H1、章为 H2，正文原样保留。
  static String buildMarkdown(Document doc, List<Volume> volumes,
      List<Chapter> chapters, {int? onlyChapterId}) {
    final buf = StringBuffer();
    buf.writeln('# ${doc.title}');
    if (doc.summary.isNotEmpty) {
      buf.writeln();
      buf.writeln('> ${doc.summary}');
    }
    buf.writeln();

    final sorted = List<Chapter>.from(chapters)
      ..sort((a, b) => a.sortOrder.compareTo(b.sortOrder));
    final volById = {for (final v in volumes) v.id: v};
    final volOrder = <int?, List<Chapter>>{};
    for (final c in sorted) {
      if (onlyChapterId != null && c.id != onlyChapterId) continue;
      volOrder.putIfAbsent(c.volumeId, () => []).add(c);
    }

    for (final entry in volOrder.entries) {
      final vol = entry.key != null ? volById[entry.key] : null;
      if (vol != null) {
        buf.writeln('## ${vol.title}');
        buf.writeln();
      }
      for (final c in entry.value) {
        buf.writeln('### ${c.title}');
        buf.writeln();
        buf.writeln(c.content);
        buf.writeln();
      }
    }
    return buf.toString();
  }

  /// 导出为 .docx（最小合法包：ContentTypes + rels + document.xml）。
  /// 返回内存中的字节，调用方自行落盘。
  static Future<Uint8List> buildDocx(Document doc, List<Volume> volumes,
      List<Chapter> chapters,
      {int? onlyChapterId}) async {
    final text = buildPlainText(doc, volumes, chapters,
        onlyChapterId: onlyChapterId);
    final archive = Archive();

    const contentTypes = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
  <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
  <Default Extension="xml" ContentType="application/xml"/>
  <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
</Types>''';

    const rels = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
  <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
</Relationships>''';

    // 正文：按行拆成 <w:p>，空行也保留段落。
    final paragraphs = text.split('\n').map((line) {
      final escaped = line
          .replaceAll('&', '&amp;')
          .replaceAll('<', '&lt;')
          .replaceAll('>', '&gt;');
      return '<w:p><w:r><w:t xml:space="preserve">$escaped</w:t></w:r></w:p>';
    }).join();

    final document = '''<?xml version="1.0" encoding="UTF-8" standalone="yes"?>
<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">
  <w:body>
    $paragraphs
  </w:body>
</w:document>''';

    archive.addFile(
        ArchiveFile('[Content_Types].xml', contentTypes.length, contentTypes.codeUnits));
    archive.addFile(
        ArchiveFile('_rels/.rels', rels.length, rels.codeUnits));
    archive.addFile(
        ArchiveFile('word/document.xml', document.length, document.codeUnits));

    final zip = ZipEncoder().encode(archive);
    if (zip == null) {
      throw StateError('DOCX 压缩失败');
    }
    return Uint8List.fromList(zip);
  }

  /// 导出为 .pdf（使用 pdf 包，支持中文字体需外部字体；这里用内置 Helvetica，
  /// 中文可能显示为方块——优先级低于 TXT/MD/DOCX，后续可替换为思源黑体）。
  static Future<Uint8List> buildPdf(Document doc, List<Volume> volumes,
      List<Chapter> chapters,
      {int? onlyChapterId}) async {
    final pdf = pw.Document();
    final text = buildPlainText(doc, volumes, chapters,
        onlyChapterId: onlyChapterId);
    final lines = text.split('\n');

    // 分页：每页约 45 行
    const perPage = 45;
    for (var i = 0; i < lines.length; i += perPage) {
      final end = (i + perPage).clamp(0, lines.length);
      final pageLines = lines.sublist(i, end);
      pdf.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          margin: const pw.EdgeInsets.all(36),
          build: (ctx) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              for (final line in pageLines)
                pw.Text(line,
                    style: const pw.TextStyle(fontSize: 11)),
            ],
          ),
        ),
      );
    }
    return pdf.save();
  }

  /// 组装默认文件名：{书名}_{yyyyMMdd_HHmmss}.{ext}
  static String defaultFileName(String title, String ext) {
    final ts = DateFormat('yyyyMMdd_HHmmss').format(DateTime.now());
    final safe = title.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
    return '${safe}_$ts.$ext';
  }

  /// 保存到「文档/write导出/」目录，返回绝对路径。
  static Future<String> saveToLocal(String fileName, List<int> bytes) async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'write导出'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    final file = File(p.join(dir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    return file.path;
  }
}
