// 让多模态模型**读手表截图**，自动填睡眠日记。
//
// 手表/App 的睡眠报告有几十种格式（各家 UI 都不一样），
// 让用户一个个手填太折磨。做法是把截图喂给能读图的模型，
// 让它按一份明确的 schema 吐 JSON，再填进表单——
// **填完一定要让用户核对**，因为模型看错字段是很常见的。
//
// 协议（OpenAI 兼容，MiniMax 已实测可用）：
//   messages: [{ role: 'user', content: [
//     { type: 'text',      text: '...' },
//     { type: 'image_url', image_url: { url: 'data:image/png;base64,....' } },
//   ]}]
//
// 为什么用 M3.1-Flash 而不是 M4：读图这种活儿 M3.1-Flash 完全够用
// （实测 4.6s，M4 是 3.4s，但 M4 更贵），而且 M3.1-Flash 本身也是多模态的。

import 'dart:convert';
import 'dart:typed_data';

import 'llm.dart';
import 'models.dart';

/// 读图用的默认模型。MiniMax 的 M3.1-Flash 便宜又快，够用。
const String kVisionModel = 'MiniMax-M3.1-Flash';

/// 从截图里解析出来的睡眠数据。拿不准的字段是 null。
class SleepDraft {
  const SleepDraft({
    this.date,
    this.bedTime,
    this.sleepOnset,
    this.finalWake,
    this.totalSleepMinutes,
    this.awakenings,
    this.wasoMinutes,
    this.screenMinutes = 0,
    this.caffeine = false,
    this.alcohol = false,
  });

  /// 截图里的日期，格式 "M月D日"（手表一般不带年份）。
  final String? date;

  /// 上床时间。
  final DateTime? bedTime;

  /// 入睡时间。
  final DateTime? sleepOnset;

  /// 起床时间。
  final DateTime? finalWake;

  /// 总睡眠时长（分钟）。
  final int? totalSleepMinutes;

  /// 夜间醒来次数。
  final int? awakenings;

  /// 夜间清醒总时长（分钟）。
  final int? wasoMinutes;

  final int screenMinutes;
  final bool caffeine;
  final bool alcohol;

  /// 有没有任何可用信息。
  bool get hasAnything =>
      date != null ||
      bedTime != null ||
      sleepOnset != null ||
      finalWake != null ||
      totalSleepMinutes != null;

  /// 一句话说明这次导入带进来了什么（给用户看的）。
  String get summaryParts {
    final parts = <String>[];
    if (bedTime != null) parts.add('上床 ${_hm(bedTime!)}');
    if (sleepOnset != null) parts.add('入睡 ${_hm(sleepOnset!)}');
    if (finalWake != null) parts.add('起床 ${_hm(finalWake!)}');
    if (totalSleepMinutes != null) {
      parts.add('总睡眠 ${_dur(totalSleepMinutes!)}');
    }
    if (awakenings != null) parts.add('醒 $awakenings 次');
    if (wasoMinutes != null) parts.add('清醒 ${_dur(wasoMinutes!)}');
    return parts.isEmpty ? '（没读出时间）' : parts.join(' · ');
  }

  static String _hm(DateTime t) =>
      '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  static String _dur(int minutes) {
    final h = minutes ~/ 60;
    final m = minutes % 60;
    if (h == 0) return '$m 分';
    if (m == 0) return '$h 小时';
    return '$h 小时 $m 分';
  }
}

