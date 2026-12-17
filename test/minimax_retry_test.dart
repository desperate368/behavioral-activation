// MiniMax 三个域名自动重试的测试（用 mock HTTP，不打真接口）。
//
// 决策 6：设置页只显示 MiniMax 一项，App 内部按 cn → minimaxi → chat 顺序自动重试。
// 这里锁：
//   · 只有「这个域名不通」类的问题才换域名（网络失败 / 超时 / 5xx）
//   · 4xx（鉴权 / 请求本身错了）不换 —— 换了也一样，白等一轮 90 秒
//   · 别的厂商不替用户猜，只试它自己那个
//   · 流式只在「还没吐出任何内容」之前才重试

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:ba_app/chat.dart';
import 'package:ba_app/llm.dart';
import 'package:ba_app/models.dart';

LlmProfile profile({String baseUrl = 'https://api.minimax.cn/v1'}) => LlmProfile(
      id: 'minimax',
      name: 'MiniMax',
      baseUrl: baseUrl,
      model: 'MiniMax-M4',
      apiKey: 'k',
    );

const _ok = '{"choices":[{"finish_reason":"stop","message":{"content":"你好"}}]}';

void main() {
  group('非流式 chat', () {
    test('第一个域名连不上 → 自动换下一个域名', () async {
      final urls = <String>[];
      final client = MockClient((req) async {
        urls.add(req.url.toString());
        if (req.url.host == 'api.minimax.cn') {
          throw http.ClientException('connection closed');
        }
        return http.Response.bytes(utf8.encode(_ok), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });

      final out = await LlmClient(client: client)
          .chat(profile: profile(), messages: const []);

      expect(out, '你好');
      expect(urls, [
        'https://api.minimax.cn/v1/chat/completions',
        'https://api.minimaxi.com/v1/chat/completions',
      ]);
    });

    test('5xx 换域名；三个都不通才报错', () async {
      final urls = <String>[];
      final client = MockClient((req) async {
        urls.add(req.url.host);
        if (req.url.host == 'api.minimax.chat') {
          return http.Response.bytes(utf8.encode(_ok), 200,
              headers: {'content-type': 'application/json; charset=utf-8'});
        }
        return http.Response('upstream is down', 502);
      });

      final out = await LlmClient(client: client)
          .chat(profile: profile(), messages: const []);

      expect(out, '你好');
      expect(urls, ['api.minimax.cn', 'api.minimaxi.com', 'api.minimax.chat']);
    });

    test('三个域名全挂 → 抛最后一个错误，只试 3 次', () async {
      final urls = <String>[];
      final client = MockClient((req) async {
        urls.add(req.url.host);
        return http.Response('boom', 503);
      });

      await expectLater(
        LlmClient(client: client).chat(profile: profile(), messages: const []),
        throwsA(isA<LlmException>()
            .having((e) => e.message, 'message', contains('503'))),
      );
      expect(urls.length, 3);
    });

    test('401 不换域名 —— 鉴权错了，换个域名也一样', () async {
      final urls = <String>[];
      final client = MockClient((req) async {
        urls.add(req.url.host);
        return http.Response('invalid api key', 401);
      });

      await expectLater(
        LlmClient(client: client).chat(profile: profile(), messages: const []),
        throwsA(isA<LlmException>()),
      );
      expect(urls, ['api.minimax.cn']);
    });

    test('400（请求本身错了）不换域名', () async {
      final urls = <String>[];
      final client = MockClient((req) async {
        urls.add(req.url.host);
        return http.Response('bad request', 400);
      });

      await expectLater(
        LlmClient(client: client).chat(profile: profile(), messages: const []),
        throwsA(isA<LlmException>()),
      );
      expect(urls.length, 1);
    });

    test('别的厂商不替用户猜：只试它自己那个', () async {
      final urls = <String>[];
      final client = MockClient((req) async {
        urls.add(req.url.host);
        return http.Response('boom', 502);
      });

      await expectLater(
        LlmClient(client: client).chat(
          profile: profile(baseUrl: 'https://api.deepseek.com/v1'),
          messages: const [],
        ),
        throwsA(isA<LlmException>()),
      );
      expect(urls, ['api.deepseek.com']);
    });

    test('用户之前选了备用域名：从它开始，接上剩下两个', () async {
      final urls = <String>[];
      final client = MockClient((req) async {
        urls.add(req.url.host);
        return http.Response.bytes(utf8.encode(_ok), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });

      await LlmClient(client: client).chat(
        profile: profile(baseUrl: 'https://api.minimaxi.com/v1'),
        messages: const [],
      );

      expect(urls, ['api.minimaxi.com']);
    });

    test('Key 和模型在换域名时保持不变', () async {
      final auth = <String>[];
      final bodies = <Map<String, dynamic>>[];
      final client = MockClient((req) async {
        auth.add(req.headers['Authorization'] ?? '');
        bodies.add(jsonDecode(req.body) as Map<String, dynamic>);
        if (req.url.host == 'api.minimax.cn') return http.Response('boom', 502);
        return http.Response.bytes(utf8.encode(_ok), 200,
            headers: {'content-type': 'application/json; charset=utf-8'});
      });

      await LlmClient(client: client)
          .chat(profile: profile(), messages: const []);

      expect(auth, ['Bearer k', 'Bearer k']);
      expect(bodies.map((b) => b['model']).toList(), ['MiniMax-M4', 'MiniMax-M4']);
    });
  });

  group('流式 streamChat', () {
    MockClient streamingOk(List<String> hosts, List<String> calls) {
      return MockClient.streaming((req, body) async {
        calls.add(req.url.host);
        if (!hosts.contains(req.url.host)) {
          throw http.ClientException('connection closed');
        }
        final sse = [
          'data: {"choices":[{"delta":{"content":"你"}}]}',
          'data: {"choices":[{"delta":{"content":"好"}}]}',
          'data: [DONE]',
        ].join('\n\n');
        return http.StreamedResponse(
          http.ByteStream.fromBytes(utf8.encode(sse)),
          200,
          headers: {'content-type': 'text/event-stream; charset=utf-8'},
        );
      });
    }

    test('第一个域名连不上 → 换下一个，流式内容照样出来', () async {
      final calls = <String>[];
      final client = streamingOk(['api.minimaxi.com'], calls);

      final out = await ChatClient(client: client)
          .streamChat(profile: profile(), messages: const [])
          .join();

      expect(out, '你好');
      expect(calls, ['api.minimax.cn', 'api.minimaxi.com']);
    });

    test('401 不换域名', () async {
      final calls = <String>[];
      final client = MockClient.streaming((req, body) async {
        calls.add(req.url.host);
        return http.StreamedResponse(
          http.ByteStream.fromBytes(utf8.encode('invalid api key')),
          401,
        );
      });

      await expectLater(
        ChatClient(client: client)
            .streamChat(profile: profile(), messages: const [])
            .join(),
        throwsA(isA<LlmException>()),
      );
      expect(calls, ['api.minimax.cn']);
    });

    test('5xx 换域名', () async {
      final calls = <String>[];
      final client = MockClient.streaming((req, body) async {
        calls.add(req.url.host);
        if (req.url.host == 'api.minimax.cn') {
          return http.StreamedResponse(
            http.ByteStream.fromBytes(utf8.encode('upstream down')),
            502,
          );
        }
        final sse = 'data: {"choices":[{"delta":{"content":"好"}}]}\n\ndata: [DONE]';
        return http.StreamedResponse(
          http.ByteStream.fromBytes(utf8.encode(sse)),
          200,
          headers: {'content-type': 'text/event-stream; charset=utf-8'},
        );
      });

      final out = await ChatClient(client: client)
          .streamChat(profile: profile(), messages: const [])
          .join();

      expect(out, '好');
      expect(calls, ['api.minimax.cn', 'api.minimaxi.com']);
    });
  });

  group('拉模型列表', () {
    test('第一个域名失败 → 换下一个', () async {
      final hosts = <String>[];
      final client = MockClient((req) async {
        hosts.add(req.url.host);
        if (req.url.host == 'api.minimax.cn') {
          throw http.ClientException('connection closed');
        }
        return http.Response('{"data":[{"id":"MiniMax-M4"}]}', 200);
      });

      final models = await LlmClient.listModels(
        profile(),
        client: client,
      );

      expect(models, contains('MiniMax-M4'));
      expect(hosts, ['api.minimax.cn', 'api.minimaxi.com']);
    });
  });
}
