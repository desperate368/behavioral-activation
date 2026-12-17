// LLM 接入层：OpenAI 兼容协议，默认 MiniMax，BaseUrl/模型/Key 全可配。
//
// 设计要点：
// 1. 只用 OpenAI 兼容的 /chat/completions，所以 MiniMax / DeepSeek / OpenAI /
//    任何本地代理（把 baseUrl 指到 http://127.0.0.1:port/v1）都能接，切换厂商不用改代码。
// 2. 不依赖 response_format，各家对它的支持不一致；改为在 prompt 里要求 JSON，
//    解析时容错剥掉 markdown 代码块，兼容性最好。
// 3. 提示词是 BA（行为激活疗法）的契约，不是通用「帮我拆任务」——
//    第一步必须荒谬地小、每步有可验证产出、禁止不可验证动作。

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'models.dart';

class LlmException implements Exception {
  LlmException(this.message, {this.retryable = false});

  final String message;

  /// 换 MiniMax 的另一个域名重试值不值得。
  ///
  /// 只有「这个域名不通」类的问题才值得：网络失败、超时、5xx。
  /// 4xx（鉴权 / 请求本身错了）、输出被截断、返回不是 JSON —— 换域名也一样，
  /// 重试只是白等一轮 90 秒。
  final bool retryable;

  @override
  String toString() => message;
}

/// AI 拆解出来的一个步骤。
class PlanStep {
  PlanStep({required this.title, required this.minutes, this.note = ''});

  final String title;
  final int minutes;
  final String note;

  static PlanStep fromJson(Map<String, dynamic> j) => PlanStep(
        title: (j['title'] as String? ?? '').trim(),
        minutes: (j['minutes'] as num?)?.toInt() ?? 10,
        note: (j['note'] as String? ?? '').trim(),
      );
}

class DecompositionResult {
  DecompositionResult({required this.thinking, required this.steps});
  final String thinking;
  final List<PlanStep> steps;
}

/// 厂商是不是不认这个思考等级。
bool _isBadReasoningEffort(String message) {
  final m = message.toLowerCase();
  return m.contains('reasoning_effort') ||
      m.contains('reasoning effort') ||
      m.contains('thinking.type') ||
      (m.contains('effort') && m.contains('not allowed'));
}

