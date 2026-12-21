import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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

  testWidgets('全文搜索深链：跳到目标章节并把光标定位到关键词', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late int bookId;
    late int chapId;
    late int offset;
    late DocumentProvider dp;
    late LibraryProvider lp;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_locate_');
      final path = '${dir.path}${Platform.pathSeparator}s.db';
      final app = AppDatabase.forTest(path);
      final docs = DocumentRepository(app);
      final lib = LibraryRepository(app);
      dp = DocumentProvider(docs, lib);
      lp = LibraryProvider(lib);
      await dp.init('user-1');
      await lp.init('user-1');
      final book = await dp.createNovel(title: '定位测试书');
      bookId = book.id!;
      await dp.openDocument(book);
      await dp.saveCurrent('开场白第一句。夜色如水，山风徐来。收尾。');
      chapId = dp.currentChapter!.id!;
      offset = dp.currentContent.indexOf('夜色如水');
    });
    expect(offset, greaterThanOrEqualTo(0),
        reason: '前置数据里应包含关键词');

    final location =
        Uri(path: '/novel/$bookId', queryParameters: {
      'chapter': '$chapId',
      'q': '夜色如水',
      'off': '$offset',
    }).toString();

    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/novel/:id',
          builder: (ctx, st) =>
              NovelWorkbenchPage(documentId: int.parse(st.pathParameters['id']!)),
        ),
      ],
    );
    addTearDown(router.dispose);

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: dp),
        ChangeNotifierProvider.value(value: lp),
      ],
      child: MaterialApp.router(routerConfig: router),
    ));

    await _settle(tester, const Duration(milliseconds: 1500),
        const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull, reason: '深链定位不应抛异常');

    final editor = tester.widget<TextField>(
        find.descendant(
            of: find.byType(NovelWorkbenchPage),
            matching: find.byType(TextField)).last);
    final sel = editor.controller!.selection;
    expect(sel.isValid, isTrue, reason: '关键词应被选中');
    expect(sel.baseOffset, offset, reason: '选区应从关键词起始处开始');
    expect(sel.extentOffset, offset + '夜色如水'.length,
        reason: '选区应覆盖整个关键词');

    // 允许滚动动画跑完，避免留下未结束的动画
    await _settle(tester, const Duration(milliseconds: 600),
        const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(seconds: 90)));
}
