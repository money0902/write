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

/// 推进真实事件循环（让数据库/IO 完成）同时推进假时钟（触发自动保存定时器）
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

  testWidgets('打开小说工作台：不转圈、无异常、可输入且自动保存不吞字', (tester) async {
    final log = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}wb_errors.txt');
    if (log.existsSync()) log.deleteSync();
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      log.writeAsStringSync('${details.exceptionAsString()}\n${details.stack}\n---\n',
          mode: FileMode.append);
      prevOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevOnError);
    late int bookId;
    late AppDatabase app;
    late LibraryRepository lib;
    late DocumentProvider dp;
    late LibraryProvider lp;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_wb_');
      final path = '${dir.path}${Platform.pathSeparator}wb.db';
      app = AppDatabase.forTest(path);
      final docs = DocumentRepository(app);
      lib = LibraryRepository(app);
      dp = DocumentProvider(docs, lib);
      lp = LibraryProvider(lib);
      await dp.init('user-1');
      await lp.init('user-1');
      final book = await dp.createNovel(title: '冒烟测试书');
      bookId = book.id!;
    });

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: dp),
        ChangeNotifierProvider.value(value: lp),
      ],
      child: MaterialApp(
        home: NovelWorkbenchPage(documentId: bookId),
      ),
    ));

    // 首帧 + _bootstrap 的数据库读取
    await _settle(tester, const Duration(milliseconds: 1500),
        const Duration(milliseconds: 300));

    final bootError = tester.takeException();
    // ignore: avoid_print
    print('=== 启动异常: $bootError ===');
    // ignore: avoid_print
    print(
        '=== 转圈组件: ${find.byType(CircularProgressIndicator).evaluate().length} ===');
    // ignore: avoid_print
    print(
        '=== provider.loading=${dp.loading} docs=${dp.documents.length} current=${dp.current != null} ===');
    expect(find.text('找不到这本小说'), findsNothing);

    final fields = find.descendant(
        of: find.byType(NovelWorkbenchPage), matching: find.byType(TextField));
    expect(fields, findsNWidgets(3),
        reason: '章节名 + 章节标题搜索 + 正文三个输入框');

    // 输入正文
    await tester.enterText(fields.last, '第一段正文内容，测试输入。');
    await tester.pump(const Duration(milliseconds: 100));
    // ignore: avoid_print
    print('=== 输入后: "${tester.widget<TextField>(fields.last).controller!.text}" ===');
    expect(tester.widget<TextField>(fields.last).controller!.text,
        '第一段正文内容，测试输入。',
        reason: '输入后立即应显示');

    // 跨越 1200ms 自动保存 + 1500ms 云端推送，给足真实 IO 时间
    await _settle(tester, const Duration(milliseconds: 2500),
        const Duration(milliseconds: 300));

    final saveError = tester.takeException();
    // ignore: avoid_print
    print('=== 自动保存异常: $saveError ===');
    expect(saveError, isNull, reason: '自动保存过程不应抛异常');
    expect(tester.widget<TextField>(fields.last).controller!.text,
        '第一段正文内容，测试输入。',
        reason: '自动保存后正文不应被清空/覆盖');

    // 数据库中的确存下了
    final stored = await tester.runAsync(() async {
      final chapters = await lib.getChapters(bookId);
      return chapters.first.content;
    });
    expect(stored, '第一段正文内容，测试输入。');

    // —— 章节名输入框：输入 + 600ms 防抖改名，输入框不能被重置 ——
    await tester.enterText(fields.first, '初入宗门');
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.widget<TextField>(fields.first).controller!.text, '初入宗门');

    await _settle(tester, const Duration(milliseconds: 1500),
        const Duration(milliseconds: 300));
    expect(tester.widget<TextField>(fields.first).controller!.text, '初入宗门',
        reason: '防抖改名触发 reloadStructure 后，章节名输入框不应被清空/回跳');
    final renamed = await tester.runAsync(() async {
      final chapters = await lib.getChapters(bookId);
      return chapters.first.title;
    });
    expect(renamed, '初入宗门', reason: '章节名应已防抖落库');

    // —— 完成动作（Enter/done）：必须清理输入法组合态 ——
    // 覆写 onEditingComplete 会跳过默认 clearComposing()，组合态残留
    // 正是「章节名输入框异常」的根因（editable_text.dart 默认行为被抑制）。
    await tester.enterText(fields.first, '测试甲');
    tester.testTextInput.updateEditingValue(const TextEditingValue(
      text: '测试甲',
      selection: TextSelection.collapsed(offset: 3),
      composing: TextRange(start: 0, end: 3),
    ));
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    final titleCtrl = tester.widget<TextField>(fields.first).controller!;
    expect(titleCtrl.value.composing.isValid, isFalse,
        reason: '完成后必须清理输入法组合态，否则后续输入异常');

    // onSubmitted → 立即落名
    await _settle(tester, const Duration(milliseconds: 800),
        const Duration(milliseconds: 300));
    final renamed2 = await tester.runAsync(() async {
      final chapters = await lib.getChapters(bookId);
      return chapters.first.title;
    });
    expect(renamed2, '测试甲', reason: 'Enter 提交应立即重命名章节');

    // 断言放最后：上面的输入/保存行为证据都收集齐
    if (log.existsSync()) {
      // ignore: avoid_print
      print('=== FlutterError 记录 ===\n${log.readAsStringSync()}');
    }
    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: '工作台不应一直转圈');
    expect(bootError, isNull, reason: '工作台启动不应抛异常');
  }, timeout: const Timeout(Duration(seconds: 120)));
}