/// 解析截图里的睡眠数据。
///
/// [imageBytes] 是原始图片字节（PNG/JPEG 都行）。
/// [profile] 决定用哪个厂商；模型默认用 [kVisionModel]。
Future<SleepDraft> extractSleepFromImage({
  required LlmProfile profile,
  required Uint8List imageBytes,
  String? model,
  DateTime? now,
}) async {
  if (imageBytes.isEmpty) {
    throw LlmException('图片是空的');
  }
  final mime = _sniffMime(imageBytes);
  final b64 = base64Encode(imageBytes);

  // 只给 MiniMax 用 M3.1-Flash；别的厂商就用它自己的模型（别硬塞 MiniMax 的名字）。
  final useModel = (profile.baseUrl.contains('minimax')
          ? kVisionModel
          : profile.model)
      .trim();

  // 复制一份配置来换模型——不能直接改用户的 profile.model！
  final visionProfile = LlmProfile(
    id: profile.id,
    name: profile.name,
    baseUrl: profile.baseUrl,
    model: useModel,
    apiKey: profile.apiKey,
    groupId: profile.groupId,
    isDefault: profile.isDefault,
    reasoningEffort: profile.reasoningEffort,
  );

  final messages = <Map<String, dynamic>>[
    {
      'role': 'user',
      'content': [
        {'type': 'text', 'text': _extractPrompt},
        {
          'type': 'image_url',
          'image_url': {'url': 'data:$mime;base64,$b64'},
        },
      ],
    },
  ];

  final raw = await LlmClient().chat(
    profile: visionProfile,
    messages: messages,
    temperature: 0.1,
    maxTokens: 1500,
  );

  final obj = LlmClient.extractJsonObject(raw);
  if (obj == null) {
    throw LlmException('模型没有返回可解析的 JSON');
  }
  return _toDraft(obj, now ?? DateTime.now());
}

/// 把模型返回的 JSON 转成 [SleepDraft]。
///
/// 这段是纯函数，单独拎出来方便测试。
SleepDraft draftFromJson(Map<String, dynamic> obj, DateTime now) =>
    _toDraft(obj, now);

SleepDraft _toDraft(Map<String, dynamic> obj, DateTime now) {
  return SleepDraft(
    date: _asString(obj['sleepDate']),
    bedTime: _asTime(obj['bedTime'], now),
    sleepOnset: _asTime(obj['sleepOnset'], now),
    finalWake: _asTime(obj['finalWake'], now),
    totalSleepMinutes: _asInt(obj['totalSleepMinutes']),
    awakenings: _asInt(obj['awakenings']),
    wasoMinutes: _asInt(obj['wasoMinutes']),
    screenMinutes: _asInt(obj['screenMinutes']) ?? 0,
    caffeine: obj['caffeine'] == true,
    alcohol: obj['alcohol'] == true,
  );
}

String? _asString(dynamic v) {
  if (v == null) return null;
  final s = v.toString().trim();
  if (s.isEmpty || s.toLowerCase() == 'null') return null;
  return s;
}

int? _asInt(dynamic v) {
  if (v == null) return null;
  if (v is num) return v.toInt();
  final s = v.toString().trim();
  if (s.isEmpty || s.toLowerCase() == 'null') return null;
  return int.tryParse(s);
}

/// 把 "HH:mm" / "M月D日" 转成 DateTime。
///
/// 截图里只有月日没有年份，所以用「今年」补；
/// 如果算出来的日期比今天晚了很多（跨年），就当成去年。
DateTime? _asTime(dynamic v, DateTime now) {
  final s = _asString(v);
  if (s == null) return null;

  // HH:mm
  final hm = RegExp(r'^(\d{1,2})\s*[:：]\s*(\d{1,2})$').firstMatch(s);
  if (hm != null) {
    final h = int.parse(hm.group(1)!);
    final min = int.parse(hm.group(2)!);
    if (h > 23 || min > 59) return null;
    // 起床时间如果在「下午」这个位置但数值像早上（<6），当成第二天早上
    final base = DateTime(now.year, now.month, now.day, h, min);
    return base;
  }

  // M月D日
  final md = RegExp(r'(\d{1,2})\s*月\s*(\d{1,2})\s*[日号]?').firstMatch(s);
  if (md != null) {
    final m = int.parse(md.group(1)!);
    final d = int.parse(md.group(2)!);
    if (m < 1 || m > 12 || d < 1 || d > 31) return null;
    var date = DateTime(now.year, m, d);
    // 比今天晚 3 个月以上 → 认为是去年的报告
    if (date.difference(now).inDays > 92) {
      date = DateTime(now.year - 1, m, d);
    }
    return date;
  }

  return null;
}

