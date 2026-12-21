import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:write/data/services/ai_conversation_store.dart';
import 'package:write/features/ai/ai_assistant_overlay.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('会话存储：迁移旧历史 / 新建 / 切换 / 删除 / 持久化', () async {
    SharedPreferences.setMockInitialValues({
      'ai_chat_history': jsonEncode([
        {'role': 'user', 'content': '你好，帮我构思一个开头'},
        {'role': 'assistant', 'content': '好的……'},
      ]),
    });

    final store = AiConversationStore();
    await store.load();
    expect(store.conversations.length, 1, reason: '旧单会话应迁移为一条话题');
    expect(store.activeId, isNotNull);
    expect(store.active!.title, contains('你好'));

    final c2 = store.newConversation();
    expect(store.conversations.length, 2, reason: '新建话题不应清空已有话题');
    expect(store.activeId, c2.id);

    final firstId = store.conversations.last.id;
    store.select(firstId);
    expect(store.activeId, firstId);

    store.delete(c2.id);
    expect(store.conversations.length, 1);
    expect(store.activeId, firstId);

    await pumpEventQueue();

    // 重新载入应恢复（持久化生效）
    final store2 = AiConversationStore();
    await store2.load();
    expect(store2.conversations.length, 1);
    expect(store2.conversations.first.messages.length, 2);
  });

  testWidgets('浮窗 AI 助手：显示话题下拉、可切换话题、可收起', (tester) async {
    final store = AiConversationStore();
    await store.load();
    store.newConversation(title: '话题甲');
    store.newConversation(title: '话题乙');

    await tester.pumpWidget(
      ChangeNotifierProvider<AiConversationStore>.value(
        value: store,
        child: const MaterialApp(
          home: Scaffold(
            body: Stack(
              children: [
                SizedBox.expand(),
                Positioned.fill(child: FloatingAiAssistant()),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(tester.takeException(), isNull, reason: '浮窗构建不应抛异常');
    // 最新话题（乙）为当前激活，应出现在下拉里
    expect(find.text('话题乙'), findsWidgets);

    // 打开下拉，切换到话题甲
    await tester.tap(find.byType(DropdownButton<String>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('话题甲').last);
    await tester.pumpAndSettle();
    expect(store.active!.title, '话题甲');
    expect(tester.takeException(), isNull);

    // 收起：面板主体（输入框）应消失
    expect(find.byType(TextField), findsOneWidget);
    await tester.tap(find.byTooltip('收起'));
    await tester.pumpAndSettle();
    expect(find.byType(TextField), findsNothing);
    expect(tester.takeException(), isNull);
  }, timeout: const Timeout(Duration(seconds: 30)));
}
