// 聊天页的 widget 测试：用假的 HTTP 客户端，不打真接口。
//
// 重点回归：
//   1. 打开 App 时**接着上一次聊**，而不是显示空白的新对话框
//   2. 流式回复能逐段显示出来
//   3. 模型切换器会把选中的模型写回会话

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ba_app/main.dart';
import 'package:ba_app/models.dart';
import 'package:ba_app/store.dart';

/// 假的 SSE 客户端：分两块吐出内容。
MockClient fakeLlm() {
  return MockClient.streaming((req, body) async {
    final sse = [
      'data: {"choices":[{"delta":{"content":"你"}}]}',
      'data: {"choices":[{"delta":{"content":"好呀"}}]}',
      'data: [DONE]',
    ].join('\n\n');
    return http.StreamedResponse(
      http.ByteStream.fromBytes(utf8.encode(sse)),
      200,
      headers: {'content-type': 'text/event-stream; charset=utf-8'},
    );
  });
}

/// 一个带 API Key 的内存 store（没 Key 的话聊天会直接报错）。
///
/// 聊天是高级功能：默认关，打开后「今天」右上角才有聊天图标。
AppStore buildStore({bool memory = false}) {
  final store = AppStore.inMemory();
  store.setFeature(AppFeature.chat, true);
  store.setFeature(AppFeature.memory, memory);
  final p = store.defaultProfile;
  store.saveProfile(LlmProfile(
    id: p.id,
    name: p.name,
    baseUrl: p.baseUrl,
    model: p.model,
    apiKey: 'test-key',
    reasoningEffort: p.reasoningEffort,
    isDefault: true,
  ));
  return store;
}

Future<void> pumpApp(WidgetTester tester, AppStore store,
    {http.Client? client}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(store.dispose);
  await tester.pumpWidget(BaApp(store: store, httpClient: client));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('打开时接着上一次聊，而不是空白的新对话', (WidgetTester tester) async {
    final store = buildStore();
    final s = store.newChatSession(title: '上次的聊天');
    store.addChatMessage(
      sessionId: s.id,
      role: 'user',
      content: '我之前说过的那句话',
    );
    await pumpApp(tester, store);

    await tester.tap(find.byIcon(Icons.forum_outlined));
    await tester.pumpAndSettle();

    // 上一个会话的内容还在
    expect(find.text('我之前说过的那句话'), findsOneWidget);
    expect(find.text('上次的聊天'), findsOneWidget);
    // 没有开出一个空白的新会话
    expect(store.chatSessions.length, 1);
  });

  testWidgets('点「新对话」才真的开一个空白会话', (WidgetTester tester) async {
    final store = buildStore();
    store.newChatSession(title: '上次的聊天');
    await pumpApp(tester, store);

    await tester.tap(find.byIcon(Icons.forum_outlined));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.add_comment_outlined));
    await tester.pumpAndSettle();

    expect(store.chatSessions.length, 2);
  });

  testWidgets('流式回复会显示出来', (WidgetTester tester) async {
    final store = buildStore();
    await pumpApp(tester, store, client: fakeLlm());

    await tester.tap(find.byIcon(Icons.forum_outlined));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).last, '你好');
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.arrow_upward));

    // 注意：回复过程中发送键是个一直在转的 CircularProgressIndicator，
    // pumpAndSettle 会一直等它停下来 → 超时。所以这里用定时 pump。
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 300));

    // 「你好」在输入框和用户气泡里各有一份，所以用 findsWidgets；
    // 助手那句是唯一的。
    expect(find.text('你好'), findsWidgets);
    expect(find.text('你好呀'), findsOneWidget);
    // 回复标了用的哪个模型
    expect(find.text('MiniMax-M4'), findsWidgets);
  });

  testWidgets('聊天是高级功能：开关打开才有入口', (WidgetTester tester) async {
    final store = AppStore.inMemory();
    await pumpApp(tester, store);

    expect(find.byIcon(Icons.forum_outlined), findsNothing);

    store.setFeature(AppFeature.chat, true);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.forum_outlined), findsOneWidget);
  });

  testWidgets('长期记忆也是高级功能：关着时聊天页没有「记忆」入口', (WidgetTester tester) async {
    final store = buildStore();
    await pumpApp(tester, store);

    await tester.tap(find.byIcon(Icons.forum_outlined));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.psychology_outlined), findsNothing);
  });

  testWidgets('长期记忆打开后，聊天页出现「记忆」入口', (WidgetTester tester) async {
    final store = buildStore(memory: true);
    await pumpApp(tester, store);

    await tester.tap(find.byIcon(Icons.forum_outlined));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.psychology_outlined), findsOneWidget);
  });
}
