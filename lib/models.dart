// 行为激活（BA）App 的数据模型。
//
// 核心约定：BA 的最小数据单元不是「待办」，而是「活动 + 预期心情 + 实际心情」。
// 愉悦感(pleasure) 与 掌控感(mastery) 必须分开记录，不能合成一个「满意度」——
// BA 要求每天至少一个掌控感活动 + 一个愉悦感活动，合并会丢掉这个配比信号。

import 'dart:convert';

/// 一个大目标。目标下面挂若干子任务（Task）。
///
/// ## 目标怎么结束
///
/// 目标**不一定**要拆成小步骤才能完成 —— AI 拆的步骤只是建议，
/// 你真实的做法往往不是那样。所以目标有三种结束方式：
///   - `done`    完成了（不管有没有拆步骤）
///   - `dropped` 不想做了（**这也是数据**：放弃的原因分布是回顾页最值钱的信号之一）
///   - 什么都不做 = 搁置，目标继续留着
///
/// 「不想做了」和「删除」必须分开：删了就永久没了，违背 BA「不惩罚回避」的原则。
class Goal {
  Goal({
    required this.id,
    required this.title,
    this.why = '',
    DateTime? createdAt,
    this.archived = false,
    this.outcome = '',
    this.outcomeNote = '',
    this.endedAt,
    this.endMastery = 0,
    this.endPleasure = 0,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  String title;

  /// 「为什么想做这件事」—— 回顾时用来判断是否值得继续。
  String why;
  final DateTime createdAt;

  /// 是否已归档（不再出现在目标列表里）。
  ///
  /// 和 [outcome] 一起写：结束目标时两个都设。保留这个字段是为了兼容老存档。
  bool archived;

  /// 结局。空 = 还在进行；`goalOutcomeDone` / `goalOutcomeDropped`。
  String outcome;

  /// 放弃的原因（只在 `dropped` 时有值）。
  String outcomeNote;

  /// 结束时间。
  DateTime? endedAt;

  /// 目标级的掌控感 / 愉悦感 1-5，0 = 未填。
  ///
  /// 这是「整件事做下来」的感觉，和每个小步骤各记一次是**两个层次**，
  /// 所以单独存在 Goal 上，不塞进 ActivityLog（否则行为配比统计会重复计数）。
  int endMastery;
  int endPleasure;

  bool get isDone => outcome == goalOutcomeDone;
  bool get isDropped => outcome == goalOutcomeDropped;

  /// 已经结束了（完成或放弃）。老存档里可能只有 `archived` 没有 `outcome`，
  /// 所以两个都算。
  bool get isEnded => archived || outcome.isNotEmpty;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'why': why,
        'createdAt': createdAt.toIso8601String(),
        'archived': archived,
        'outcome': outcome,
        'outcomeNote': outcomeNote,
        'endedAt': endedAt?.toIso8601String(),
        'endMastery': endMastery,
        'endPleasure': endPleasure,
      };

  static Goal fromJson(Map<String, dynamic> j) => Goal(
        id: j['id'] as String,
        title: j['title'] as String? ?? '',
        why: j['why'] as String? ?? '',
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
        archived: j['archived'] as bool? ?? false,
        outcome: j['outcome'] as String? ?? '',
        outcomeNote: j['outcomeNote'] as String? ?? '',
        endedAt: DateTime.tryParse(j['endedAt'] as String? ?? ''),
        endMastery: j['endMastery'] as int? ?? 0,
        endPleasure: j['endPleasure'] as int? ?? 0,
      );
}

/// 目标结局：完成了。
const String goalOutcomeDone = 'done';

/// 目标结局：不想做了。
const String goalOutcomeDropped = 'dropped';

/// 放弃目标时可选的原因。
///
/// 「目标变了」和「太难了」性质完全不同：前者说明该换目标了，
/// 后者说明目标定得太大 —— 拆解才有意义。混在一起就没法给建议。
const List<String> goalDropReasons = [
  '目标变了',
  '太难了',
  '不想面对',
  '没时间',
  '做到一半就够了',
  '别的',
];

/// 任务状态。
///
/// ⚠️ `skipped` 和 `cancelled` 是两回事，不能混：
///   - `skipped`   今天没做（BA 里这是「回避」，只记一笔、不评分、不惩罚）
///   - `cancelled` 这条步骤作废了（计划变了，不是回避）
/// 混在一起会让「回避」这个 BA 最关键的信号失真。
enum TaskStatus { todo, done, skipped, cancelled }

/// 一个可执行的动作。可能是 AI 从大目标拆出来的，也可能是随手记的。
class Task {
  Task({
    required this.id,
    this.goalId,
    required this.title,
    this.estMinutes = 15,
    this.scheduledAt,
    this.status = TaskStatus.todo,
    this.order = 0,
    this.note = '',
    this.predMastery = 0,
    this.predPleasure = 0,
  });

