// AI 聊天的客户端：OpenAI 兼容的**流式**（SSE）对话。
//
// 为什么要流式：非流式要等模型把整段话想完、写完才一次性返回，
// MiniMax-M4 实测要 10~60 秒——用户面对一个空白的等待框会以为卡死了。
// 流式（打字机效果）第一个字通常 1 秒内就出来，体验完全是两回事。
//
// 流式协议（SSE）：
//   POST {baseUrl}/chat/completions  body 里带 "stream": true
//   响应 Content-Type: text/event-stream
//   一行一个事件： "data: {json}"
//   结束标记：      "data: [DONE]"
//
// 注意：MiniMax 等推理模型在流式里还会给 delta.reasoning_content（思维链），
// 那个**不是答案**，不能拼到回复正文里。单独收着，或者直接丢掉。

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'llm.dart';
import 'models.dart';

/// 厂商是不是不认这个思考等级。
bool _isBadEffort(String body) {
  final m = body.toLowerCase();
  return m.contains('reasoning_effort') ||
      m.contains('reasoning effort') ||
      (m.contains('effort') && m.contains('not allowed'));
}

/// 一条流式请求的结果。
class ChatStreamResult {
  const ChatStreamResult({required this.content, required this.reasoning});

  final String content;

  /// 模型的思维链（可选，用于「正在思考」提示）。
  final String reasoning;
}

class ChatClient {
  ChatClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  /// 等待响应头的超时。流式的正文不再设总超时（长回答不该被腰斩）。
  static const _headerTimeout = Duration(seconds: 120);

  /// 流式聊天。每收到一段增量文本就 yield 一次。
  ///
  /// [messages] 里最后一条必须是 user 的消息。
  /// [model] 可以覆盖 profile 里的模型（聊天页要能切模型）。
  /// [reasoningEffort] 可以覆盖 profile 里的思考等级（聊天页要能切等级）。
  ///   传 null 就用 profile 的设置。
  Stream<String> streamChat({
    required LlmProfile profile,
    required List<Map<String, dynamic>> messages,
    String? model,
    String? reasoningEffort,
    double temperature = 0.7,
    int maxTokens = 4000,
  }) async* {
    final effort = reasoningEffort ?? profile.reasoningEffort;

    // MiniMax 的三个域名挨个试：连接不上 / 超时 / 5xx 就换下一个。
    // 只在**还没吐出任何内容**之前才重试 —— 流到一半再换域名会变成拼接的半截回答。
    final bases = miniMaxCandidates(profile.baseUrl);
    for (var i = 0; i < bases.length; i++) {
      var base = bases[i];
      if (base.endsWith('/')) base = base.substring(0, base.length - 1);
      final isLast = i == bases.length - 1;

      var uri = Uri.parse('$base/chat/completions');
      if (profile.groupId.trim().isNotEmpty) {
        uri = uri.replace(queryParameters: {'GroupId': profile.groupId.trim()});
      }

      final req = http.Request('POST', uri);
      req.headers.addAll({
        'Content-Type': 'application/json',
        'Accept': 'text/event-stream',
        if (profile.apiKey.trim().isNotEmpty)
          'Authorization': 'Bearer ${profile.apiKey.trim()}',
      });
      req.body = jsonEncode({
        'model': (model?.trim().isNotEmpty ?? false) ? model!.trim() : profile.model,
        'messages': messages,
        'temperature': temperature,
        'max_tokens': maxTokens,
        'stream': true,
        // 只有认这个参数的厂商才发。MiniMax M 系列认；填 'low' 能大幅减少思考 token。
        if (effort.trim().isNotEmpty) 'reasoning_effort': effort.trim(),
      });

      http.StreamedResponse resp;
      try {
        resp = await _client.send(req).timeout(_headerTimeout);
      } on TimeoutException {
        if (!isLast) continue;
        throw LlmException('连接超时（${_headerTimeout.inSeconds}s），网络可能不通。');
      } catch (e) {
        if (!isLast) continue;
        throw LlmException('网络请求失败：$e');
      }

      if (resp.statusCode != 200) {
        final body = await resp.stream.bytesToString();
        final msg = '接口返回 ${resp.statusCode}：${_shorten(body)}';
        // 厂商不认这个思考等级（比如选了 minimal/off，而它只支持 low/medium/high）→
        // 退到 low 再试一次，别让用户卡在这。
        if (_isBadEffort(body) && effort.trim().isNotEmpty && effort.trim() != 'low') {
          yield* streamChat(
            profile: profile,
            messages: messages,
            model: model,
            reasoningEffort: 'low',
            temperature: temperature,
            maxTokens: maxTokens,
          );
          return;
        }
        // 5xx 是服务端的问题，换个域名可能就好了；4xx 是请求 / 鉴权本身的问题
        if (resp.statusCode >= 500 && !isLast) continue;
        throw LlmException(msg);
      }

      yield* _readStream(resp);
      return;
    }
  }

