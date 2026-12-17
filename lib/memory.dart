// AI 聊天的「记忆」：自动抽取 + 检索注入 + 用户可管理。
//
// 分三层：
//   1. 会话记忆 —— 本次对话的历史（自动带进 prompt）
//   2. 长期记忆 —— 跨会话的事实（存在本机，AI 自己抽取，用户可以看/改/删）
//   3. 数据上下文 —— 睡眠日记、行为记录（不是"记忆"，是事实数据）
//
// 长期记忆的检索用**字符 n-gram 重合度**打分，不用向量：
// 中文没有空格分词，向量 embedding 又要多一次 API 调用和一套索引，
// 对自用规模来说字符 bigram 的效果足够，而且完全离线、零依赖。

import 'dart:convert';
import 'dart:math' as math;

import 'chat.dart';
import 'models.dart';

/// 抽取记忆用的提示词。
const String _extractSystem = '''你在帮一个私人助手维护「关于用户的长期记忆」。

从对话里挑出**值得长期记住**的内容。判断标准：
- 记：稳定的作息习惯、稳定的工作状态、偏好、反复出现的困扰、长期计划、称呼。
  例：「通常 1 点后才睡得着」「在准备换工作」「不喜欢被催」「咖啡因只在早上喝」。
- 不记：一次性的闲聊、情绪的 momentary 波动、可以随时查到的信息、
  敏感信息（身份证号、银行卡、密码、具体住址）、你已经说过会变的事。

要求：
- 每条一句话，30 字以内，用陈述句，保留具体信息（别写"用户作息不规律"，
  要写"通常凌晨 1 点半才上床"）。
- 最多 5 条。宁少勿多——记忆多了每轮都要塞进 prompt，反而变笨。
- 如果这一轮对话里没有值得记的，就返回空数组。

只输出 JSON，不要 markdown 代码块，不要额外说明：
{"memories":[{"content":"一句话事实","category":"作息|工作|偏好|困扰|计划"}]}
''';

/// 从一轮对话里抽取候选记忆。返回空列表表示这轮没什么好记的。
Future<List<MemoryEntry>> extractMemories({
  required LlmProfile profile,
  required List<ChatMessage> conversation,
  List<MemoryEntry> existing = const [],
  String? model,
}) async {
  if (conversation.isEmpty) return const [];

  final known = existing.map((m) => '- ${m.content}').join('\n');
  final transcript = conversation
      .where((m) => m.content.trim().isNotEmpty)
      .map((m) => '${m.isUser ? '用户' : '助手'}：${m.content.trim()}')
      .join('\n');

  final userMsg = StringBuffer();
  if (known.trim().isNotEmpty) {
    userMsg.writeln('已经记住的事（不要重复记这些）：');
    userMsg.writeln(known);
    userMsg.writeln();
  }
  userMsg.writeln('这轮对话：');
  userMsg.writeln(transcript);

  final res = await ChatClient().complete(
    profile: profile,
    model: model,
    temperature: 0.2,
    maxTokens: 1200,
    messages: [
      {'role': 'system', 'content': _extractSystem},
      {'role': 'user', 'content': userMsg.toString()},
    ],
  );

  final raw = res.content.trim();
  if (raw.isEmpty) return const [];
  final obj = _extractJsonObject(raw);
  if (obj == null) return const [];

  final list = obj['memories'];
  if (list is! List) return const [];

  final out = <MemoryEntry>[];
  for (final item in list) {
    String content;
    String category = '';
    if (item is String) {
      content = item.trim();
    } else if (item is Map) {
      content = (item['content'] as String? ?? '').trim();
      category = (item['category'] as String? ?? '').trim();
    } else {
      continue;
    }
    if (content.isEmpty || content.length > 120) continue;
    // 和已有的太像就不重复记
    if (existing.any((m) => _similar(m.content, content))) continue;
    if (out.any((m) => _similar(m.content, content))) continue;
    out.add(MemoryEntry(
      id: 'mem${DateTime.now().microsecondsSinceEpoch}_${out.length}',
      content: content,
      source: 'auto',
      category: category,
    ));
  }
  return out;
}