  final String id;
  String? goalId;
  String title;

  /// 预计耗时（分钟）。
  int estMinutes;

  /// 计划到哪天做。null = 未排期（仍可在今日页手动执行）。
  DateTime? scheduledAt;
  TaskStatus status;

  /// 在目标内的排序。
  int order;

  /// 拆解时 AI 给的「为什么这一步足够小」等备注。
  String note;

  /// **做之前**记的预期掌控感 / 预期愉悦感 1-5，0 = 没记。
  ///
  /// 预期只存在这一个地方：完成时由 `AppStore.completeTask` **快照**进
  /// `ActivityLog.pred*`，完成弹窗里不再补填。
  ///
  /// 为什么不能「做完再补」：做完再填的是「我记得我以为怎样」，那是重构记忆，
  /// 不是预期。而预期与实际的差值是这个 App 唯一能反映「认知在改变」的信号，
  /// 它不能建立在一个数据质量最差的字段上。
  int predMastery;
  int predPleasure;

  /// 记过预期（哪怕只记了一个维度）。
  bool get hasPrediction => predMastery > 0 || predPleasure > 0;

  bool get isDone => status == TaskStatus.done;
  bool get isCancelled => status == TaskStatus.cancelled;

  /// 还没做（不含作废的）。今日页和未排期列表用这个，而不是直接比 `todo`，
  /// 免得以后加状态时漏改。
  bool get isOpen => status == TaskStatus.todo;

  Map<String, dynamic> toJson() => {
        'id': id,
        'goalId': goalId,
        'title': title,
        'estMinutes': estMinutes,
        'scheduledAt': scheduledAt?.toIso8601String(),
        'status': status.name,
        'order': order,
        'note': note,
        'predMastery': predMastery,
        'predPleasure': predPleasure,
      };

  static Task fromJson(Map<String, dynamic> j) => Task(
        id: j['id'] as String,
        goalId: j['goalId'] as String?,
        title: j['title'] as String? ?? '',
        estMinutes: j['estMinutes'] as int? ?? 15,
        scheduledAt: DateTime.tryParse(j['scheduledAt'] as String? ?? ''),
        status: TaskStatus.values.firstWhere(
          (e) => e.name == j['status'],
          orElse: () => TaskStatus.todo,
        ),
        order: j['order'] as int? ?? 0,
        note: j['note'] as String? ?? '',
        // 老存档（v19 及以前）没有这两个字段 → 0 = 没记预期，行为不变。
        predMastery: j['predMastery'] as int? ?? 0,
        predPleasure: j['predPleasure'] as int? ?? 0,
      );
}

/// 一次已完成（或跳过）的行为记录。
///
/// 同时记「做之前的预期」和「做之后的实际」：
/// 差值是这个 App 唯一能反映「认知在改变」的信号，也是回顾页洞察的来源。
class ActivityLog {
  ActivityLog({
    required this.id,
    this.taskId,
    this.goalId,
    required this.title,
    this.predPleasure = 0,
    this.actPleasure = 0,
    this.predMastery = 0,
    this.actMastery = 0,
    this.moodBefore = 0,
    this.moodAfter = 0,
    this.minutes = 0,
    DateTime? doneAt,
    this.skipped = false,
  }) : doneAt = doneAt ?? DateTime.now();

  final String id;
  String? taskId;
  String? goalId;
  String title;

  /// 预期愉悦感 1-5，0 = 未填。
  int predPleasure;

  /// 实际愉悦感 1-5。
  int actPleasure;

  /// 预期掌控感 1-5，0 = 未填。
  int predMastery;

  /// 实际掌控感 1-5。
  int actMastery;

  /// 行为前后的心情 1-5，0 = 未填。
  int moodBefore;
  int moodAfter;