  /// 读 SSE 流，每收到一段增量文本就 yield 一次。
  Stream<String> _readStream(http.StreamedResponse resp) async* {

    await for (final line in resp.stream
        .transform(utf8.decoder)
        .transform(const LineSplitter())) {
      final trimmed = line.trim();
      if (!trimmed.startsWith('data:')) continue; // 可能是注释行或空行
      final payload = trimmed.substring(5).trim();
      if (payload.isEmpty) continue;
      if (payload == '[DONE]') break;

      Map<String, dynamic> json;
      try {
        json = jsonDecode(payload) as Map<String, dynamic>;
      } catch (_) {
        continue; // 半截数据，忽略
      }

      // 某些厂商会用 SSE 的 error 事件报错
      final err = json['error'];
      if (err is Map && err.isNotEmpty) {
        throw LlmException('模型返回错误：${err['message'] ?? err.toString()}');
      }

      final choices = json['choices'];
      if (choices is! List || choices.isEmpty) continue;
      final first = choices.first;
      if (first is! Map<String, dynamic>) continue;
      final delta = first['delta'];
      if (delta is! Map) continue;

      final content = delta['content'];
      if (content is String && content.isNotEmpty) {
        yield content;
      }
    }
  }

  /// 收集完整回复（不流式）。主要给「抽取记忆」这种短请求用。
  Future<ChatStreamResult> complete({
    required LlmProfile profile,
    required List<Map<String, String>> messages,
    String? model,
    double temperature = 0.3,
    int maxTokens = 2000,
  }) async {
    final body = jsonEncode({
      'model': (model?.trim().isNotEmpty ?? false) ? model!.trim() : profile.model,
      'messages': messages,
      'temperature': temperature,
      'max_tokens': maxTokens,
      if (profile.reasoningEffort.isNotEmpty)
        'reasoning_effort': profile.reasoningEffort,
    });

    // 和流式一样：MiniMax 的三个域名挨个试
    final bases = miniMaxCandidates(profile.baseUrl);
    for (var i = 0; i < bases.length; i++) {
      var base = bases[i];
      if (base.endsWith('/')) base = base.substring(0, base.length - 1);
      final isLast = i == bases.length - 1;
      var uri = Uri.parse('$base/chat/completions');
      if (profile.groupId.trim().isNotEmpty) {
        uri = uri.replace(queryParameters: {'GroupId': profile.groupId.trim()});
      }

      http.Response resp;
      try {
        resp = await _client
            .post(uri,
                headers: {
                  'Content-Type': 'application/json',
                  if (profile.apiKey.trim().isNotEmpty)
                    'Authorization': 'Bearer ${profile.apiKey.trim()}',
                },
                body: body)
            .timeout(const Duration(seconds: 120));
      } catch (e) {
        if (!isLast) continue;
        throw LlmException('网络请求失败：$e');
      }

      if (resp.statusCode != 200) {
        if (resp.statusCode >= 500 && !isLast) continue;
        throw LlmException('接口返回 ${resp.statusCode}：${_shorten(resp.body)}');
      }
      final json = jsonDecode(resp.body) as Map<String, dynamic>;
      final choices = json['choices'];
      if (choices is! List || choices.isEmpty) {
        throw LlmException('返回里没有 choices：${_shorten(resp.body)}');
      }
      final first = choices.first;
      final msg = first is Map<String, dynamic> ? first['message'] : null;
      final content = msg is Map<String, dynamic> ? msg['content'] as String? : null;
      final reasoning =
          msg is Map<String, dynamic> ? msg['reasoning_content'] as String? : null;
      return ChatStreamResult(
        content: content ?? '',
        reasoning: reasoning ?? '',
      );
    }
    throw LlmException('没有可用的域名');
  }