class LlmClient {
  LlmClient({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const _timeout = Duration(seconds: 90);

  /// 发一轮对话，返回纯文本内容。
  ///
  /// [maxTokens] 对推理模型（MiniMax M 系列）要留够——它们会先花一大截 token
  /// 写 reasoning_content，再输出最终答案。给太小会导致最终答案被截断。
  ///
  /// [messages] 用 `Map<String, dynamic>` 而不是 `Map<String, String>`，
  /// 是为了支持**多模态**：user 消息的 content 可以是一个数组，
  /// 里面混着文字和图片（见 vision.dart）。
  Future<String> chat({
    required LlmProfile profile,
    required List<Map<String, dynamic>> messages,
    double temperature = 0.7,
    int maxTokens = 8000,
  }) async {
    if (profile.baseUrl.trim().isEmpty) {
      throw LlmException('未配置 BaseUrl，请到「设置」里填写。');
    }

    // MiniMax 的三个域名（cn → minimaxi → chat）实测都通，但用户不该自己挑一个、
    // 挑错了还不知道。所以这里挨个试：某个域名连不上 / 超时 / 5xx 就换下一个。
    // 别的厂商只有它自己一个，行为不变。
    final candidates = miniMaxCandidates(profile.baseUrl);
    for (var i = 0; i < candidates.length; i++) {
      try {
        return await _chatOnce(
          profile: profile,
          base: candidates[i],
          messages: messages,
          temperature: temperature,
          maxTokens: maxTokens,
        );
      } on LlmException catch (e) {
        final isLast = i == candidates.length - 1;
        if (!e.retryable || isLast) rethrow;
      }
    }
    // 循环里要么 return 要么 rethrow，走不到这里；写一句让分析器放心。
    throw LlmException('没有可用的域名');
  }

  /// 往一个确定的 BaseUrl 发一轮对话。
  Future<String> _chatOnce({
    required LlmProfile profile,
    required String base,
    required List<Map<String, dynamic>> messages,
    required double temperature,
    required int maxTokens,
  }) async {
    var baseUrl = base.trim();
    if (baseUrl.endsWith('/')) baseUrl = baseUrl.substring(0, baseUrl.length - 1);

    final uri = Uri.parse('$baseUrl/chat/completions');
    // 本地代理（127.0.0.1 / 10.0.2.2 / localhost）通常不需要 API Key
    final isLocal = const {'127.0.0.1', 'localhost', '10.0.2.2', '0.0.0.0'}
        .contains(uri.host);
    if (profile.apiKey.trim().isEmpty && !isLocal) {
      throw LlmException('未配置 API Key，请到「设置」里填写。');
    }

    final query = <String, String>{};
    if (profile.groupId.trim().isNotEmpty) {
      query['GroupId'] = profile.groupId.trim();
    }
    final url = uri.replace(queryParameters: query.isEmpty ? null : query);

    final body = jsonEncode({
      'model': profile.model,
      'messages': messages,
      'temperature': temperature,
      'max_tokens': maxTokens,
      // 只有认这个参数的厂商才发。MiniMax M 系列认；填 'low' 能大幅减少思考 token。
      if (profile.reasoningEffort.isNotEmpty)
        'reasoning_effort': profile.reasoningEffort,
    });

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json',
    };
    if (profile.apiKey.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${profile.apiKey}';
    }

    http.Response resp;
    try {
      resp = await _client
          .post(url, headers: headers, body: body)
          .timeout(_timeout);
    } on TimeoutException {
      throw LlmException(
        '请求超时（${_timeout.inSeconds}s），模型可能太慢或网络不通。',
        retryable: true,
      );
    } catch (e) {
      throw LlmException('网络请求失败：$e', retryable: true);
    }

    if (resp.statusCode != 200) {
      throw LlmException(
        '接口返回 ${resp.statusCode}：${_shorten(resp.body)}',
        // 5xx 是服务端的问题，换个域名可能就好了；4xx 是请求 / 鉴权本身的问题
        retryable: resp.statusCode >= 500,
      );
    }

    final Map<String, dynamic> json;
    try {
      json = jsonDecode(resp.body) as Map<String, dynamic>;
    } catch (e) {
      throw LlmException('返回内容不是合法 JSON：${_shorten(resp.body)}');
    }

    final choices = json['choices'];
    if (choices is! List || choices.isEmpty) {
      throw LlmException('返回里没有 choices：${_shorten(resp.body)}');
    }
    final first = choices.first;
    String? content;
    String? reasoning;
    String? finishReason;
    if (first is Map<String, dynamic>) {
      finishReason = first['finish_reason'] as String?;
      final msg = first['message'];
      if (msg is Map<String, dynamic>) {
        content = msg['content'] as String?;
        // MiniMax 等推理模型会额外给 reasoning_content（思维链）。
        // 它不是最终答案，不能当答案用。
        reasoning = msg['reasoning_content'] as String?;
      }
      content ??= first['text'] as String?;
    }

    if (content == null || content.trim().isEmpty) {
      // 典型场景：推理模型的 max_tokens 太小，推理没结束就被截断，
      // 最终答案根本没生成出来（content 为空，只有 reasoning_content）。
      if (reasoning != null && reasoning.trim().isNotEmpty) {
        throw LlmException(
          '模型输出被截断了——它一直在思考（reasoning），还没输出最终答案就达到了 '
          'max_tokens 上限。\n'
          '通常是因为目标描述太长、或者模型推理比较费 token。\n'
          '建议：换个更快的模型（如 MiniMax-M3.1-Flash），或把目标写得更简短一点。\n'
          '（截断时的思维过程：${_shorten(reasoning, 160)}）',
        );
      }
      if (finishReason == 'length') {
        throw LlmException(
            '模型输出被截断（达到 max_tokens 上限），没有拿到完整答案。请重试或换模型。');
      }
      throw LlmException('模型返回了空内容：${_shorten(resp.body)}');
    }
    return content;
  }

  /// 拉取该厂商可用的模型列表。
  ///
  /// 大多数 OpenAI 兼容服务都实现了 `GET /v1/models`。
  /// 拿到了就不用手填模型名——模型改名了也不会填错。
  static Future<List<String>> listModels(LlmProfile p, {http.Client? client}) async {
    if (p.baseUrl.trim().isEmpty) throw LlmException('BaseUrl 为空');
    // 和 chat 一样：MiniMax 的三个域名挨个试（这里每个请求最多 15 秒，失败了重试很便宜）
    final candidates = miniMaxCandidates(p.baseUrl);
    for (var i = 0; i < candidates.length; i++) {
      try {
        return await _listModelsOnce(p, candidates[i], client);
      } on LlmException {
        if (i == candidates.length - 1) rethrow;
      }
    }
    throw LlmException('没有可用的域名');
  }

  static Future<List<String>> _listModelsOnce(
    LlmProfile p,
    String baseUrl,
    http.Client? client,
  ) async {
    var base = baseUrl.trim();
    if (base.endsWith('/')) base = base.substring(0, base.length - 1);

    final http.Response resp;
    try {
      resp = await (client ?? http.Client())
          .get(Uri.parse('$base/models'), headers: {
            'Accept': 'application/json',
            if (p.apiKey.trim().isNotEmpty)
              'Authorization': 'Bearer ${p.apiKey.trim()}',
          })
          .timeout(const Duration(seconds: 15));
    } catch (e) {
      throw LlmException('拉模型列表失败：$e');
    }
    if (resp.statusCode != 200) {
      throw LlmException('拉模型列表返回 ${resp.statusCode}');
    }
    try {
      final decoded = jsonDecode(resp.body);
      if (decoded is! Map<String, dynamic>) throw const FormatException();
      final data = decoded['data'];
      if (data is! List) return const [];
      final ids = <String>[];
      for (final m in data) {
        if (m is Map<String, dynamic> && m['id'] is String) {
          ids.add(m['id'] as String);
        }
      }
      ids.sort();
      return ids;
    } catch (e) {
      throw LlmException('模型列表格式不对');
    }
  }

  /// 简单的连通性测试：发一个极短的请求。
  Future<String> testConnection(LlmProfile p) async {
    final out = await chat(
      profile: p,
      messages: [
        {'role': 'user', 'content': '回复两个字：可以'},
      ],
      temperature: 0.1,
      maxTokens: 16,
    );
    return out.trim();
  }

  /// BA 目标拆解。
  Future<DecompositionResult> decomposeGoal({
    required LlmProfile profile,
    required String goalTitle,
    String why = '',
    int maxMinutes = 120,
  }) async {
    final prompt = _decomposePrompt(goalTitle, why, maxMinutes);

    String raw;
    try {
      raw = await chat(
        profile: profile,
        messages: [
          {'role': 'system', 'content': _decomposeSystem},
          {'role': 'user', 'content': prompt},
        ],
        temperature: 0.6,
        maxTokens: 16000,
      );
    } on LlmException catch (e) {
      // 厂商不认这个思考等级时，退到 low 重试一次。
      // （不同厂商支持的档位不一样，MiniMax 只接受 low/medium/high/xhigh/max，
      //   明确拒绝 none 和 off。）
      if (_isBadReasoningEffort(e.message) && profile.reasoningEffort != 'low') {
        final retry = LlmProfile(
          id: profile.id,
          name: profile.name,
          baseUrl: profile.baseUrl,
          model: profile.model,
          apiKey: profile.apiKey,
          groupId: profile.groupId,
          isDefault: profile.isDefault,
          reasoningEffort: 'low',
        );
        raw = await chat(
          profile: retry,
          messages: [
            {'role': 'system', 'content': _decomposeSystem},
            {'role': 'user', 'content': prompt},
          ],
          temperature: 0.6,
          maxTokens: 16000,
        );
      } else if (e.message.contains('截断') &&
          profile.reasoningEffort != 'low') {
        // 推理模型思考太长被截断时，用低推理强度重试一次。
        // 实测 low 档能把思考 token 从几千降到一百多，基本不会再截断。
        final retry = LlmProfile(
          id: profile.id,
          name: profile.name,
          baseUrl: profile.baseUrl,
          model: profile.model,
          apiKey: profile.apiKey,
          groupId: profile.groupId,
          isDefault: profile.isDefault,
          reasoningEffort: 'low',
        );
        raw = await chat(
          profile: retry,
          messages: [
            {'role': 'system', 'content': _decomposeSystem},
            {'role': 'user', 'content': prompt},
          ],
          temperature: 0.6,
          maxTokens: 16000,
        );
      } else {
        rethrow;
      }
    }

    final obj = _extractJsonObject(raw);
    if (obj == null) {
      throw LlmException('模型没有返回可解析的 JSON：${_shorten(raw)}');
    }
    final rawSteps = obj['steps'];
    if (rawSteps is! List || rawSteps.isEmpty) {
      throw LlmException('模型返回里没有 steps：${_shorten(raw)}');
    }
    final steps = rawSteps
        .whereType<Map<String, dynamic>>()
        .map(PlanStep.fromJson)
        .where((s) => s.title.isNotEmpty)
        .toList();
    if (steps.isEmpty) {
      throw LlmException('模型返回的 steps 全是空的。');
    }
    return DecompositionResult(
      thinking: (obj['thinking'] as String? ?? '').trim(),
      steps: steps,
    );
  }

  /// 基于最近日志生成回顾洞察。
  Future<List<String>> reviewInsights({
    required LlmProfile profile,
    required List<ActivityLog> logs,
    int days = 7,
  }) async {
    final payload = jsonEncode(logs
        .map((l) => {
              'title': l.title,
              'doneAt': l.doneAt.toIso8601String().substring(0, 10),
              'predPleasure': l.predPleasure,
              'actPleasure': l.actPleasure,
              'predMastery': l.predMastery,
              'actMastery': l.actMastery,
              'moodBefore': l.moodBefore,
              'moodAfter': l.moodAfter,
              'minutes': l.minutes,
            })
        .toList());

    final raw = await chat(
      profile: profile,
      messages: [
        {'role': 'system', 'content': _reviewSystem},
        {'role': 'user', 'content': '最近 $days 天的行为记录（JSON）：\n$payload'},
      ],
      temperature: 0.5,
      maxTokens: 4000,
    );

    final obj = _extractJsonObject(raw);
    if (obj == null) {
      throw LlmException('模型没有返回可解析的 JSON：${_shorten(raw)}');
    }
    final list = obj['insights'];
    if (list is! List) return const [];
    return list.map((e) => e.toString().trim()).where((e) => e.isNotEmpty).toList();
  }

  // ---------- prompt ----------

  static const _decomposeSystem = '''
你是一位行为激活疗法（Behavioral Activation, BA）的教练。

用户会因为"要做的太难"而陷入回避循环。你要做的是把一个大目标拆成极小、
当天就能完成、且有明确产出的行动步骤，让用户从"第一步就不想开始"变成"第一步太简单了不可能失败"。

硬性规则：
1. 第一步必须小到 2 分钟内能做完，而且有看得见的产出。
   好例子：打开文档并在第一行写下三个字；走到门口；倒一杯水；打开邮件新建一份草稿。
   坏例子：整理思路；准备材料；想一想怎么做。
2. 每一步预计耗时 ≤ 15 分钟，而且产出是可验证的（写下了什么 / 发出了什么 / 完成了什么）。
   禁止出现"想一想""梳理一下""反思""复盘"这类不可验证的动作。
3. 总步数 3~7，宁少勿多。
4. 步骤按建议的执行顺序排列，但每一步本身都要能独立做完——
   如果某一步非要等前面那步做完才能做，说明它不是一个动作，把它再拆细一点。
5. 不要输出建议性、解释性、鼓励性文字，只输出动作。
6. minutes 填你认为完成这一步实际需要的分钟数（2~15）。

直接输出 JSON，不要 markdown 代码块，不要任何额外说明。
{"thinking":"不超过60字的拆解思路","steps":[{"title":"动作","minutes":5,"note":"为什么这一步足够小"}]}
''';

  static String _decomposePrompt(String goal, String why, int maxMinutes) {
    final buffer = StringBuffer('大目标：$goal');
    if (why.trim().isNotEmpty) buffer.write('\n我为什么要做：${why.trim()}');
    buffer.write('\n我这次最多能投入约 $maxMinutes 分钟。');
    buffer.write('\n请把上面的目标拆成 3~7 个行动步骤。');
    return buffer.toString();
  }

  static const _reviewSystem = '''
你是一位行为激活疗法（Behavioral Activation, BA）的教练，基于用户的行为记录给出洞察。

要求：
- 2~4 条，每条一行，30 字以内。只写基于数据的观察，不要鸡汤，不要"多运动早睡"这类通用建议。
- 重点回答：
  a) 掌控感与愉悦感的关系：用户是否在用"低掌控但愉悦"的活动回避"高掌控"的活动？
     如果用户有掌控感活动缺失，明确指出。
  b) 预期偏差：用户预计做完会变差、实际变好了的情况出现了几次？
     这是认知改变的直接证据，要明确点出来并给次数。
  c) 有效模式：哪一类活动做完后掌控感稳定上升？下次可以多排这类。
- 不要给医学诊断，不要建议就医措辞（除非数据明显提示需要），不要评价用户的人格。

只输出 JSON，不要 markdown 代码块：
{"insights":["观察1","观察2"]}
''';

  /// 从模型输出里抠出 JSON 对象（容忍 ```json 包裹、前后废话）。
  /// 从可能带 markdown 围栏的文本里抠出 JSON 对象。
  static Map<String, dynamic>? extractJsonObject(String raw) => _extractJsonObject(raw);

  static Map<String, dynamic>? _extractJsonObject(String raw) {
    var s = raw.trim();
    // 去掉 markdown 代码块
    final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```', multiLine: true);
    final m = fence.firstMatch(s);
    if (m != null) s = m.group(1)!.trim();
    // 直接试整体解析
    Map<String, dynamic>? parsed = _tryParse(s);
    if (parsed != null) return parsed;
    // 找第一个 { 到最后一个 }
    final start = s.indexOf('{');
    final end = s.lastIndexOf('}');
    if (start >= 0 && end > start) {
      parsed = _tryParse(s.substring(start, end + 1));
      if (parsed != null) return parsed;
    }
    return null;
  }

  static Map<String, dynamic>? _tryParse(String s) {
    try {
      final v = jsonDecode(s);
      return v is Map<String, dynamic> ? v : null;
    } catch (_) {
      return null;
    }
  }

  static String _shorten(String s, [int n = 300]) {
    final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
    return t.length <= n ? t : '${t.substring(0, n)}…';
  }
}