  /// 实际耗时（分钟）。
  int minutes;
  final DateTime doneAt;

  /// 跳过的行为不评分，只记一笔（不惩罚「今天没做」这件事）。
  bool skipped;

  /// 预期偏差：实际 - 预期。为正说明结果比预期好。
  int get pleasureGap => actPleasure - predPleasure;
  int get masteryGap => actMastery - predMastery;

  /// 这条是「直接完成目标」产生的目标级记录（没经过任何小步骤）。
  ///
  /// 不变式：一条日志要么属于某个任务（`taskId != null`），
  /// 要么直接属于某个目标（`taskId == null && goalId != null`），不会两者都占。
  /// 用推导而不是新字段 —— 没有多余状态可以写歪。
  bool get isGoalLevel => taskId == null && goalId != null;

  Map<String, dynamic> toJson() => {
        'id': id,
        'taskId': taskId,
        'goalId': goalId,
        'title': title,
        'predPleasure': predPleasure,
        'actPleasure': actPleasure,
        'predMastery': predMastery,
        'actMastery': actMastery,
        'moodBefore': moodBefore,
        'moodAfter': moodAfter,
        'minutes': minutes,
        'doneAt': doneAt.toIso8601String(),
        'skipped': skipped,
      };

  static ActivityLog fromJson(Map<String, dynamic> j) => ActivityLog(
        id: j['id'] as String,
        taskId: j['taskId'] as String?,
        goalId: j['goalId'] as String?,
        title: j['title'] as String? ?? '',
        predPleasure: j['predPleasure'] as int? ?? 0,
        actPleasure: j['actPleasure'] as int? ?? 0,
        predMastery: j['predMastery'] as int? ?? 0,
        actMastery: j['actMastery'] as int? ?? 0,
        moodBefore: j['moodBefore'] as int? ?? 0,
        moodAfter: j['moodAfter'] as int? ?? 0,
        minutes: j['minutes'] as int? ?? 0,
        doneAt: DateTime.tryParse(j['doneAt'] as String? ?? ''),
        skipped: j['skipped'] as bool? ?? false,
      );
}

/// 跨零点的时间差（分钟）。to 比 from 早说明跨过了午夜。
int minutesApart(DateTime from, DateTime to) {
  var m = to.difference(from).inMinutes;
  if (m < 0) m += 24 * 60;
  return m;
}

/// 一晚的睡眠日记（CBT-I 用）。
///
/// CBT-I 的判断全靠这几个数：
///   - TIB 卧床时间 = 从上床到最终醒来
///   - SOL 入睡潜伏期 = 从关灯到真正睡着
///   - TST 总睡眠时间 = TIB - SOL - 夜间清醒时长
///   - SE  睡眠效率 = TST / TIB
///
/// 睡眠效率是 CBT-I 调睡眠窗口的唯一依据，所以必须自己算，不能让用户填。
class SleepEntry {
  SleepEntry({
    required this.id,
    DateTime? date,
    DateTime? bedTime,
    this.lightsOut,
    this.sleepOnset,
    DateTime? finalWake,
    this.awakenings = 0,
    this.wasoMinutes = 0,
    this.screenMinutes = 0,
    this.caffeine = false,
    this.alcohol = false,
    this.napMinutes = 0,
    this.sleepiness = 0,
    this.preSleepAnxiety = 0,
    this.note = '',
    DateTime? createdAt,
  })  : date = date ?? DateTime.now(),
        bedTime = bedTime ?? DateTime.now(),
        finalWake = finalWake ?? DateTime.now(),
        createdAt = createdAt ?? DateTime.now();

  final String id;

  /// 这一晚归属的日期（按起床那天算）。
  DateTime date;

  /// 记录创建时间。同一天可能有多条，用它区分「先记的那条」和「后记的那条」。
  final DateTime createdAt;

  /// 上床时间。
  DateTime bedTime;

  /// 关灯时间。没填就按上床时间算。
  DateTime? lightsOut;

  /// 真正睡着的时间。没填就算不出潜伏期。
  DateTime? sleepOnset;

  /// 最终醒来时间。
  DateTime finalWake;

  /// 夜间醒来的次数。
  int awakenings;

  /// 夜间清醒的总时长（分钟）。
  int wasoMinutes;

  /// 睡前看屏幕的时长（分钟）。
  int screenMinutes;

