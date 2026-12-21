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

Future<void> _settle(WidgetTester t, Duration real, Duration fake) async {
  await t.runAsync(() async {
    final until = DateTime.now().add(real);
    while (DateTime.now().isBefore(until)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await t.pump(fake);
    }
  });
}

String _longText() {
  final buf = StringBuffer();
  for (var i = 0; i < 60; i++) {
    buf.writeln('## 第${i + 1}节\n');
    buf.writeln('这是第 ${i + 1} 段正文内容，用来把编辑区和预览区都撑出滚动条。');
    buf.writeln();
  }
  return buf.toString();
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('阅读模式：编辑区滚动按比例带动预览，反向也同步；开关可关掉同步', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late int bookId;
    late DocumentProvider dp;
    late LibraryProvider lp;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_sync_');
      final path = '${dir.path}${Platform.pathSeparator}s.db';
      final app = AppDatabase.forTest(path);
      final docs = DocumentRepository(app);
      final lib = LibraryRepository(app);
      dp = DocumentProvider(docs, lib);
      lp = LibraryProvider(lib);
      await dp.init('user-1');
      await lp.init('user-1');
      final book = await dp.createNovel(title: '同步滚动测试书');
      bookId = book.id!;
    });

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: dp),
        ChangeNotifierProvider.value(value: lp),
      ],
      child: MaterialApp(home: NovelWorkbenchPage(documentId: bookId)),
    ));

    await _settle(tester, const Duration(milliseconds: 1500),
        const Duration(milliseconds: 300));

    final fields = find.descendant(
        of: find.byType(NovelWorkbenchPage), matching: find.byType(TextField));
    await tester.enterText(fields.last, _longText());
    await tester.pump(const Duration(milliseconds: 100));

    // 打开阅读模式
    await tester.tap(find.byTooltip('阅读模式'));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(MarkdownWidget), findsOneWidget);

    final mdState = tester.state<MarkdownWidgetState>(find.byType(MarkdownWidget));
    // 等预览内容布局完成
    await tester.pump(const Duration(milliseconds: 200));
    final previewMax = mdState.controller.position.maxScrollExtent;
    // ignore: avoid_print
    print('=== 预览 maxScrollExtent: $previewMax ===');
    expect(previewMax > 0, isTrue, reason: '预览区应可滚动（长文撑出滚动条）');

    // 编辑区滚动 → 预览跟随
    final scrollable = find.descendant(
        of: fields.last, matching: find.byType(Scrollable));
    final editorPos = tester.state<ScrollableState>(scrollable).position;
    expect(editorPos.maxScrollExtent > 0, isTrue,
        reason: '编辑区应可滚动（长文撑出滚动条）');
    editorPos.jumpTo(editorPos.maxScrollExtent * 0.5);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final ratioPreview =
        mdState.controller.offset / mdState.controller.position.maxScrollExtent;
    // ignore: avoid_print
    print('=== 编辑区滚到 50% → 预览 offset=${mdState.controller.offset} 比例=$ratioPreview ===');
    expect((ratioPreview - 0.5).abs() < 0.08, isTrue,
        reason: '编辑区滚动一半，预览应大致跟随到一半（比例误差 < 8%）');

    // 预览滚动 → 编辑区跟随
    mdState.controller.jumpTo(mdState.controller.position.maxScrollExtent * 0.8);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final ratioEditor = editorPos.pixels / editorPos.maxScrollExtent;
    // ignore: avoid_print
    print('=== 预览滚到 80% → 编辑 offset=${editorPos.pixels} 比例=$ratioEditor ===');
    expect((ratioEditor - 0.8).abs() < 0.08, isTrue,
        reason: '预览滚动 80%，编辑区应大致跟随到 80%（比例误差 < 8%）');

    expect(tester.takeException(), isNull, reason: '同步滚动不应抛异常');

    // 关掉同步开关后，编辑区滚动不应再带动预览
    // §26：同步滚动已从顶栏图标收进"更多操作"菜单
    await tester.tap(find.byTooltip('更多操作'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    await tester.tap(find.text('同步滚动：开'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    final beforeOff = mdState.controller.offset;
    editorPos.jumpTo(0);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    // ignore: avoid_print
    print('=== 关闭同步后: 编辑=0 预览仍为 $beforeOff ===');
    expect(mdState.controller.offset, beforeOff,
        reason: '关闭同步后预览不应被编辑区带动');

    expect(tester.takeException(), isNull);

    // 让自动保存定时器跑完，避免 pending timer
    await _settle(tester, const Duration(milliseconds: 2000),
        const Duration(milliseconds: 300));
  }, timeout: const Timeout(Duration(seconds: 90)));
}
