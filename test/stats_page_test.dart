import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:write/data/database/app_database.dart';
import 'package:write/data/repositories/document_repository.dart';
import 'package:write/data/repositories/library_repository.dart';
import 'package:write/features/stats/stats_page.dart';
import 'package:write/providers/document_provider.dart';
import 'package:write/providers/library_provider.dart';

void main() {
  setUpAll(() {
    TestWidgetsFlutterBinding.ensureInitialized();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('写作统计：桌面尺寸下不溢出、不抛异常', (tester) async {
    // 复现截图窗口尺寸（避免热力图 RenderFlex 纵向溢出）
    tester.view.physicalSize = const Size(1384, 865);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    late DocumentProvider dp;
    late LibraryProvider lp;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_stats_');
      final path = '${dir.path}${Platform.pathSeparator}stats.db';
      final app = AppDatabase.forTest(path);
      final docs = DocumentRepository(app);
      final lib = LibraryRepository(app);
      dp = DocumentProvider(docs, lib);
      lp = LibraryProvider(lib);
      await dp.init('user-1');
      await lp.init('user-1');
      await dp.createNovel(title: 'test');
    });

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: dp),
        ChangeNotifierProvider.value(value: lp),
      ],
      child: const MaterialApp(home: Scaffold(body: StatsPage())),
    ));

    await tester.runAsync(() async {
      final until = DateTime.now().add(const Duration(milliseconds: 800));
      while (DateTime.now().isBefore(until)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await tester.pump(const Duration(milliseconds: 100));
      }
    });

    expect(tester.takeException(), isNull, reason: '统计页不应有布局溢出');
  });
}