  bool caffeine;
  bool alcohol;

  /// 白天午睡时长（分钟）。
  int napMinutes;

  /// 白天困倦程度 0-5。
  int sleepiness;

  /// 入睡前焦虑程度 0-5。
  int preSleepAnxiety;

  String note;

  /// 卧床时间（分钟）。
  int get timeInBedMinutes => minutesApart(bedTime, finalWake);

  /// 关灯时间（不可能早于上床时间——这是不变式）。
  ///
  /// 存进来的数据可能是脏的（比如导入时只更新了上床时间、没更新关灯时间），
  /// 所以算潜伏期之前先兜一层，不然会出现「关灯比上床还早」的荒唐数。
  DateTime? get effectiveLightsOut {
    final lo = lightsOut;
    if (lo == null) return null;
    return lo.isBefore(bedTime) ? bedTime : lo;
  }

  /// 入睡潜伏期（分钟）。没填入睡时间就是 null。
  int? get sleepOnsetMinutes {
    if (sleepOnset == null) return null;
    return minutesApart(effectiveLightsOut ?? bedTime, sleepOnset!);
  }

  /// 总睡眠时间（分钟）。
  int get totalSleepMinutes {
    final tib = timeInBedMinutes;
    final sol = sleepOnsetMinutes ?? 0;
    final v = tib - sol - wasoMinutes;
    return v < 0 ? 0 : v;
  }

  /// 睡眠效率（0-100）。
  double get sleepEfficiency {
    final tib = timeInBedMinutes;
    if (tib <= 0) return 0;
    return totalSleepMinutes / tib * 100;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'date': date.toIso8601String(),
        'createdAt': createdAt.toIso8601String(),
        'bedTime': bedTime.toIso8601String(),
        'lightsOut': lightsOut?.toIso8601String(),
        'sleepOnset': sleepOnset?.toIso8601String(),
        'finalWake': finalWake.toIso8601String(),
        'awakenings': awakenings,
        'wasoMinutes': wasoMinutes,
        'screenMinutes': screenMinutes,
        'caffeine': caffeine,
        'alcohol': alcohol,
        'napMinutes': napMinutes,
        'sleepiness': sleepiness,
        'preSleepAnxiety': preSleepAnxiety,
        'note': note,
      };

  static SleepEntry fromJson(Map<String, dynamic> j) => SleepEntry(
        id: j['id'] as String,
        date: DateTime.tryParse(j['date'] as String? ?? ''),
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
        bedTime: DateTime.tryParse(j['bedTime'] as String? ?? ''),
        lightsOut: DateTime.tryParse(j['lightsOut'] as String? ?? ''),
        sleepOnset: DateTime.tryParse(j['sleepOnset'] as String? ?? ''),
        finalWake: DateTime.tryParse(j['finalWake'] as String? ?? ''),
        awakenings: j['awakenings'] as int? ?? 0,
        wasoMinutes: j['wasoMinutes'] as int? ?? 0,
        screenMinutes: j['screenMinutes'] as int? ?? 0,
        caffeine: j['caffeine'] as bool? ?? false,
        alcohol: j['alcohol'] as bool? ?? false,
        napMinutes: j['napMinutes'] as int? ?? 0,
        sleepiness: j['sleepiness'] as int? ?? 0,
        preSleepAnxiety: j['preSleepAnxiety'] as int? ?? 0,
        note: j['note'] as String? ?? '',
      );
}

/// 一轮对话里的消息。
class ChatMessage {
  ChatMessage({
    required this.id,
    required this.sessionId,
    required this.role,
    required this.content,
    DateTime? createdAt,
    this.model = '',
    this.failed = false,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;
  final String sessionId;

  /// 'user' / 'assistant'。
  final String role;

  /// 正文。流式回复时会边收边改，所以不是 final。
  String content;
  final DateTime createdAt;

  /// 这条是哪个模型回的（助手消息用；用户消息留空）。
  final String model;

  /// 请求失败时保留半截内容，标成失败，方便用户看到并重试。
  bool failed;

  bool get isUser => role == 'user';

  Map<String, dynamic> toJson() => {
        'id': id,
        'sessionId': sessionId,
        'role': role,
        'content': content,
        'createdAt': createdAt.toIso8601String(),
        'model': model,
        'failed': failed,
      };

  static ChatMessage fromJson(Map<String, dynamic> j) => ChatMessage(
        id: j['id'] as String,
        sessionId: j['sessionId'] as String? ?? '',
        role: j['role'] as String? ?? 'user',
        content: j['content'] as String? ?? '',
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
        model: j['model'] as String? ?? '',
        failed: j['failed'] as bool? ?? false,
      );
}

/// 一个聊天会话。
class ChatSession {
  ChatSession({
    required this.id,
    this.title = '新对话',
    this.model = '',
    this.thinkingLevel = '',
    DateTime? createdAt,
    DateTime? updatedAt,
  })  : createdAt = createdAt ?? DateTime.now(),
        updatedAt = updatedAt ?? DateTime.now();

  final String id;
  String title;

  /// 这个会话用的模型。空 = 跟随默认厂商配置里的模型。
  String model;

  /// 这个会话用的思考等级（`ThinkingLevel.wireValue`）。空 = 跟随默认厂商配置。
  String thinkingLevel;

  final DateTime createdAt;
  DateTime updatedAt;

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'model': model,
        'thinkingLevel': thinkingLevel,
        'createdAt': createdAt.toIso8601String(),
        'updatedAt': updatedAt.toIso8601String(),
      };

  static ChatSession fromJson(Map<String, dynamic> j) => ChatSession(
        id: j['id'] as String,
        title: j['title'] as String? ?? '新对话',
        model: j['model'] as String? ?? '',
        thinkingLevel: j['thinkingLevel'] as String? ?? '',
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
        updatedAt: DateTime.tryParse(j['updatedAt'] as String? ?? ''),
      );
}

/// 一条长期记忆：AI 从对话里抽出来、或者你手动加的事实。
class MemoryEntry {
  MemoryEntry({
    required this.id,
    required this.content,
    this.source = 'auto',
    this.category = '',
    DateTime? createdAt,
    DateTime? lastUsedAt,
    this.useCount = 0,
  }) : createdAt = createdAt ?? DateTime.now();