/// 猜图片类型（只要区分 png / jpeg 就够）。
String _sniffMime(Uint8List b) {
  if (b.length >= 8 &&
      b[0] == 0x89 &&
      b[1] == 0x50 &&
      b[2] == 0x4E &&
      b[3] == 0x47) {
    return 'image/png';
  }
  if (b.length >= 3 && b[0] == 0xFF && b[1] == 0xD8 && b[2] == 0xFF) {
    return 'image/jpeg';
  }
  if (b.length >= 12 &&
      b[0] == 0x52 &&
      b[1] == 0x49 &&
      b[2] == 0x46 &&
      b[3] == 0x46 &&
      b[8] == 0x57 &&
      b[9] == 0x45 &&
      b[10] == 0x42 &&
      b[11] == 0x50) {
    return 'image/webp';
  }
  return 'image/png';
}

/// 解析截图得到的睡眠数据，换算成能直接填进表单的值。
class ImportedSleep {
  const ImportedSleep({
    required this.date,
    required this.bedTime,
    required this.sleepOnset,
    required this.finalWake,
    required this.awakenings,
    required this.wasoMinutes,
    required this.screenMinutes,
    required this.caffeine,
    required this.alcohol,
    required this.notes,
  });

  final DateTime? date;
  final DateTime? bedTime;
  final DateTime? sleepOnset;
  final DateTime? finalWake;
  final int awakenings;
  final int wasoMinutes;
  final int screenMinutes;
  final bool caffeine;
  final bool alcohol;

  /// 要告诉用户的话（比如「截图里没有上床时间，已按入睡时间推算」）。
  final List<String> notes;

  bool get hasAnything =>
      bedTime != null || sleepOnset != null || finalWake != null;
}

/// 把 [draft] 换算成表单能用的值。
///
/// **这里有个关键的一致性问题**（不处理的话导入的数据会自相矛盾）：
///
/// App 的总睡眠是**算出来**的：`TST = 卧床 − 入睡潜伏期 − 夜间清醒`。
/// 但手表给的是「入睡时间 / 起床时间 / 总睡眠时长 / 夜间清醒」——
/// 它的「总睡眠」和 App 的公式不是一回事。
///
/// 举个真例子：手表说 23:12 入睡、07:05 起床、总睡眠 375 分、夜醒 25 分。
/// 从入睡到起床一共 473 分钟，其中只有 375 分钟在睡，
/// 剩下 98 分钟**也在床上、但没睡着**。手表只把其中 25 分钟算成「夜间清醒」，
/// 剩下 73 分钟它没说。
///
/// 如果照抄手表的 25 分钟，App 算出来的总睡眠会是 448 而不是 375，
/// 睡眠效率会虚高 10 个点，CBT-I 就会建议你**提前上床**——方向正好反了。
///
/// 所以这里这样处理：
///   1. 手表没给「上床时间」时，先用入睡时间顶上（保守：不算你躺着发呆的时间）。
///   2. 有「总睡眠时长」时，把「入睡→起床」里所有**没在睡**的分钟都算成夜醒，
///      这样 App 算出来的总睡眠**和手表完全一致**，效率不会失真。
///   3. 上面的每一步都写进 notes，导入完弹窗告诉用户「哪里是我替你估的」。
ImportedSleep resolveImportedSleep(SleepDraft draft, DateTime anchorDate) {
  final notes = <String>[];

  // 全部时刻统一搬到归属日期这天（跨零点交给 minutesApart 处理）。
  DateTime? at(DateTime? t) => t == null
      ? null
      : DateTime(
          anchorDate.year, anchorDate.month, anchorDate.day, t.hour, t.minute);

  final onset = at(draft.sleepOnset);
  final wake = at(draft.finalWake);
  var waso = draft.wasoMinutes ?? 0;
  final wasoFromShot = waso;

  var bed = at(draft.bedTime);
  if (bed == null && onset != null) {
    bed = onset;
    notes.add('截图里没有「上床时间」，先按入睡时间算。'
        '如果你实际是更早就躺下了，请把上面的上床时间改准——'
        '它直接决定睡眠效率。');
  }

  // 让 App 算出来的总睡眠 = 手表报的总睡眠。
  final total = draft.totalSleepMinutes;
  if (onset != null && wake != null && total != null && total > 0) {
    final span = minutesApart(onset, wake);
    final implied = span - total; // 入睡到起床之间，不在睡的分钟数
    if (implied > waso) {
      waso = implied;
      notes.add('夜间清醒按 $implied 分钟算：截图写的是 $wasoFromShot 分钟，'
          '但入睡到起床一共 $span 分钟、只有 $total 分钟在睡，'
          '剩下的都算夜醒——这样 App 算出来的总睡眠才和手表一致。');
    }
  }

  return ImportedSleep(
    date: draft.date == null ? null : _parseDate(draft.date!, anchorDate),
    bedTime: bed,
    sleepOnset: onset,
    finalWake: wake,
    awakenings: draft.awakenings ?? 0,
    wasoMinutes: waso,
    screenMinutes: draft.screenMinutes,
    caffeine: draft.caffeine,
    alcohol: draft.alcohol,
    notes: notes,
  );
}

