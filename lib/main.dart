import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'app.dart';
import 'core/config/secret_vault.dart';
import 'data/database/app_database.dart';
import 'data/repositories/document_repository.dart';
import 'data/repositories/library_repository.dart';
import 'data/services/auth_service.dart';
import 'data/services/ai_conversation_store.dart';
import 'data/services/supabase_service.dart';
import 'data/services/sync_service.dart';
import 'providers/auth_provider.dart';
import 'providers/document_provider.dart';
import 'providers/library_provider.dart';
import 'providers/theme_provider.dart';
import 'routing/app_router.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // 先从本机加密保险箱（Windows DPAPI）解密密钥到内存；未配置时静默降级为离线模式
  SecretVault.unlock();

  // 本地离线数据库（桌面端 FFI）
  AppDatabase.initFfi();

  // 初始化 Supabase 客户端（仅用于云端同步，登录采用自建账号）
  await SupabaseService.initialize();

  final db = AppDatabase.instance;
  final sync = SyncService(db);

  final authProvider = AuthProvider(AuthService.instance)..attachSync(sync);
  final documentProvider =
      DocumentProvider(DocumentRepository(db), LibraryRepository(db))
        ..attachSync(sync);
  final libraryProvider = LibraryProvider(LibraryRepository(db))
    ..attachSync(sync);
  final themeProvider = ThemeProvider();
  final aiConversations = AiConversationStore();

  // Android 15+ 强制边到边：状态栏/导航栏图标颜色必须跟随明暗主题，
  // 否则深色模式下会变成“黑底黑图标”。桌面端调用无副作用。
  void applySystemUi() {
    final dark = themeProvider.isDark ||
        (themeProvider.mode == ThemeMode.system &&
            WidgetsBinding.instance.platformDispatcher.platformBrightness ==
                Brightness.dark);
    SystemChrome.setSystemUIOverlayStyle(SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: dark ? Brightness.light : Brightness.dark,
      statusBarBrightness: dark ? Brightness.dark : Brightness.light,
      systemNavigationBarColor: Colors.transparent,
      systemNavigationBarDividerColor: Colors.transparent,
      systemNavigationBarIconBrightness:
          dark ? Brightness.light : Brightness.dark,
    ));
  }

  themeProvider.addListener(applySystemUi);
  applySystemUi();

  // 同步完成后刷新本地界面数据
  authProvider.onSynced = () {
    documentProvider.refreshFromLocal();
    libraryProvider.loadAll();
  };

  await authProvider.bootstrap();

  // 载入本地多话题 AI 对话记录（供 AI 助手页 / 工作台浮窗共享）
  await aiConversations.load();

  final router = buildRouter(authProvider);

  runApp(
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: themeProvider),
        ChangeNotifierProvider.value(value: authProvider),
        ChangeNotifierProvider.value(value: documentProvider),
        ChangeNotifierProvider.value(value: libraryProvider),
        ChangeNotifierProvider.value(value: aiConversations),
      ],
      child: WriteApp(router: router),
    ),
  );
}
