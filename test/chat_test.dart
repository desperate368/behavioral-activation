// 流式聊天客户端的测试：用假的 SSE 响应，不打真接口。
//
// 这里最关键的一条是：**reasoning_content 不能混进回复正文**。
// MiniMax 的推理模型在流式里也会吐思维链，那是模型的内心戏，
// 不是给用户看的答案——混进去用户会看到一堆「We need answer...」的废话。

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:ba_app/chat.dart';
import 'package:ba_app/models.dart';

LlmProfile profile() => LlmProfile(
      id: 'minimax',
      name: 'MiniMax',
      baseUrl: 'https://api.minimax.cn/v1',
      model: 'MiniMax-M4',
      apiKey: 'k',
      reasoningEffort: 'low',
    );

/// 造一个假的 SSE 响应。
MockClient sse(List<String> events) {
  return MockClient.streaming((req, body) async {
    final payload = events.join('\n\n');
    return http.StreamedResponse(
      http.ByteStream.fromBytes(utf8.encode(payload)),
      200,
      headers: {'content-type': 'text/event-stream; charset=utf-8'},
    );
  });
}

void main() {
  test('把 SSE 里的 content 增量拼起来', () async {
    final client = sse([
      'data: {"choices":[{"delta":{"content":"你"}}]}',
      'data: {"choices":[{"delta":{"content":"好"}}]}',
      'data: [DONE]',
    ]);

    final out = <String>[];
    await for (final d in ChatClient(client: client).streamChat(
      profile: profile(),
      messages: [
        {'role': 'user', 'content': 'hi'}
      ],
    )) {
      out.add(d);
    }

    expect(out.join(), '你好');
  });

  test('reasoning_content 不会混进回复正文', () async {
    final client = sse([
      'data: {"choices":[{"delta":{"reasoning_content":"We need answer in Chinese first"}}]}',
      'data: {"choices":[{"delta":{"content":"正式回答"}}]}',
      'data: [DONE]',
    ]);

    final out = <String>[];
    await for (final d in ChatClient(client: client).streamChat(
      profile: profile(),
      messages: [
        {'role': 'user', 'content': 'hi'}
      ],
    )) {
      out.add(d);
    }

    expect(out.join(), '正式回答');
    expect(out.join(), isNot(contains('We need answer')));
  });

  test('[DONE] 之后不再产出内容', () async {
    final client = sse([
      'data: {"choices":[{"delta":{"content":"A"}}]}',
      'data: [DONE]',
      'data: {"choices":[{"delta":{"content":"B"}}]}',
    ]);

    final out = <String>[];
    await for (final d in ChatClient(client: client).streamChat(
      profile: profile(),
      messages: [
        {'role': 'user', 'content': 'hi'}
      ],
    )) {
      out.add(d);
    }

    expect(out.join(), 'A');
  });

  test('请求体里带 stream:true 和 reasoning_effort', () async {
    Map<String, dynamic>? sent;
    final client = MockClient.streaming((req, body) async {
      sent = jsonDecode((req as http.Request).body) as Map<String, dynamic>;
      return http.StreamedResponse(
        http.ByteStream.fromBytes(utf8.encode('data: [DONE]\n\n')),
        200,
      );
    });

    await for (final _ in ChatClient(client: client).streamChat(
      profile: profile(),
      model: 'MiniMax-M3',
      messages: [
        {'role': 'user', 'content': 'hi'}
      ],
    )) {}

    expect(sent!['stream'], isTrue);
    expect(sent!['reasoning_effort'], 'low');
    expect(sent!['model'], 'MiniMax-M3', reason: '聊天页切了模型要生效');
  });

  test('HTTP 错误要抛出可读的错误信息', () async {
    final client = MockClient((req) async => http.Response('{"error":"bad key"}', 401));

    var msg = '';
    try {
      await for (final _ in ChatClient(client: client).streamChat(
        profile: profile(),
        messages: [
          {'role': 'user', 'content': 'hi'}
        ],
      )) {}
    } catch (e) {
      msg = e.toString();
    }
    expect(msg, contains('401'));
  });

  group('上下文拼装', () {
    test('记忆、睡眠、行为都会被拼进上下文', () {
      final ctx = buildUserContext(
        memories: [MemoryEntry(id: '1', content: '通常一点半才睡得着')],
        sleepEntries: [
          SleepEntry(
            id: 's1',
            date: DateTime(2026, 12, 5),
            bedTime: DateTime(2026, 12, 4, 23),
            lightsOut: DateTime(2026, 12, 4, 23),
            sleepOnset: DateTime(2026, 12, 4, 23, 30),
            finalWake: DateTime(2026, 12, 5, 7),
          ),
        ],
        logs: [
          ActivityLog(
            id: 'l1',
            title: '去超市',
            actMastery: 4,
            actPleasure: 2,
          ),
        ],
      );

      expect(ctx, contains('一点半'));
      expect(ctx, contains('睡眠记录'));
      expect(ctx, contains('去超市'));
    });

    test('没有数据时上下文是空的', () {
      expect(buildUserContext(), isEmpty);
    });
  });
}
