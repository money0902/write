import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:write/core/constants/app_constants.dart';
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

  testWidgets('参考面板：可展开查看大纲/资料库、可收起、无异常', (tester) async {
    late int bookId;
    late AppDatabase app;
    late DocumentProvider dp;
    late LibraryProvider lp;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_ref_');
      final path = '${dir.path}${Platform.pathSeparator}ref.db';
      app = AppDatabase.forTest(path);
      final docs = DocumentRepository(app);
      final lib = LibraryRepository(app);
      dp = DocumentProvider(docs, lib);
      lp = LibraryProvider(lib);
      await dp.init('user-1');
      await lp.init('user-1');
      final book = await dp.createNovel(title: '参考面板测试书');
      bookId = book.id!;
      await lp.create(
        type: AppConstants.libOutline,
        title: '全书大纲',
        content: '主角崛起，最终击败黑衣人组织。',
        documentId: bookId,
      );
      await lp.create(
        type: AppConstants.libCharacter,
        title: '许昭然',
        content: '主角，歌手。',
        documentId: bookId,
      );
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
    expect(tester.takeException(), isNull);

    // 收起态：默认不显示面板
    expect(find.text('参考面板'), findsNothing);

    // 点击顶栏「参考面板」按钮展开
    await tester
        .tap(find.byTooltip('参考面板（大纲/资料库）').first);
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull, reason: '展开参考面板不应抛异常');
    expect(find.text('参考面板'), findsOneWidget);
    // 默认「大纲」标签，显示已写入的大纲条目
    expect(find.text('全书大纲'), findsOneWidget);
    expect(find.textContaining('黑衣人组织'), findsWidgets);

    // 切到「人物」标签
    await tester.tap(find.widgetWithText(ChoiceChip, '人物'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.text('许昭然'), findsOneWidget);

    // 收起
    await tester.tap(find.byTooltip('收起'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(tester.takeException(), isNull);
    expect(find.text('参考面板'), findsNothing);
  }, timeout: const Timeout(Duration(seconds: 120)));
}
