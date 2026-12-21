import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// 复刻 AI 对话页输入框的按键接线（Focus 拦截 Enter 发送、Shift+Enter 换行），
/// 验证拦截器确实先于文本框收到按键，且 Enter 被认领后不会再插入换行。
void main() {
  testWidgets('输入框：Enter 被拦截发送，Shift+Enter 放行换行', (tester) async {
    var sends = 0;
    final results = <String, KeyEventResult>{};
    final ctrl = TextEditingController(text: '第一行');

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Focus(
          onKeyEvent: (node, event) {
            if (event is! KeyDownEvent) return KeyEventResult.ignored;
            if (event.logicalKey != LogicalKeyboardKey.enter &&
                event.logicalKey != LogicalKeyboardKey.numpadEnter) {
              return KeyEventResult.ignored;
            }
            if (HardwareKeyboard.instance.isShiftPressed) {
              results['shift'] = KeyEventResult.ignored;
              return KeyEventResult.ignored;
            }
            sends++;
            results['enter'] = KeyEventResult.handled;
            return KeyEventResult.handled;
          },
          child: TextField(
            controller: ctrl,
            minLines: 1,
            maxLines: 5,
            textInputAction: TextInputAction.newline,
          ),
        ),
      ),
    ));

    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(FocusManager.instance.primaryFocus?.hasFocus, isTrue);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sends, 1, reason: 'Enter 应触发发送');
    expect(results['enter'], KeyEventResult.handled);
    expect(ctrl.text, '第一行', reason: 'Enter 被认领后不应插入换行');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pump();
    expect(sends, 1, reason: 'Shift+Enter 不应触发发送');
    expect(results['shift'], KeyEventResult.ignored);

    ctrl.dispose();
  });
}
