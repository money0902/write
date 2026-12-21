import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:write/app.dart';
import 'package:write/data/database/app_database.dart';
import 'package:write/data/repositories/document_repository.dart';
import 'package:write/data/repositories/library_repository.dart';
import 'package:write/data/services/ai_conversation_store.dart';
import 'package:write/data/services/auth_service.dart';
import 'package:write/data/services/sync_service.dart';
import 'package:write/features/documents/document_editor_page.dart';
import 'package:write/features/home/home_shell.dart';
import 'package:write/features/novel/novel_workbench_page.dart';
import 'package:write/providers/auth_provider.dart';
import 'package:write/providers/document_provider.dart';
import 'package:write/providers/library_provider.dart';
import 'package:write/providers/theme_provider.dart';
import 'package:write/routing/app_router.dart';

/// 手机端（390×844）布局回归：逐页渲染，不允许出现 RenderFlex 溢出等 FlutterError。
///
/// 断点约定：<600dp 手机、600–1023 平板、≥1024 桌面。
/// 本测试只覆盖手机分支；桌面分支由原有的宽屏用例保证。

class _FakeAuth extends AuthProvider {
  _FakeAuth() : super(AuthService.instance);
  @override
  AuthUser? get user => const AuthUser(id: 'user-1', username: 'tester');
  @override
  bool get isLoggedIn => true;
}

class _FakeAuthLoggedOut extends AuthProvider {
  _FakeAuthLoggedOut() : super(AuthService.instance);
  @override
  AuthUser? get user => null;
  @override
  bool get isLoggedIn => false;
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

