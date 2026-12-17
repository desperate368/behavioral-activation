// 思考等级（reasoning_effort）的测试。
//
// 参照 DSH 的设计：等级是**规范值**，「默认」= 不发送这个参数，
// 真正发给厂商的字符串由映射决定。
//
// MiniMax 实测（2026-12）：接受 minimal/low/medium/high/xhigh/max，
// 明确拒绝 none 和 off。

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

import 'package:ba_app/chat.dart';
import 'package:ba_app/models.dart';

LlmProfile profile({String effort = 'low'}) => LlmProfile(
      id: 'minimax',
      name: 'MiniMax',
      baseUrl: 'https://api.minimax.cn/v1',
      model: 'MiniMax-M4',
      apiKey: 'k',
      reasoningEffort: effort,
    );

void main() {
  group('等级定义', () {
    test('默认档不发送这个参数', () {
      expect(ThinkingLevel.auto.sendsParameter, isFalse);
      expect(ThinkingLevel.auto.wireValue, '');
    });

    test('其它档位都有对应的线上值', () {
      expect(ThinkingLevel.minimal.wireValue, 'minimal');
      expect(ThinkingLevel.low.wireValue, 'low');
      expect(ThinkingLevel.medium.wireValue, 'medium');
      expect(ThinkingLevel.high.wireValue, 'high');
      expect(ThinkingLevel.xhigh.wireValue, 'xhigh');
      expect(ThinkingLevel.max.wireValue, 'max');
    });

    test('fromWire 能还原，空值/乱值都回到默认档', () {
      expect(ThinkingLevel.fromWire('high'), ThinkingLevel.high);
      expect(ThinkingLevel.fromWire(''), ThinkingLevel.auto);
      expect(ThinkingLevel.fromWire(null), ThinkingLevel.auto);
      expect(ThinkingLevel.fromWire('none'), ThinkingLevel.auto);
      expect(ThinkingLevel.fromWire('乱写的'), ThinkingLevel.auto);
    });

    test('每个档位都有中文名和说明', () {
      for (final lv in ThinkingLevel.values) {
        expect(lv.label, isNotEmpty);
        expect(lv.hint, isNotEmpty);
      }
    });
  });

  group('发给 API 的参数', () {
    test('会话指定了等级就用会话的', () async {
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
        reasoningEffort: 'high',
        messages: [
          {'role': 'user', 'content': 'hi'}
        ],
      )) {}

      expect(sent!['reasoning_effort'], 'high');
    });

    test('会话没指定就跟随厂商配置', () async {
      Map<String, dynamic>? sent;
      final client = MockClient.streaming((req, body) async {
        sent = jsonDecode((req as http.Request).body) as Map<String, dynamic>;
        return http.StreamedResponse(
          http.ByteStream.fromBytes(utf8.encode('data: [DONE]\n\n')),
          200,
        );
      });

      await for (final _ in ChatClient(client: client).streamChat(
        profile: profile(effort: 'medium'),
        messages: [
          {'role': 'user', 'content': 'hi'}
        ],
      )) {}

      expect(sent!['reasoning_effort'], 'medium');
    });

    test('厂商配置也是默认档时，就根本不发送这个字段', () async {
      Map<String, dynamic>? sent;
      final client = MockClient.streaming((req, body) async {
        sent = jsonDecode((req as http.Request).body) as Map<String, dynamic>;
        return http.StreamedResponse(
          http.ByteStream.fromBytes(utf8.encode('data: [DONE]\n\n')),
          200,
        );
      });

      await for (final _ in ChatClient(client: client).streamChat(
        profile: profile(effort: ''),
        reasoningEffort: '',
        messages: [
          {'role': 'user', 'content': 'hi'}
        ],
      )) {}

      expect(sent!.containsKey('reasoning_effort'), isFalse);
    });
  });

  group('厂商不认这个等级时自动退档', () {
    test('400 报错里提到 reasoning_effort → 自动用 low 重试', () async {
      final attempts = <Map<String, dynamic>>[];
      final client = MockClient.streaming((req, body) async {
        final sent = jsonDecode((req as http.Request).body) as Map<String, dynamic>;
        attempts.add(sent);
        if (sent['reasoning_effort'] == 'xhigh') {
          return http.StreamedResponse(
            http.ByteStream.fromBytes(utf8.encode(
                '{"error":{"message":"invalid reasoning_effort: \\"xhigh\\""}}')),
            400,
          );
        }
        return http.StreamedResponse(
          http.ByteStream.fromBytes(
              utf8.encode('data: {"choices":[{"delta":{"content":"好"}}]}\n\ndata: [DONE]\n\n')),
          200,
        );
      });

      final out = <String>[];
      await for (final d in ChatClient(client: client).streamChat(
        profile: profile(),
        reasoningEffort: 'xhigh',
        messages: [
          {'role': 'user', 'content': 'hi'}
        ],
      )) {
        out.add(d);
      }

      expect(attempts.length, 2);
      expect(attempts[0]['reasoning_effort'], 'xhigh');
      expect(attempts[1]['reasoning_effort'], 'low');
      expect(out.join(), '好');
    });
  });

  group('会话能记住自己的等级', () {
    test('存进 JSON 再读出来不丢', () {
      final s = ChatSession(
        id: 's1',
        title: '测试',
        model: 'MiniMax-M4',
        thinkingLevel: 'high',
      );
      final back = ChatSession.fromJson(s.toJson());
      expect(back.thinkingLevel, 'high');
      expect(back.model, 'MiniMax-M4');
    });

    test('老存档没有这个字段也不报错', () {
      final back = ChatSession.fromJson({'id': 's1', 'title': '老会话'});
      expect(back.thinkingLevel, '');
    });
  });
}