  final String id;

  /// 记忆正文，一句话。
  String content;

  /// 'auto' = AI 自动抽取的；'manual' = 你手动加的。
  String source;

  /// 分类标签，例如「作息」「工作」「偏好」。
  String category;

  final DateTime createdAt;
  DateTime? lastUsedAt;

  /// 被注入进 prompt 的次数。
  int useCount;

  Map<String, dynamic> toJson() => {
        'id': id,
        'content': content,
        'source': source,
        'category': category,
        'createdAt': createdAt.toIso8601String(),
        'lastUsedAt': lastUsedAt?.toIso8601String(),
        'useCount': useCount,
      };

  static MemoryEntry fromJson(Map<String, dynamic> j) => MemoryEntry(
        id: j['id'] as String,
        content: j['content'] as String? ?? '',
        source: j['source'] as String? ?? 'auto',
        category: j['category'] as String? ?? '',
        createdAt: DateTime.tryParse(j['createdAt'] as String? ?? ''),
        lastUsedAt: DateTime.tryParse(j['lastUsedAt'] as String? ?? ''),
        useCount: j['useCount'] as int? ?? 0,
      );
}

/// 思考等级（推理强度）。
///
/// 设计参照 DSH（DeepSeek Harness）的做法：
///   - 等级是**规范值**，真正发给厂商的字符串可能不一样，所以中间留了一层映射。
///   - 「默认」= **不发送** `reasoning_effort`，让厂商自己决定。
///     这和「明确关闭思考」是两回事 —— DSH 那边也是分开的两个概念。
///
/// MiniMax 实测（2026-12，真实 API）：
///   接受 minimal / low / medium / high / xhigh / max
///   **明确拒绝** none 和 off（报错 "requires adaptive thinking"）
///   所以 MiniMax 上「关闭思考」是做不到的，「默认」就是最接近的档。
enum ThinkingLevel {
  /// 不发送这个参数，交给厂商自己决定。
  auto('默认', ''),

  /// 思考得最少。实测可用，但官方允许清单里没列它。
  minimal('最小', 'minimal'),

  /// 日常用这个。M4 实测 13.8 秒。
  low('低（快）', 'low'),

  medium('中', 'medium'),

  /// 适合需要仔细权衡的活。M4 实测 29.6 秒。
  high('高（慢）', 'high'),

  xhigh('极高（很慢）', 'xhigh'),

