import 'dart:io';

import 'package:flutter/material.dart';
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

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('输入法组字中自动保存不落库，上屏后才存', (tester) async {
    late int bookId;
    late LibraryRepository lib;
    late DocumentProvider dp;
    late LibraryProvider lp;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_ime_');
      final path = '${dir.path}${Platform.pathSeparator}i.db';
      final app = AppDatabase.forTest(path);
      final docs = DocumentRepository(app);
      lib = LibraryRepository(app);
      dp = DocumentProvider(docs, lib);
      lp = LibraryProvider(lib);
      await dp.init('user-1');
      await lp.init('user-1');
      final book = await dp.createNovel(title: '组字测试书');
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
    final bodyField = fields.last;

    // 模拟输入法组字：文本为未上屏的拼音，composing 区间有效
    await tester.enterText(bodyField, 'nihao');
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: 'nihao',
      selection: TextSelection.collapsed(offset: 5),
      composing: TextRange(start: 0, end: 5),
    ));
    await tester.pump(const Duration(milliseconds: 100));

    // 跨过 1200ms 自动保存 + 400ms 顺延，组字中不应落库
    await _settle(tester, const Duration(milliseconds: 2500),
        const Duration(milliseconds: 300));

    var stored = await tester.runAsync(() async {
      final chapters = await lib.getChapters(bookId);
      return chapters.first.content;
    });
    // ignore: avoid_print
    print('=== 组字中落库内容: "$stored" ===');
    expect(stored != 'nihao', isTrue,
        reason: '组字中不应把未上屏的拼音落库（当前: "$stored"）');

    // 上屏：composing 清空，文本变为中文
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '你好',
      selection: TextSelection.collapsed(offset: 2),
      composing: TextRange.empty,
    ));
    await tester.pump(const Duration(milliseconds: 100));

    // 再等一轮自动保存
    await _settle(tester, const Duration(milliseconds: 2000),
        const Duration(milliseconds: 300));

    stored = await tester.runAsync(() async {
      final chapters = await lib.getChapters(bookId);
      return chapters.first.content;
    });
    // ignore: avoid_print
    print('=== 上屏后落库内容: "$stored" ===');
    expect(stored, '你好', reason: '上屏后自动保存应把中文写入数据库');

    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(seconds: 90)));
}