  static String _shorten(String s, [int n = 200]) {
    final t = s.replaceAll('\n', ' ').trim();
    return t.length <= n ? t : '${t.substring(0, n)}…';
  }
}

/// 聊天用的系统提示词。
///
/// 会把「记忆」和「最近的睡眠/行为数据」塞进去——这是这个聊天跟普通
/// 聊天机器人最大的区别：它知道你昨晚睡了几个小时、你今天做了什么。
const String kChatSystemBase = '''你是一个了解用户的私人助手，同时也是行为激活（BA）与失眠（CBT-I）方向的教练。

说话风格：
- 中文，像真人聊天一样直接、具体。不要长篇大论，不要分点罗列一堆建议。
- 先回应对方说的话本身，再给建议；不要一上来就给方案。
- 不确定的事情就说不确定，不要编造用户的睡眠数据或行为记录。

边界：
- 不做医学诊断，不下病名的结论。用户的失眠记录属于自助记录，
  如果数据呈现明显的持续恶化迹象，可以建议去看睡眠门诊或医生，但只提醒一次。
- 不评判用户的人格，不用"你要振作"这类空话。
''';

/// 把记忆、近期睡眠、近期行为拼成给模型看的上下文块。
String buildUserContext({
  List<MemoryEntry> memories = const [],
  List<SleepEntry> sleepEntries = const [],
  List<ActivityLog> logs = const [],
}) {
  final buf = StringBuffer();

  if (memories.isNotEmpty) {
    buf.writeln('【你记得的关于用户的事】');
    for (final m in memories) {
      final cat = m.category.isEmpty ? '' : '（${m.category}）';
      buf.writeln('- ${m.content}$cat');
    }
    buf.writeln();
  }

  if (sleepEntries.isNotEmpty) {
    buf.writeln('【用户最近的睡眠记录】');
    for (final e in sleepEntries) {
      final sol = e.sleepOnsetMinutes;
      final solText = sol == null ? '入睡时间未记' : '入睡用时 $sol 分钟';
      buf.writeln(
        '- ${e.date.month}/${e.date.day}：'
        '卧床 ${durationHours(e.timeInBedMinutes)}，'
        '睡着 ${durationHours(e.totalSleepMinutes)}，'
        '效率 ${e.sleepEfficiency.round()}%，'
        '$solText，夜里醒 ${e.awakenings} 次共 ${e.wasoMinutes} 分钟',
      );    }
    buf.writeln();
  }

  if (logs.isNotEmpty) {
    buf.writeln('【用户最近完成的行为】');
    for (final l in logs) {
      buf.writeln(
        '- ${l.title}：掌控感 ${l.actMastery}/5，愉悦感 ${l.actPleasure}/5'
        '（预计 ${l.predMastery}/${l.predPleasure}）',
      );
    }
    buf.writeln();
  }

  return buf.toString();
}

/// 分钟数 → "7小时30分"。
String durationHours(int minutes) {
  final h = minutes ~/ 60;
  final m = minutes % 60;
  if (h == 0) return '$m分';
  if (m == 0) return '$h小时';
  return '$h小时$m分';
}