  max('最大（最慢）', 'max');

  const ThinkingLevel(this.label, this.wireValue);

  /// 界面上显示的名字。
  final String label;

  /// 实际发给 API 的值；空 = 不发送这个字段。
  final String wireValue;

  /// 会不会真的把这个参数发出去。
  bool get sendsParameter => wireValue.isNotEmpty;

  /// 粗略的耗时预期，写在提示里。
  String get hint {
    switch (this) {
      case ThinkingLevel.auto:
        return '不指定，由模型自己决定';
      case ThinkingLevel.minimal:
        return '思考得最少，最快';
      case ThinkingLevel.low:
        return '快。实测 M4 约 14 秒';
      case ThinkingLevel.medium:
        return '中等。M4 约 30 秒';
      case ThinkingLevel.high:
        return '想得久。M4 约 65 秒，容易超时';
      case ThinkingLevel.xhigh:
      case ThinkingLevel.max:
        return '很慢，只在真需要时用';
    }
  }

  /// 从存下来的字符串还原。
  static ThinkingLevel fromWire(String? v) {
    if (v == null || v.isEmpty) return ThinkingLevel.auto;
    for (final e in ThinkingLevel.values) {
      if (e.wireValue == v) return e;
    }
    return ThinkingLevel.auto;
  }
}

/// LLM 厂商配置。baseUrl / model 全部可改，因此任何 OpenAI 兼容服务都能接。
class LlmProfile {
  LlmProfile({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.model,
    this.apiKey = '',
    this.groupId = '',
    this.isDefault = false,
    this.reasoningEffort = '',
  });

  final String id;
  String name;

  /// 例如 https://api.minimax.cn/v1
  String baseUrl;

  /// 例如 MiniMax-M3.1-Flash
  String model;
  String apiKey;

  /// MiniMax 部分接口需要 GroupId，作为 query 参数附加。
  String groupId;
  bool isDefault;

  /// 推理强度：'low' / 'medium' / 'high'，空 = 不发送这个参数。
  ///
  /// 只对认这个参数的厂商有意义（MiniMax M 系列）。填 'low' 能大幅减少思考 token：
  /// 实测同一个请求，high 是 28 秒 / 3654 token，low 只要 4.5 秒 / 169 token，
  /// 而且不容易因为「推理没结束就被 max_tokens 截断」而失败。
  String reasoningEffort;

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'baseUrl': baseUrl,
        'model': model,
        'apiKey': apiKey,
        'groupId': groupId,
        'isDefault': isDefault,
        'reasoningEffort': reasoningEffort,
      };

