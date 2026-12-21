import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:write/data/services/ai_conversation_store.dart';
import 'package:write/features/ai/ai_chat_page.dart';
import 'package:write/features/ai/ai_chat_view.dart';

Widget _host(Widget child) => ChangeNotifierProvider<AiConversationStore>(
      create: (_) => AiConversationStore(),
      child: MaterialApp(home: Scaffold(body: child)),
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('AI 聊天页：带历史时直接停在底部，不闪一下', (tester) async {
    // 预置一段较长的旧版单会话历史（应被迁移为一条话题）
    final msgs = List.generate(
      30,
      (i) => {
        'role': i.isEven ? 'user' : 'assistant',
        'content': '这是第 $i 条消息内容，用来撑起滚动高度。',
      },
    );
    final sp = await SharedPreferences.getInstance();
    await sp.setString('ai_chat_history', jsonEncode(msgs));

    await tester.pumpWidget(_host(const AiChatPage()));

    // 给 load + 首帧 + 跳到底部留时间
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));

    expect(tester.takeException(), isNull, reason: '加载历史不应抛异常');

    final view = find.byType(AiChatView);
    expect(view, findsOneWidget, reason: '有历史时应渲染对话视图');

    // 对话消息列表应已显示
    final list = find.descendant(of: view, matching: find.byType(ListView));
    expect(list, findsOneWidget, reason: '有历史时应显示消息列表');

    // 滚动位置应停在底部
    final scrollable =
        find.descendant(of: view, matching: find.byType(Scrollable));
    final pos = tester.state<ScrollableState>(scrollable.first).position;
    expect(pos.pixels, greaterThanOrEqualTo(pos.maxScrollExtent - 1),
        reason: '应直接停在底部（不从顶部再跳）');

    // 列表应已可见（opacity=1，不是初始的 0）
    final opacity = tester.widget<Opacity>(
      find.ancestor(of: list, matching: find.byType(Opacity)).first,
    );
    expect(opacity.opacity, 1.0, reason: '滚动到底后列表应可见');

    // 左侧话题列表应出现（旧历史被迁移成 1 条话题）
    expect(find.text('对话列表'), findsOneWidget);

    // 输入栏始终可见
    expect(
        find.descendant(of: view, matching: find.byType(TextField)),
        findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 30)));

  testWidgets('AI 聊天页：无历史时显示空状态，无异常', (tester) async {
    await tester.pumpWidget(_host(const AiChatPage()));
    await tester.pump(const Duration(milliseconds: 100));
    expect(tester.takeException(), isNull);
    expect(find.byType(AiChatView), findsNothing);
    expect(find.text('还没有对话'), findsOneWidget);
  }, timeout: const Timeout(Duration(seconds: 20)));
}