/// 挑出和当前问题相关的记忆。
///
/// 命中的排前面；都没命中就按「最近用过的」兜底，
/// 保证 AI 至少带着已有记忆说话。
List<MemoryEntry> retrieveMemories(
  List<MemoryEntry> all,
  String query, {
  int limit = 8,
}) {
  if (all.isEmpty) return const [];
  if (limit <= 0) return const [];

  final q = _grams(query);
  final qChars = _chars(query);
  final scored = <_Scored>[];
  for (final m in all) {
    final g = _grams(m.content);
    final overlap = q.intersection(g).length;
    var score = 0.0;
    if (q.isNotEmpty && g.isEmpty) {
      score = 0;
    } else {
      // bigram 抓「词组级」重合，unigram 抓「字级」重合。
      // 两者都要：中文里「睡觉」和「才睡得着」没有共同 bigram，
      // 只有单字「睡」重合——只靠 bigram 会漏掉这类最常见的语义关联。
      final big = _cosine(q.length, g.length, overlap);
      final cOverlap = qChars.intersection(_chars(m.content)).length;
      final uni = _cosine(qChars.length, _chars(m.content).length, cOverlap);
      score = 0.7 * big + 0.3 * uni;
    }
    // 「命中过的次数」只做**微调**，绝不能盖过内容相关性——
    // 否则一条被引用过几十次的过时记忆会永远排第一（记忆污染）。
    // 所以用「乘性 + 极小的加性」：相关性为 0 的记忆再怎么常用也还是 0。
    final bump = m.useCount.clamp(0, 5);
    score = score * (1 + bump * 0.05) + bump * 0.001;
    scored.add(_Scored(m, score));
  }

  scored.sort((a, b) {
    final c = b.score.compareTo(a.score);
    if (c != 0) return c;
    return b.memory.createdAt.compareTo(a.memory.createdAt);
  });

  final hits = scored.where((s) => s.score > 0).map((s) => s.memory).toList();
  if (hits.length >= limit) return hits.take(limit).toList();

  // 不够就按最近的补齐
  final picked = <String>{for (final m in hits) m.id};
  for (final s in scored) {
    if (picked.length >= limit) break;
    if (picked.add(s.memory.id)) hits.add(s.memory);
  }
  return hits;
}

/// 两句话是不是 basically 同一件事（字符重合度超过 0.75 就算重复）。
bool _similar(String a, String b) {
  if (a == b) return true;
  final ga = _grams(a);
  final gb = _grams(b);
  if (ga.isEmpty || gb.isEmpty) return false;
  final overlap = ga.intersection(gb).length;
  final denom = _sqrt((ga.length * gb.length).toDouble());
  if (denom == 0) return false;
  return overlap / denom > 0.75;
}

/// 取字符 bigram + 英文单词，做集合。
Set<String> _grams(String text) {
  final s = text.toLowerCase().trim();
  final out = <String>{};
  if (s.isEmpty) return out;
  // 英文单词
  for (final w in s.split(RegExp(r'[^a-z0-9]+'))) {
    if (w.length >= 2) out.add(w);
  }
  // 字符 bigram（对中文有效）
  final runes = s.runes.toList();
  if (runes.length == 1) {
    out.add(String.fromCharCode(runes.first));
  } else {
    for (var i = 0; i + 1 < runes.length; i++) {
      out.add(String.fromCharCode(runes[i]) + String.fromCharCode(runes[i + 1]));
    }
  }
  return out;
}

/// 余弦相似度：重合数 / sqrt(两边长度乘积)。
double _cosine(int lenA, int lenB, int overlap) {
  if (lenA == 0 || lenB == 0) return 0;
  return overlap / _sqrt((lenA * lenB).toDouble());
}

/// 取字符集合（中文按单字，英文按单词）。
Set<String> _chars(String text) {
  final s = text.toLowerCase().trim();
  final out = <String>{};
  for (final w in s.split(RegExp(r'[^a-z0-9]+'))) {
    if (w.length >= 2) out.add(w);
  }
  for (final r in s.runes) {
    final c = String.fromCharCode(r);
    if (RegExp(r'[\u4e00-\u9fff]').hasMatch(c)) out.add(c);
  }
  return out;
}

double _sqrt(double v) => v <= 0 ? 0 : math.sqrt(v);

class _Scored {
  _Scored(this.memory, this.score);
  final MemoryEntry memory;
  final double score;
}

/// 从可能带 markdown 围栏的文本里抠出 JSON 对象。
Map<String, dynamic>? _extractJsonObject(String raw) {
  var text = raw.trim();
  final fence = RegExp(r'```(?:json)?\s*([\s\S]*?)```');
  final m = fence.firstMatch(text);
  if (m != null) text = m.group(1)!.trim();
  final start = text.indexOf('{');
  final end = text.lastIndexOf('}');
  if (start < 0 || end <= start) return null;
  try {
    return jsonDecode(text.substring(start, end + 1)) as Map<String, dynamic>;
  } catch (_) {
    return null;
  }
}