  static LlmProfile fromJson(Map<String, dynamic> j) => LlmProfile(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        baseUrl: j['baseUrl'] as String? ?? '',
        model: j['model'] as String? ?? '',
        apiKey: j['apiKey'] as String? ?? '',
        groupId: j['groupId'] as String? ?? '',
        isDefault: j['isDefault'] as bool? ?? false,
        reasoningEffort: j['reasoningEffort'] as String? ?? '',
      );
}

/// 内置的厂商预设，用户可在设置页改 BaseUrl / 模型 / Key。
///
/// BaseUrl 都按各家**实际可用**的地址填（2026-12 用真 Key 实测过）：
///   - MiniMax 中国区：api.minimax.cn / api.minimaxi.com / api.minimax.chat 三个都通；
///     国际站 api.minimax.io **不认中国区 Key**（401），所以别用。
///   - 全部用 OpenAI 兼容的 /chat/completions，所以任何兼容服务都能接。
List<LlmProfile> defaultProfiles() => [
      LlmProfile(
        id: 'minimax',
        name: 'MiniMax',
        baseUrl: 'https://api.minimax.cn/v1',
        model: 'MiniMax-M4',
        reasoningEffort: 'low',
        isDefault: true,
      ),
      LlmProfile(
        id: 'minimaxi',
        name: 'MiniMax（备用域名 minimaxi.com）',
        baseUrl: 'https://api.minimaxi.com/v1',
        model: 'MiniMax-M4',
        reasoningEffort: 'low',
      ),
      LlmProfile(
        id: 'minimax-chat',
        name: 'MiniMax（备用域名 minimax.chat）',
        baseUrl: 'https://api.minimax.chat/v1',
        model: 'MiniMax-M4',
        reasoningEffort: 'low',
      ),
      LlmProfile(
        id: 'deepseek',
        name: 'DeepSeek',
        baseUrl: 'https://api.deepseek.com/v1',
        model: 'deepseek-chat',
      ),
      LlmProfile(
        id: 'openai',
        name: 'OpenAI',
        baseUrl: 'https://api.openai.com/v1',
        model: 'gpt-4o-mini',
      ),
      LlmProfile(
        id: 'zhipu',
        name: '智谱 GLM',
        baseUrl: 'https://open.bigmodel.cn/api/paas/v4',
        model: 'glm-4-flash',
      ),
      LlmProfile(
        id: 'dashscope',
        name: '阿里百炼（通义千问）',
        baseUrl: 'https://dashscope.aliyuncs.com/compatible-mode/v1',
        model: 'qwen-plus',
      ),
      LlmProfile(
        id: 'siliconflow',
        name: '硅基流动',
        baseUrl: 'https://api.siliconflow.cn/v1',
        model: 'Qwen/Qwen3-8B',
      ),
      LlmProfile(
        id: 'custom',
        name: '自定义 / 本地代理',
        // 10.0.2.2 是 Android 模拟器里指向宿主机的别名
        baseUrl: 'http://10.0.2.2:3400/v1',
        model: 'local-model',
      ),
    ];

/// MiniMax 的三个可用域名，按「优先尝试」的顺序排（2026-12 实测都通）。
///
/// 对用户来说它们是**同一个厂商**：设置页只显示一项「MiniMax」，
/// 真正发请求时按 cn → minimaxi → chat 的顺序自动重试，
/// 免得用户自己挑一个域名、挑错了还不知道。
const List<String> kMiniMaxBaseUrls = [
  'https://api.minimax.cn/v1',
  'https://api.minimaxi.com/v1',
  'https://api.minimax.chat/v1',
];

/// 内置的 MiniMax 预设 id（三个域名各一条）。
const List<String> kMiniMaxProfileIds = ['minimax', 'minimaxi', 'minimax-chat'];

/// 这个 BaseUrl 是不是 MiniMax 的三个域名之一。
bool isMiniMaxBaseUrl(String baseUrl) {
  final host = Uri.tryParse(baseUrl.trim())?.host ?? '';
  return const {'api.minimax.cn', 'api.minimaxi.com', 'api.minimax.chat'}
      .contains(host);
}

/// 这条配置是不是 MiniMax（按 id 或按域名都认）。
bool isMiniMaxProfile(LlmProfile p) =>
    kMiniMaxProfileIds.contains(p.id) || isMiniMaxBaseUrl(p.baseUrl);

/// 同一个请求可以尝试的 BaseUrl 列表。
///
/// MiniMax：从这条配置自己的域名开始，失败后按 cn → minimaxi → chat 换域名重试。
/// 别的厂商只有它自己一个（用户填什么就是什么，不替他猜）。
List<String> miniMaxCandidates(String baseUrl) {
  final trimmed = baseUrl.trim();
  if (!isMiniMaxBaseUrl(trimmed)) return [trimmed];
  final host = Uri.parse(trimmed).host;
  final start = kMiniMaxBaseUrls.indexWhere((u) => Uri.parse(u).host == host);
  if (start < 0) return [trimmed, ...kMiniMaxBaseUrls];
  return [
    for (var i = 0; i < kMiniMaxBaseUrls.length; i++)
      kMiniMaxBaseUrls[(start + i) % kMiniMaxBaseUrls.length],
  ];
}

/// 高级功能开关。**默认全关。**
///
/// 为什么默认全关：极简的全部意义就是减少开关，而「模式」本身就是一种开关。
/// 所以不做「极简模式」—— 高级功能保留全部代码，只是默认藏起来，
/// 需要的人去「设置 → 高级功能」里逐个打开。
enum AppFeature {
  chat('AI 聊天', 'chat', '今天页右上角出现聊天入口'),
  memory('长期记忆', 'memory', '聊天时自动记住你的作息和偏好'),
  insights('AI 洞察', 'insights', '回顾页里让 AI 读一遍记录');

  const AppFeature(this.label, this.key, this.hint);

  /// 界面上显示的名字。
  final String label;

  /// 存进 JSON 的键。
  final String key;

