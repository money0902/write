import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_widget/markdown_widget.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:write/data/database/app_database.dart';
import 'package:write/data/repositories/document_repository.dart';
import 'package:write/data/repositories/library_repository.dart';
import 'package:write/features/novel/novel_workbench_page.dart';
import 'package:write/providers/document_provider.dart';
import 'package:write/providers/library_provider.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('DIAG 顶部工具条右侧留白', (tester) async {
    tester.view.physicalSize = const Size(1578, 908);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late int bookId;
    late DocumentProvider dp;
    late LibraryProvider lp;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_diag_');
      final path = '${dir.path}${Platform.pathSeparator}d.db';
      final app = AppDatabase.forTest(path);
      final docs = DocumentRepository(app);
      final lib = LibraryRepository(app);
      dp = DocumentProvider(docs, lib);
      lp = LibraryProvider(lib);
      await dp.init('user-1');
      await lp.init('user-1');
      final book = await dp.createNovel(title: 'test');
      bookId = book.id!;
    });

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: dp),
        ChangeNotifierProvider.value(value: lp),
      ],
      child: MaterialApp(home: NovelWorkbenchPage(documentId: bookId)),
    ));

    await tester.runAsync(() async {
      final until = DateTime.now().add(const Duration(milliseconds: 1500));
      while (DateTime.now().isBefore(until)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 300));
      }
    });

    final save = find.widgetWithText(FilledButton, '保存');
    final rect = tester.getRect(save);
    final size = tester.view.physicalSize / tester.view.devicePixelRatio;
    final gap = size.width - rect.right;
    // ignore: avoid_print
    print('=== 窗口逻辑尺寸: $size');
    // ignore: avoid_print
    print('=== 保存按钮 rect: $rect  右侧留白: $gap');
    expect(gap < 40, isTrue, reason: '右上角图标组应紧贴右上角（右侧留白应 < 40px）');

    for (final tip in ['AI 写作助手', '阅读模式', '专注模式', '版本历史', '本书设定']) {
      final f = find.byTooltip(tip);
      if (f.evaluate().isNotEmpty) {
        // ignore: avoid_print
        print('=== $tip rect: ${tester.getRect(f)}');
      }
    }

    // ---- 阅读模式：必须渲染出正文，不能空白 ----
    await tester.enterText(
        find.descendant(
            of: find.byType(NovelWorkbenchPage), matching: find.byType(TextField)).last,
        '# 标题\n\n第一段**正文**内容。');
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byTooltip('阅读模式'));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    final readErr = tester.takeException();
    // ignore: avoid_print
    print('=== 阅读模式异常: $readErr ===');
    // ignore: avoid_print
    print('=== MarkdownWidget 数量: ${find.byType(MarkdownWidget).evaluate().length} ===');
    expect(readErr, isNull, reason: '阅读模式不应抛异常（否则整块空白）');
    expect(find.byType(MarkdownWidget), findsOneWidget,
        reason: '阅读模式应渲染 Markdown 预览');
    await tester.pump(const Duration(milliseconds: 50));
    expect(tester.takeException(), isNull,
        reason: '阅读模式布局不应报错（ListView 不能嵌在 SingleChildScrollView 里）');

    // 让正文自动保存定时器（1200ms）跑完，避免留下 pending timer
    await tester.runAsync(() async {
      final until = DateTime.now().add(const Duration(milliseconds: 1800));
      while (DateTime.now().isBefore(until)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 300));
      }
    });
  }, timeout: const Timeout(Duration(seconds: 60)));
}
