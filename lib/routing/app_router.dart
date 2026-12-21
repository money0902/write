import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../features/ai/ai_chat_page.dart';
import '../features/ai/roleplay_page.dart';
import '../features/auth/login_page.dart';
import '../features/auth/register_page.dart';
import '../features/documents/document_editor_page.dart';
import '../features/documents/document_list_page.dart';
import '../features/home/home_shell.dart';
import '../features/library/clue_tracker_page.dart';
import '../features/library/library_page.dart';
import '../features/library/library_type_page.dart';
import '../features/library/name_generator_page.dart';
import '../features/library/outline_extract_page.dart';
import '../features/library/relationship_graph_page.dart';
import '../features/library/timeline_page.dart';
import '../features/library/whiteboard_page.dart';
import '../features/novel/novel_create_page.dart';
import '../features/novel/novel_workbench_page.dart';
import '../features/search/search_page.dart';
import '../features/settings/settings_page.dart';
import '../features/splash/splash_page.dart';
import '../features/stats/stats_page.dart';
import '../providers/auth_provider.dart';

/// 构建应用路由
GoRouter buildRouter(AuthProvider auth) {
  return GoRouter(
    initialLocation: '/splash',
    refreshListenable: auth,
    redirect: (context, state) {
      final loc = state.matchedLocation;
      // 启动页始终放行，由其自行决定跳转目标
      if (loc == '/splash') return null;
      final loggedIn = auth.isLoggedIn;
      final onAuthPage = loc == '/login' || loc == '/register';
      if (!loggedIn) return onAuthPage ? null : '/login';
      if (onAuthPage) return '/documents';
      return null;
    },
    routes: [
      GoRoute(
        path: '/splash',
        builder: (context, state) => const SplashPage(),
      ),
      GoRoute(
        path: '/login',
        builder: (context, state) => const LoginPage(),
      ),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterPage(),
      ),
      ShellRoute(
        builder: (context, state, child) => HomeShell(child: child),
        routes: [
          GoRoute(
            path: '/novel/create',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const NovelCreatePage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/novel/:id',
            pageBuilder: (context, state) {
              final id = state.pathParameters['id'];
              final did = int.tryParse(id ?? '');
              final child = did == null
                  ? const DocumentListPage()
                  : NovelWorkbenchPage(documentId: did);
              return CustomTransitionPage(
                key: state.pageKey,
                child: child,
                transitionDuration: Duration.zero,
                reverseTransitionDuration: Duration.zero,
                transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                    child,
              );
            },
          ),
          GoRoute(
            path: '/documents',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const DocumentListPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/editor',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const DocumentEditorPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/library',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const LibraryPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/library/:type',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: LibraryTypePage(type: state.pathParameters['type']!),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/tools/names',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const NameGeneratorPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/tools/outline',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const OutlineExtractPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/tools/whiteboard',
            pageBuilder: (context, state) {
              final docId = int.tryParse(state.uri.queryParameters['doc'] ?? '');
              return CustomTransitionPage(
                key: state.pageKey,
                child: WhiteboardPage(documentId: docId),
                transitionDuration: Duration.zero,
                reverseTransitionDuration: Duration.zero,
                transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                    child,
              );
            },
          ),
          GoRoute(
            path: '/ai',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const AiChatPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/roleplay',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const RoleplayPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/search',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const SearchPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/tools/graph',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const RelationshipGraphPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/tools/timeline',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const TimelinePage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/tools/clues',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const ClueTrackerPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/stats',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const StatsPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
          GoRoute(
            path: '/settings',
            pageBuilder: (context, state) => CustomTransitionPage(
              key: state.pageKey,
              child: const SettingsPage(),
              transitionDuration: Duration.zero,
              reverseTransitionDuration: Duration.zero,
              transitionsBuilder: (context, animation, secondaryAnimation, child) =>
                  child,
            ),
          ),
        ],
      ),
    ],
    errorBuilder: (context, state) => Scaffold(
      body: Center(child: Text('页面不存在: ${state.uri}')),
    ),
  );
}
