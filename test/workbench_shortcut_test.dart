import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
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

Future<void> _combo(WidgetTester t, LogicalKeyboardKey key) async {
  await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
  await t.sendKeyDownEvent(key);
  await t.sendKeyUpEvent(key);
  await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
}

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('工作台快捷键：Ctrl+S 保存、Ctrl+F 查找替换，且不吞正常输入', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late int bookId;
    late DocumentProvider dp;
    late LibraryProvider lp;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_kbd_');
      final path = '${dir.path}${Platform.pathSeparator}s.db';
      final app = AppDatabase.forTest(path);
      final docs = DocumentRepository(app);
      final lib = LibraryRepository(app);
      dp = DocumentProvider(docs, lib);
      lp = LibraryProvider(lib);
      await dp.init('user-1');
      await lp.init('user-1');
      final book = await dp.createNovel(title: '快捷键测试书');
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
    // .first = 章节名，.last = 正文
    await tester.enterText(fields.last, '第一段正文内容，测试输入。');
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('查找替换'), findsNothing, reason: '默认不应打开查找替换');

    // --- Ctrl+S：立即保存，底部状态栏出现"已保存" ---
    await _combo(tester, LogicalKeyboardKey.keyS);
    await _settle(tester, const Duration(milliseconds: 800),
        const Duration(milliseconds: 200));
    expect(find.textContaining('已保存'), findsWidgets,
        reason: 'Ctrl+S 应触发保存并更新底部状态栏');

    // --- Ctrl+F：打开查找替换弹窗，且快捷键没被输入框吞掉 ---
    await _combo(tester, LogicalKeyboardKey.keyF);
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('查找替换'), findsOneWidget, reason: 'Ctrl+F 应打开查找替换');

    // 关掉弹窗后再输一次，确认输入链路没被 Shortcuts 破坏
    Navigator.of(tester.element(find.text('查找替换'))).pop();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.enterText(fields.last, '补丁后的正文');
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<TextField>(fields.last).controller!.text,
        '补丁后的正文',
        reason: '快捷键介入后正常输入应不受影响');

    expect(tester.takeException(), isNull, reason: '快捷键不应抛异常');

    // 让自动保存定时器跑完，避免 pending timer
    await _settle(tester, const Duration(milliseconds: 2500),
        const Duration(milliseconds: 300));
  }, timeout: const Timeout(Duration(seconds: 90)));
}