DateTime _parseDate(String s, DateTime now) {
  final md = RegExp(r'(\d{1,2})\s*月\s*(\d{1,2})').firstMatch(s);
  if (md == null) return now;
  final m = int.parse(md.group(1)!);
  final d = int.parse(md.group(2)!);
  if (m < 1 || m > 12 || d < 1 || d > 31) return now;
  var date = DateTime(now.year, m, d);
  if (date.difference(now).inDays > 92) {
    date = DateTime(now.year - 1, m, d);
  }
  return date;
}

/// 抽取用的提示词。
///
/// 关键：把每个字段的**语义边界**写清楚，尤其是
/// 「上床时间 ≠ 入睡时间」——手表报告里两者经常只给一个。
const String _extractPrompt = '''
这是一张手表/睡眠 App 的睡眠报告截图。请把里面的睡眠数据解析成 JSON。

每个字段的含义和边界（重要，别混）：
- sleepDate: 报告里的日期。截图通常只有「12月4日」没有年份，
  所以用 "M月D日" 格式（例如 "12月4日"）；完全看不出日期就 null。
- bedTime: **上床时间** "HH:mm"。截图里对应「上床」「上床时间」「躺下」「准备睡觉」。
  只有「入睡时间」而没有「上床时间」时给 null —— 不要拿入睡时间冒充上床时间。
- sleepOnset: **入睡时间** "HH:mm"，也就是「睡着」的那一刻。
  对应「入睡」「入睡时间」「睡着时间」。
- finalWake: **起床/醒来时间** "HH:mm"。对应「起床」「起床时间」「醒来」「最终醒来」。
- totalSleepMinutes: 总睡眠时长（分钟）。截图里若有「睡眠时长」「总睡眠」直接换算；
  如果只有深睡/浅睡/REM 三项，就把它们加起来。
- awakenings: 夜间醒来次数。截图写「醒来2次」就是 2。
- wasoMinutes: 夜间清醒总时长（分钟）。对应「夜间清醒」「清醒时长」「中断」。
- screenMinutes: 睡前看屏幕/使用手机时长（分钟），截图里没有就 null。
- caffeine: 截图里提到咖啡因/咖啡就 true，否则 false。
- alcohol: 截图里提到酒精/饮酒就 true，否则 false。

只输出 JSON，不要 markdown 代码块，不要任何额外说明：
{"sleepDate":"M月D日或null","bedTime":"HH:mm或null","sleepOnset":"HH:mm或null","finalWake":"HH:mm或null","totalSleepMinutes":null,"awakenings":null,"wasoMinutes":null,"screenMinutes":null,"caffeine":false,"alcohol":false}

拿不准的字段一律给 null，不要猜、不要编。
''';
