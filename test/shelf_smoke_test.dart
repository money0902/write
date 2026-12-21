import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:write/data/database/app_database.dart';
import 'package:write/data/repositories/document_repository.dart';
import 'package:write/data/repositories/library_repository.dart';
import 'package:write/features/documents/document_list_page.dart';
import 'package:write/providers/document_provider.dart';
import 'package:write/providers/library_provider.dart';

/// 书架页回归测试（对应用户报告：进入书架红闪 + 一直转圈圈）
///
/// 修复前的根因：
/// 1. didChangeDependencies 里直接 _loadCounts → loadAll 同步
///    notifyListeners → "setState() or markNeedsBuild() called during
///    build" 红闪（document_list_page.dart）。
/// 2. loadAll 出错时 _loading 不复位 + 页面用 provider.loading 全屏
///    替换列表 → 转圈卡死（document_provider.dart / document_list_page.dart）。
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
  });

  testWidgets('进入书架：不红屏、加载完成后不转圈、内容可见', (tester) async {
    final log = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}shelf_errors.txt');
    if (log.existsSync()) log.deleteSync();
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      log.writeAsStringSync(
          '${details.exceptionAsString()}\n${details.stack}\n---\n',
          mode: FileMode.append);
      prevOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevOnError);

    late AppDatabase app;
    late DocumentRepository docs;
    late LibraryRepository lib;
    late DocumentProvider dp;
    late LibraryProvider lp;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_shelf_');
      final path = '${dir.path}${Platform.pathSeparator}shelf.db';
      app = AppDatabase.forTest(path);
      docs = DocumentRepository(app);
      lib = LibraryRepository(app);
      dp = DocumentProvider(docs, lib);
      lp = LibraryProvider(lib);
      await dp.init('user-1');
      await lp.init('user-1');
    });

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: dp),
        ChangeNotifierProvider.value(value: lp),
      ],
      child: const MaterialApp(home: Scaffold(body: DocumentListPage())),
    ));

    // 首帧 + 帧后 _loadCounts 的数据库读取
    await _settle(tester, const Duration(milliseconds: 1500),
        const Duration(milliseconds: 300));

    expect(tester.takeException(), isNull,
        reason: '进入书架不应触发 setState-during-build 红闪');
    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: '加载完成后不应一直转圈');
    expect(find.text('我的书架'), findsOneWidget, reason: '书架页正常构建');

    // 造一本书 → notify → 列表应立即出现卡片
    await tester.runAsync(() async {
      await dp.createNovel(title: '红屏回归书');
    });
    await _settle(tester, const Duration(milliseconds: 800),
        const Duration(milliseconds: 300));

    expect(find.text('红屏回归书'), findsOneWidget, reason: '书架卡片应可见');
    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: '有数据时不应被转圈替换');
    expect(tester.takeException(), isNull);

    if (log.existsSync()) {
      // ignore: avoid_print
      print('=== 书架 FlutterError 记录 ===\n${log.readAsStringSync()}');
    }
  }, timeout: const Timeout(Duration(seconds: 120)));
}