  testWidgets('手机尺寸：逐页渲染无溢出异常', (tester) async {
    // 手机竖屏逻辑尺寸
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final log = File(
        '${Directory.systemTemp.path}${Platform.pathSeparator}phone_errors.txt');
    if (log.existsSync()) log.deleteSync();
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      log.writeAsStringSync(
          '${details.toString()}\n${details.stack}\n---\n',
          mode: FileMode.append);
      prevOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevOnError);

    late AppDatabase app;
    late DocumentProvider dp;
    late LibraryProvider lp;
    late AiConversationStore conversations;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_phone_');
      final path = '${dir.path}${Platform.pathSeparator}phone.db';
      app = AppDatabase.forTest(path);
      dp = DocumentProvider(DocumentRepository(app), LibraryRepository(app));
      lp = LibraryProvider(LibraryRepository(app));
      conversations = AiConversationStore();
    });
    final sync = SyncService(app);
    dp.attachSync(sync);
    lp.attachSync(sync);

    final auth = _FakeAuth();
    final router = buildRouter(auth);

    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider.value(value: dp),
        ChangeNotifierProvider.value(value: lp),
        ChangeNotifierProvider.value(value: conversations),
      ],
      child: WriteApp(router: router),
    ));

    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await _settle(tester, const Duration(milliseconds: 1200),
        const Duration(milliseconds: 300));

    expect(find.text('我的书架'), findsOneWidget, reason: '手机端应进入书架');
    expect(find.byType(NavigationBar), findsOneWidget,
        reason: '手机端应显示底部导航');
    expect(tester.takeException(), isNull);

    // 造一本书 + 一篇普通文稿，供工作台/编辑器使用
    late int novelId;
    late int docId;
    await tester.runAsync(() async {
      final novel = await dp.createNovel(title: '手机回归小说');
      novelId = novel.id!;
      final doc = await dp.createDocument(title: '手机回归文稿');
      docId = doc.id!;
    });
    await _settle(tester, const Duration(milliseconds: 800),
        const Duration(milliseconds: 300));
    expect(find.text('手机回归小说'), findsOneWidget);

    String? firstError() {
      final e = tester.takeException();
      return e?.toString();
    }

    // 逐页浏览（都走真实 HomeShell → 手机底部导航布局）
    const routes = <String>[
      '/library',
      '/library/character',
      '/library/inspiration',
      '/tools/timeline',
      '/tools/graph',
      '/tools/clues',
      '/tools/whiteboard',
      '/tools/names',
      '/tools/outline',
      '/search',
      '/stats',
      '/settings',
      '/ai',
      '/roleplay',
      '/novel/create',
      '/documents',
    ];

    final failures = <String>[];
    for (final path in routes) {
      router.go(path);
      await tester.pump();
      await _settle(tester, const Duration(milliseconds: 700),
          const Duration(milliseconds: 250));
      final err = firstError();
      if (err != null) failures.add('$path → $err');
      // 手机端始终有底部导航（编辑器 / 工作台 / 新建向导为全屏页）
      final isFullScreen = path.startsWith('/novel/');
      if (!isFullScreen && find.byType(NavigationBar).evaluate().isEmpty) {
        failures.add('$path → 缺少底部导航');
      }
    }

    // 手机端两个弹层入口：AI 对话列表、角色扮演角色选择
    router.go('/ai');
    await tester.pump();
    await _settle(tester, const Duration(milliseconds: 800),
        const Duration(milliseconds: 250));
    final forumIcon = find.byIcon(Icons.forum_outlined);
    expect(forumIcon, findsWidgets, reason: '手机 AI 页应有对话列表按钮');
    await tester.tap(forumIcon.first);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.text('角色扮演'), findsOneWidget, reason: 'AI 弹层应含角色扮演入口');
    var sheetErr = firstError();
    if (sheetErr != null) failures.add('/ai 对话弹层 → $sheetErr');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    router.go('/roleplay');
    await tester.pump();
    await _settle(tester, const Duration(milliseconds: 800),
        const Duration(milliseconds: 250));
    final charIcon = find.byIcon(Icons.people_alt_outlined);
    expect(charIcon, findsWidgets, reason: '手机角色扮演页应有选择角色按钮');
    await tester.tap(charIcon.first);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    sheetErr = firstError();
    if (sheetErr != null) failures.add('/roleplay 角色弹层 → $sheetErr');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));

    // 工作台：全屏 + 章节抽屉
    router.go('/novel/$novelId');
    await tester.pump();
    await _settle(tester, const Duration(milliseconds: 1500),
        const Duration(milliseconds: 300));
    var err = firstError();
    if (err != null) failures.add('/novel/$novelId → $err');
    expect(find.byType(NovelWorkbenchPage), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing,
        reason: '工作台为全屏，不显示底部导航');

    // 打开章节抽屉（手机端专有入口）
    final menu = find.byIcon(Icons.menu);
    expect(menu, findsWidgets, reason: '手机工作台应有目录抽屉按钮');
    await tester.tap(menu.first);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.text('全书进度'), findsOneWidget, reason: '章节抽屉应打开');
    err = firstError();
    if (err != null) failures.add('/novel/$novelId 抽屉 → $err');
    // 关闭抽屉，避免影响后续页面
    await tester.tapAt(const Offset(370, 400));
    await tester.pumpAndSettle(const Duration(milliseconds: 400));

    // 编辑器：全屏 + 目录抽屉 + 预览切换
    await tester.runAsync(() async {
      final doc = dp.documents.firstWhere((d) => d.id == docId);
      await dp.openDocument(doc);
    });
    router.go('/editor');
    await tester.pump();
    await _settle(tester, const Duration(milliseconds: 1200),
        const Duration(milliseconds: 300));
    err = firstError();
    if (err != null) failures.add('/editor → $err');
    expect(find.byType(DocumentEditorPage), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing,
        reason: '编辑器为全屏，不显示底部导航');
    expect(find.byIcon(Icons.visibility_outlined), findsOneWidget,
        reason: '手机编辑器应有预览切换按钮');

    // 打开手机端「更多」菜单，确认菜单项不溢出
    final more = find.byIcon(Icons.more_vert);
    expect(more, findsWidgets, reason: '手机编辑器应有更多菜单');
    await tester.tap(more.first);
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    var menuErr = firstError();
    if (menuErr != null) failures.add('/editor 更多菜单 → $menuErr');
    // 关闭菜单
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle(const Duration(milliseconds: 200));

    // 平板尺寸再快速过 2 个双栏页面
    tester.view.physicalSize = const Size(834, 1112);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    for (final path in const ['/library/character', '/documents']) {
      router.go(path);
      await tester.pump();
      await _settle(tester, const Duration(milliseconds: 700),
          const Duration(milliseconds: 250));
      final e = firstError();
      if (e != null) failures.add('平板 $path → $e');
    }

    // 手机横屏（844×390）：高度很矮，检查纵向溢出
    tester.view.physicalSize = const Size(844, 390);
    await tester.pumpAndSettle(const Duration(milliseconds: 300));
    for (final path in const [
      '/documents',
      '/library',
      '/stats',
      '/settings',
      '/ai',
      '/tools/timeline',
      '/tools/clues',
    ]) {
      router.go(path);
      await tester.pump();
      await _settle(tester, const Duration(milliseconds: 700),
          const Duration(milliseconds: 250));
      final e = firstError();
      if (e != null) failures.add('手机横屏 $path → $e');
    }

    if (log.existsSync()) {
      // ignore: avoid_print
      print('=== 手机布局 FlutterError 记录 ===\n${log.readAsStringSync()}');
    }
    expect(failures, isEmpty, reason: failures.join('\n'));
    expect(find.byType(HomeShell), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 240)));

  testWidgets('手机尺寸：登录页/注册页无溢出', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    final log = File('${Directory.systemTemp.path}${Platform.pathSeparator}'
        'phone_auth_errors.txt');
    if (log.existsSync()) log.deleteSync();
    final prevOnError = FlutterError.onError;
    FlutterError.onError = (details) {
      log.writeAsStringSync('${details.toString()}\n${details.stack}\n---\n',
          mode: FileMode.append);
      prevOnError?.call(details);
    };
    addTearDown(() => FlutterError.onError = prevOnError);

    late AppDatabase app;
    late DocumentProvider dp;
    late LibraryProvider lp;
    await tester.runAsync(() async {
      final dir = await Directory.systemTemp.createTemp('write_phone_auth_');
      final path = '${dir.path}${Platform.pathSeparator}auth.db';
      app = AppDatabase.forTest(path);
      dp = DocumentProvider(DocumentRepository(app), LibraryRepository(app));
      lp = LibraryProvider(LibraryRepository(app));
    });

    final auth = _FakeAuthLoggedOut();
    final router = buildRouter(auth);
    await tester.pumpWidget(MultiProvider(
      providers: [
        ChangeNotifierProvider<ThemeProvider>(create: (_) => ThemeProvider()),
        ChangeNotifierProvider<AuthProvider>.value(value: auth),
        ChangeNotifierProvider.value(value: dp),
        ChangeNotifierProvider.value(value: lp),
        ChangeNotifierProvider<AiConversationStore>(
            create: (_) => AiConversationStore()),
      ],
      child: WriteApp(router: router),
    ));

    router.go('/login');
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(find.text('登 录'), findsOneWidget, reason: '手机端应渲染登录页');
    expect(tester.takeException(), isNull);

    router.go('/register');
    await tester.pumpAndSettle(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);

    if (log.existsSync()) {
      // ignore: avoid_print
      print('=== 登录/注册 FlutterError 记录 ===\n${log.readAsStringSync()}');
    }
    expect(log.existsSync() && log.readAsStringSync().trim().isNotEmpty, isFalse,
        reason: '登录/注册页不应有 FlutterError');
  }, timeout: const Timeout(Duration(seconds: 120)));
}