  /// 一句话说明打开后会发生什么。
  final String hint;
}

class FeatureFlags {
  const FeatureFlags({
    this.chat = false,
    this.memory = false,
    this.insights = false,
  });

  final bool chat;
  final bool memory;
  final bool insights;

  bool isOn(AppFeature f) => switch (f) {
        AppFeature.chat => chat,
        AppFeature.memory => memory,
        AppFeature.insights => insights,
      };

  FeatureFlags withFeature(AppFeature f, bool on) => FeatureFlags(
        chat: f == AppFeature.chat ? on : chat,
        memory: f == AppFeature.memory ? on : memory,
        insights: f == AppFeature.insights ? on : insights,
      );

  Map<String, dynamic> toJson() => {
        'chat': chat,
        'memory': memory,
        'insights': insights,
      };

  /// 读存档。老存档（v19 及以前）没有 `features` 这个键 → 全关。
  ///
  /// 只有 `== true` 才算开：存了 `null` / 字符串 / 数字都不认，
  /// 免得一个脏字段把某个功能悄悄打开。
  static FeatureFlags fromJson(Object? raw) {
    if (raw is! Map) return const FeatureFlags();
    bool on(String k) => raw[k] == true;
    return FeatureFlags(
      chat: on('chat'),
      memory: on('memory'),
      insights: on('insights'),
    );
  }
}

/// 整个 App 的持久化数据。
class AppData {
  AppData({
    List<Goal>? goals,
    List<Task>? tasks,
    List<ActivityLog>? logs,
    List<LlmProfile>? profiles,
    List<SleepEntry>? sleepEntries,
    List<ChatSession>? chatSessions,
    List<ChatMessage>? chatMessages,
    List<MemoryEntry>? memories,
    FeatureFlags? features,
  })  : goals = goals ?? <Goal>[],
        tasks = tasks ?? <Task>[],
        logs = logs ?? <ActivityLog>[],
        profiles = profiles ?? <LlmProfile>[],
        sleepEntries = sleepEntries ?? <SleepEntry>[],
        chatSessions = chatSessions ?? <ChatSession>[],
        chatMessages = chatMessages ?? <ChatMessage>[],
        memories = memories ?? <MemoryEntry>[],
        features = features ?? const FeatureFlags();

  final List<Goal> goals;
  final List<Task> tasks;
  final List<ActivityLog> logs;
  final List<LlmProfile> profiles;

  /// CBT-I 睡眠日记。
  final List<SleepEntry> sleepEntries;

  /// AI 聊天。
  final List<ChatSession> chatSessions;
  final List<ChatMessage> chatMessages;

  /// AI 聊天用的长期记忆。
  final List<MemoryEntry> memories;

  /// 高级功能开关（默认全关）。是可变字段。
  FeatureFlags features;

  Map<String, dynamic> toJson() => {
        'version': 1,
        'goals': goals.map((e) => e.toJson()).toList(),
        'tasks': tasks.map((e) => e.toJson()).toList(),
        'logs': logs.map((e) => e.toJson()).toList(),
        'profiles': profiles.map((e) => e.toJson()).toList(),
        'sleepEntries': sleepEntries.map((e) => e.toJson()).toList(),
        'chatSessions': chatSessions.map((e) => e.toJson()).toList(),
        'chatMessages': chatMessages.map((e) => e.toJson()).toList(),
        'memories': memories.map((e) => e.toJson()).toList(),
        'features': features.toJson(),
      };

  static AppData fromJson(Map<String, dynamic> j) {
    List<T> parse<T>(String key, T Function(Map<String, dynamic>) f) {
      final raw = j[key];
      if (raw is! List) return <T>[];
      return raw
          .whereType<Map<String, dynamic>>()
          .map(f)
          .toList();
    }

    return AppData(
      goals: parse('goals', Goal.fromJson),
      tasks: parse('tasks', Task.fromJson),
      logs: parse('logs', ActivityLog.fromJson),
      profiles: parse('profiles', LlmProfile.fromJson),
      sleepEntries: parse('sleepEntries', SleepEntry.fromJson),
      chatSessions: parse('chatSessions', ChatSession.fromJson),
      chatMessages: parse('chatMessages', ChatMessage.fromJson),
      memories: parse('memories', MemoryEntry.fromJson),
      features: FeatureFlags.fromJson(j['features']),
    );
  }

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());
}
