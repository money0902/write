import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:write/app.dart';
import 'package:write/data/database/app_database.dart';
import 'package:write/data/repositories/document_repository.dart';
import 'package:write/data/repositories/library_repository.dart';
import 'package:write/data/services/auth_service.dart';
import 'package:write/data/services/sync_service.dart';
import 'package:write/features/novel/novel_workbench_page.dart';
import 'package:write/providers/auth_provider.dart';
import 'package:write/providers/document_provider.dart';
import 'package:write/providers/library_provider.dart';
import 'package:write/providers/theme_provider.dart';
import 'package:write/routing/app_router.dart';

/// 复现用户反馈：「从首页点击进入工作台时，出现严重警告 + 卡半秒」。
/// 用真实 GoRouter 全路由跑：启动页 → 书架 → 点卡片 → 工作台。

class _FakeAuth extends AuthProvider {
  _FakeAuth() : super(AuthService.instance);
  @override
  AuthUser? get user => const AuthUser(id: 'user-1', username: 'tester');
  @override
  bool get isLoggedIn => true;
}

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

  testWidgets('首页点击小说进入工作台：无异常警告', (tester) async {
    final log = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}nav_errors.txt');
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
    late DocumentProvider dp;
    late LibraryProvider lp;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_nav_');
      final path = '${dir.path}${Platform.pathSeparator}nav.db';
      app = AppDatabase.forTest(path);
      final docs = DocumentRepository(app);
      final lib = LibraryRepository(app);
      dp = DocumentProvider(docs, lib);
      lp = LibraryProvider(lib);
    });
    final sync = SyncService(app);
    dp.attachSync(sync);
    lp.attachSync(sync);

    final auth = _FakeAuth();
    final router = buildRouter(auth);

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeProvider>(
            create: (_) => ThemeProvider()),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider.value(value: dp),
        ChangeNotifierProvider.value(value: lp),
      ],
      child: WriteApp(router: router),
    ));

    // 启动页 3 秒（假时钟）→ go('/documents')
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    // HomeShell/书架 帧后加载（真实 IO）
    await _settle(tester, const Duration(milliseconds: 1500),
        const Duration(milliseconds: 300));
    expect(find.text('我的书架'), findsOneWidget, reason: '应进入书架');
    expect(tester.takeException(), isNull, reason: '进入书架不应报异常');

    // 造一本可点的书
    await tester.runAsync(() async {
      await dp.createNovel(title: '入口复现书');
    });
    await _settle(tester, const Duration(milliseconds: 800),
        const Duration(milliseconds: 300));
    expect(find.text('入口复现书'), findsOneWidget);

    // ★ 用户的复现动作：点击卡片进入工作台
    await tester.tap(find.text('入口复现书'));
    await tester.pump();
    await _settle(tester, const Duration(milliseconds: 2000),
        const Duration(milliseconds: 300));

    final err = tester.takeException();
    // ignore: avoid_print
    print('=== 进入工作台异常: $err ===');
    expect(find.byType(NovelWorkbenchPage), findsOneWidget,
        reason: '应已进入工作台');
    expect(err, isNull, reason: '进入工作台不应抛异常警告');
    expect(find.byType(CircularProgressIndicator), findsNothing,
        reason: '进入后不应停在转圈');

    if (log.existsSync()) {
      // ignore: avoid_print
      print('=== 导航 FlutterError 记录 ===\n${log.readAsStringSync()}');
    }
    expect(log.existsSync() && log.readAsStringSync().trim().isNotEmpty,
        isFalse,
        reason: '导航过程不应有任何 FlutterError（红闪警告）');
  }, timeout: const Timeout(Duration(seconds: 180)));
}
