// 本地持久化 + 全局状态。
//
// 自用版本刻意不做账号/后端/云同步：数据只在本机，导出一个 JSON 文件即可带走。
// 存储用 path_provider 拿到应用文档目录，写单个 JSON 文件（原子写：先写 .tmp 再替换）。

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import 'models.dart';

/// 把 AppStore 注入 widget 树，页面用 StoreScope.of(context) 拿到。
class StoreScope extends InheritedNotifier<AppStore> {
  const StoreScope({super.key, required AppStore store, required super.child})
      : super(notifier: store);

  static AppStore of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<StoreScope>()!.notifier!;
}

class AppStore extends ChangeNotifier {
  AppStore._(this._dataFile, this._data);

  final File? _dataFile;
  AppData _data;
  Timer? _saveTimer;
  /// 数据文件的完整路径（设置页展示，便于用户备份）。
  String? get dataFilePath => _dataFile?.path;

  List<Goal> get goals => _data.goals;
  List<Task> get tasks => _data.tasks;
  List<ActivityLog> get logs => _data.logs;
  List<LlmProfile> get profiles => _data.profiles;

  /// CBT-I 睡眠日记（按日期倒序）。
  List<SleepEntry> get sleepEntries => _data.sleepEntries
    ..sort((a, b) => b.date.compareTo(a.date));

  List<ChatSession> get chatSessions => _data.chatSessions
    ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  List<ChatMessage> get chatMessages => _data.chatMessages;

  List<MemoryEntry> get memories => _data.memories
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  /// 高级功能开关（默认全关，见 [FeatureFlags]）。
  FeatureFlags get features => _data.features;

  /// 打开 / 关掉一个高级功能。关掉只是把入口藏起来，数据和代码都留着。
  void setFeature(AppFeature f, bool on) {
    _data.features = _data.features.withFeature(f, on);
    _touch();
  }

  /// 默认厂商配置。
  LlmProfile get defaultProfile => _data.profiles.firstWhere(
        (p) => p.isDefault,
        orElse: () => _data.profiles.isEmpty
            ? LlmProfile(
                id: 'minimax',
                name: 'MiniMax',
                baseUrl: 'https://api.minimax.chat/v1',
                model: 'MiniMax-M3.1-Flash',
              )
            : _data.profiles.first,
      );

  /// 设置页那个唯一的「MiniMax」对应的配置。
  ///
  /// 默认厂商就是 MiniMax 时用它；否则用内置的 cn 那条
  /// （用户没改过它，所以能安全地当入口）。
  LlmProfile get miniMaxProfile {
    final def = defaultProfile;
    if (isMiniMaxProfile(def)) return def;
    return _data.profiles.firstWhere(
      (p) => p.id == 'minimax',
      orElse: () => defaultProfiles().firstWhere((p) => p.id == 'minimax'),
    );
  }

  /// 切到 MiniMax：默认指向 cn 域名那条，失败后由 LlmClient 自动换域名重试。
  ///
  /// 三个域名是**同一个厂商**，所以 Key / GroupId / 模型 / 推理强度只该有一份：
  /// 用户在别的域名上填过的，自动带到 cn 这条来，不用重填。
  void useMiniMax() {
    var cn = _data.profiles.where((p) => p.id == 'minimax').firstOrNull;
    if (cn == null) {
      cn = defaultProfiles().firstWhere((p) => p.id == 'minimax');
      _data.profiles.insert(0, cn);
    }
    final cur = defaultProfile;
    if (cur.id != cn.id && isMiniMaxProfile(cur)) {
      if (cn.apiKey.trim().isEmpty) cn.apiKey = cur.apiKey;
      if (cn.groupId.trim().isEmpty) cn.groupId = cur.groupId;
      if (cn.model.trim().isEmpty) cn.model = cur.model;
      if (cn.reasoningEffort.isEmpty) cn.reasoningEffort = cur.reasoningEffort;
    }
    for (final p in _data.profiles) {
      p.isDefault = p.id == cn.id;
    }
    _touch();
  }

  static Future<AppStore> load() async {
    File? file;
    AppData data;
    try {
      // 加超时兜底：万一平台通道不响应，不要把 App 卡死在这里。
      final dir = await getApplicationDocumentsDirectory()
          .timeout(const Duration(seconds: 10));
      file = File('${dir.path}/ba_data.json');
      if (file.existsSync()) {
        data = AppData.fromJson(
          jsonDecode(await file.readAsString()) as Map<String, dynamic>,
        );
      } else {
        data = AppData();
      }
    } catch (e) {
      debugPrint('读取数据失败，使用空数据: $e');
      file = null;
      data = AppData();
    }

    migrateDefaults(data);
    return AppStore._(file, data);
  }

  /// 读进存档之后补齐默认值（厂商预设）。
  ///
  /// **就地改，不重建 AppData。** 以前这里是整个重建 AppData，只抄了三个列表，
  /// 睡眠日记 / 聊天 / 记忆 / 功能开关全被悄悄丢掉。
  /// 数据丢了用户不会知道，只会发现「睡眠记录没了」。
  static void migrateDefaults(AppData data) {
    if (data.profiles.isEmpty) {
      data.profiles.addAll(defaultProfiles());
    } else {
      migrateProfiles(data.profiles);
    }
  }

  /// 一次性迁移：把内置 MiniMax 预设升级到 MiniMax-M4 + 推理强度 low。
  ///
  /// 为什么要迁移而不是只改默认值：
  ///   - 老存档里存的就是旧默认模型，改默认值对老用户不生效。
  ///   - MiniMax-M4 不带 reasoning_effort=low 要 65 秒，逼近 90 秒超时；
  ///     带 low 只要 13.8 秒（实测）。所以推理强度也一起补上。
  ///
  /// 只动内置的 'minimax' 预设，而且只在模型还是旧默认值 / 空的时候动——
  /// 用户自己挑过的模型不会被覆盖。
  static void migrateProfiles(List<LlmProfile> profiles) {
    const oldDefaultModel = 'MiniMax-M3.1-Flash';
    for (final p in profiles) {
      if (p.id != 'minimax') continue;
      if (p.model.isEmpty || p.model == oldDefaultModel) {
        p.model = 'MiniMax-M4';
      }
      if (p.reasoningEffort.isEmpty) {
        p.reasoningEffort = 'low';
      }
    }
  }

  /// 纯内存版，不落盘。
  ///
  /// 测试里必须用这个：path_provider 在 flutter_tester 下没有平台实现，
  /// 平台通道的回复永远不会回来，await 会永久挂起。
  factory AppStore.inMemory() => AppStore._(
        null,
        AppData(
          profiles: defaultProfiles(),
        ),
      );

  /// 生成一个本机唯一的 id。
  ///
  /// ⚠️ 不能只用 `DateTime.now().microsecondsSinceEpoch`：两个对象在**同一微秒**
  /// 创建就会撞 id。测试里连着 `addGoal('A')`、`addGoal('B')` 就撞了，
  /// 撞了之后 `removeGoal(a.id)` 会把 b 的记录一起删掉，`firstWhere` 也会找错。
  /// 追加一个进程内自增序号兜住同一微秒的情况。
  static int _idSeq = 0;

  static String newId(String prefix) =>
      '$prefix${DateTime.now().microsecondsSinceEpoch}_${_idSeq++}';

  // ---------- 变更（每次变更后自动落盘，300ms 防抖） ----------

  void _touch() {
    notifyListeners();
    // 没有落盘文件时（内存模式）不需要安排保存，
    // 也避免在 widget 测试里留下未清掉的 Timer。
    if (_dataFile == null) return;
    _saveTimer?.cancel();
    _saveTimer = Timer(const Duration(milliseconds: 300), save);
  }

  Future<void> save() async {
    final f = _dataFile;
    if (f == null) return;
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(_data.encode(), flush: true);
      await tmp.rename(f.path);
    } catch (e) {
      debugPrint('保存失败: $e');
    }
  }

  /// 立刻把待写入的内容落盘（App 退到后台 / 被杀之前调用）。
  Future<void> flush() async {
    _saveTimer?.cancel();
    _saveTimer = null;
    await save();
  }

  // ---------- 备份 / 恢复 ----------

  /// 导出为 JSON 字符串（用于复制到剪贴板、发送到别处保存）。
  String exportJson() => _data.encode();

  /// 把当前数据另存一份备份文件。
  /// tag 用来区分用途，例如 'before-restore'。
  Future<String?> writeBackup(String tag) async {
    final f = _dataFile;
    if (f == null) return null;
    try {
      final b = File('${f.path}.$tag.bak');
      await b.writeAsString(_data.encode(), flush: true);
      return b.path;
    } catch (e) {
      debugPrint('备份失败: $e');
      return null;
    }
  }

  /// 已存在的备份文件路径。
  String? get backupFilePath {
    final f = _dataFile;
    return f == null ? null : '${f.path}.before-restore.bak';
  }

  /// 从 JSON 恢复。
  ///
  /// [merge] = true 时按 id 合并（保留两边，导入的补进来）；
  /// [merge] = false 时整份替换。
  /// 恢复前会自动把当前数据备份一份到 `ba_data.json.before-restore.bak`。
  Future<bool> importJson(String raw, {bool merge = true}) async {
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! Map<String, dynamic>) return false;
      final incoming = AppData.fromJson(decoded);

      // 先备份当前数据，恢复出问题还能退回来
      await flush();
      await writeBackup('before-restore');

      if (merge) {
        _mergeBy(_data.goals, incoming.goals, (e) => e.id);
        _mergeBy(_data.tasks, incoming.tasks, (e) => e.id);
        _mergeBy(_data.logs, incoming.logs, (e) => e.id);
        _mergeBy(_data.profiles, incoming.profiles, (e) => e.id);
        _mergeBy(_data.sleepEntries, incoming.sleepEntries, (e) => e.id);
        _mergeBy(_data.chatSessions, incoming.chatSessions, (e) => e.id);
        _mergeBy(_data.chatMessages, incoming.chatMessages, (e) => e.id);
        _mergeBy(_data.memories, incoming.memories, (e) => e.id);
      } else {
        _data.goals
          ..clear()
          ..addAll(incoming.goals);
        _data.tasks
          ..clear()
          ..addAll(incoming.tasks);
        _data.logs
          ..clear()
          ..addAll(incoming.logs);
        _data.profiles
          ..clear()
          ..addAll(incoming.profiles);
        _data.sleepEntries
          ..clear()
          ..addAll(incoming.sleepEntries);
        _data.chatSessions
          ..clear()
          ..addAll(incoming.chatSessions);
        _data.chatMessages
          ..clear()
          ..addAll(incoming.chatMessages);
        _data.memories
          ..clear()
          ..addAll(incoming.memories);
        // 「替换」= 完全用备份覆盖，开关也跟着备份走。
        // 「合并」时**不动**开关：恢复一份旧备份不该把你现在打开的功能关掉。
        _data.features = incoming.features;
      }

      // 厂商配置至少要有一个
      if (_data.profiles.isEmpty) {
        _data.profiles.addAll(defaultProfiles());
      }

      notifyListeners();
      await flush();
      return true;
    } catch (e) {
      debugPrint('恢复失败: $e');
      return false;
    }
  }

  /// 按 id 合并：已存在的跳过，不存在的补进来。
  static void _mergeBy<T>(List<T> target, List<T> incoming, String Function(T) idOf) {
    final seen = <String>{for (final e in target) idOf(e)};
    for (final e in incoming) {
      final id = idOf(e);
      if (seen.add(id)) target.add(e);
    }
  }

  @override
  void dispose() {
    _saveTimer?.cancel();
    super.dispose();
  }

  // ---------- Goal ----------

  Goal addGoal(String title, {String why = ''}) {
    final g = Goal(
      id: AppStore.newId('g'),
      title: title.trim(),
      why: why.trim(),
    );
    _data.goals.insert(0, g);
    _touch();
    return g;
  }

  void updateGoal(Goal g) => _touch();

  void removeGoal(String id) {
    _data.goals.removeWhere((g) => g.id == id);
    _data.tasks.removeWhere((t) => t.goalId == id);
    // 日志也必须一起删。
    //
    // 之前漏了这里，后果是：删掉目标后它的行为记录还在，会继续出现在
    // 回顾页的「记录 N 次」「行为配比」和散点图里 —— 统计被已经不存在的
    // 目标污染，而且用户以为删干净了（删除确认框就是这么写的）。
    _data.logs.removeWhere((l) => l.goalId == id);
    _touch();
  }

  /// 进行中的目标（没归档的）。
  List<Goal> get activeGoals => _data.goals.where((g) => !g.isEnded).toList();

  /// 已结束的目标（完成或放弃），按结束时间倒序。
  List<Goal> get endedGoals {
    final list = _data.goals.where((g) => g.isEnded).toList();
    list.sort((a, b) {
      final x = a.endedAt ?? a.createdAt;
      final y = b.endedAt ?? b.createdAt;
      return y.compareTo(x);
    });
    return list;
  }

  List<Task> tasksOf(String goalId) =>
      _data.tasks.where((t) => t.goalId == goalId).toList()
        ..sort((a, b) => a.order.compareTo(b.order));

  /// 目标进度 = 已完成子任务 / 全部子任务。
  double goalProgress(String goalId) {
    final ts = tasksOf(goalId);
    if (ts.isEmpty) return 0;
    final done = ts.where((t) => t.status == TaskStatus.done).length;
    return done / ts.length;
  }

  /// 目标下面的所有行为记录（含步骤级和目标级），按时间倒序。
  List<ActivityLog> logsOfGoal(String goalId) {
    final list = _data.logs.where((l) => l.goalId == goalId).toList();
    list.sort((a, b) => b.doneAt.compareTo(a.doneAt));
    return list;
  }

  /// 目标级的「直接完成」记录（没经过小步骤的那种）。
  ActivityLog? goalLevelLogOf(String goalId) {
    for (final l in _data.logs) {
      if (l.goalId == goalId && l.isGoalLevel) return l;
    }
    return null;
  }

  /// **完成目标**。不要求拆过步骤。
  ///
  /// [mastery] / [pleasure] 是「整件事做下来」的感觉，存在 Goal 上。
  ///
  /// ⚠️ 只有当这个目标**没有任何步骤级记录**时，才补一条目标级的 ActivityLog
  /// —— 否则回顾页的「行为配比」会把同一件事算两次（步骤各算一次 + 目标再算一次）。
  /// 目标级的感受照样存在 `Goal.endMastery` 里，回顾页的目标区会读到。
  void finishGoal(
    Goal g, {
    int mastery = 0,
    int pleasure = 0,
    int minutes = 0,
  }) {
    final hasStepLogs = _data.logs
        .any((l) => l.goalId == g.id && l.taskId != null && !l.skipped);

    g.outcome = goalOutcomeDone;
    g.outcomeNote = '';
    g.endedAt = DateTime.now();
    g.endMastery = mastery;
    g.endPleasure = pleasure;
    g.archived = true;

    if (!hasStepLogs) {
      _data.logs.add(ActivityLog(
        id: AppStore.newId('l'),
        goalId: g.id,
        title: g.title,
        actMastery: mastery,
        actPleasure: pleasure,
        minutes: minutes,
      ));
    }
    _touch();
  }

  /// **放弃目标**。不评分，只记原因 —— 放弃不是失败，是数据。
  void dropGoal(Goal g, {String reason = ''}) {
    g.outcome = goalOutcomeDropped;
    g.outcomeNote = reason.trim();
    g.endedAt = DateTime.now();
    g.endMastery = 0;
    g.endPleasure = 0;
    g.archived = true;
    _touch();
  }

  /// 重新打开一个已结束的目标（误点了、或者后来又想做）。
  ///
  /// 「直接完成」时补的那条目标级记录要一起删掉 —— 否则重开后步骤记录
  /// 和它会同时存在，行为统计就重复计数了。
  void reopenGoal(Goal g) {
    final hadGoalLevelLog = goalLevelLogOf(g.id) != null;
    g.outcome = '';
    g.outcomeNote = '';
    g.endedAt = null;
    g.endMastery = 0;
    g.endPleasure = 0;
    g.archived = false;
    if (hadGoalLevelLog) {
      _data.logs.removeWhere((l) => l.goalId == g.id && l.isGoalLevel);
    }
    _touch();
  }

  // ---------- Task ----------

  Task addTask({
    String? goalId,
    required String title,
    int estMinutes = 15,
    DateTime? scheduledAt,
    String note = '',
  }) {
    final order = goalId == null
        ? 0
        : (_data.tasks.where((t) => t.goalId == goalId).length);
    final t = Task(
      id: AppStore.newId('t'),
      goalId: goalId,
      title: title.trim(),
      estMinutes: estMinutes,
      scheduledAt: scheduledAt,
      order: order,
      note: note,
    );
    _data.tasks.add(t);
    _touch();
    return t;
  }

  void updateTask(Task t) => _touch();

  void removeTask(String id) {
    _data.tasks.removeWhere((t) => t.id == id);
    _touch();
  }

  void setTaskStatus(Task t, TaskStatus s) {
    t.status = s;
    _touch();
  }

  /// 把一条步骤标记为作废（计划变了，不是「今天没做」）。
  ///
  /// 和 `skipped` 必须分开：`skipped` 在 BA 里是「回避」信号，
  /// 混进来会让回避的统计失真。
  void cancelTask(Task t) => setTaskStatus(t, TaskStatus.cancelled);

  /// 记下「做**之前**的预期」。只写 Task —— 完成时再快照进日志。
  void recordPrediction(Task t, {required int mastery, required int pleasure}) {
    t.predMastery = mastery;
    t.predPleasure = pleasure;
    _touch();
  }

  /// 完成一条步骤：置为已完成 + 写一条行为记录。
  ///
  /// 预期是从 Task **快照**过来的（`t.predMastery` / `t.predPleasure`），
  /// 不是在这个弹窗里新填的 —— 预期只有一个存放处，语义唯一、来源唯一。
  /// 没记过预期就是 0，`ActivityLog` 那边按「没记」处理。
  ActivityLog completeTask(
    Task t, {
    required int actMastery,
    required int actPleasure,
    int minutes = 0,
    int moodBefore = 0,
    int moodAfter = 0,
  }) {
    t.status = TaskStatus.done;
    final log = ActivityLog(
      id: AppStore.newId('l'),
      taskId: t.id,
      goalId: t.goalId,
      title: t.title,
      predMastery: t.predMastery,
      predPleasure: t.predPleasure,
      actMastery: actMastery,
      actPleasure: actPleasure,
      moodBefore: moodBefore,
      moodAfter: moodAfter,
      minutes: minutes,
    );
    _data.logs.add(log);
    _touch();
    return log;
  }

  /// 跳过（今天没做）。只记一笔、不评分、不惩罚 —— 但它是 BA 的「回避」信号。
  ///
  /// 和 [cancelTask] 必须分开：`skipped` = 回避，`cancelled` = 计划变了。
  ActivityLog skipTask(Task t) {
    t.status = TaskStatus.skipped;
    final log = ActivityLog(
      id: AppStore.newId('l'),
      taskId: t.id,
      goalId: t.goalId,
      title: t.title,
      skipped: true,
    );
    _data.logs.add(log);
    _touch();
    return log;
  }

  /// 「今天的一件事」怎么来（**绝不空白**），按顺序取第一个可用的：
  ///   1. 今天已排期、还没做的第一条
  ///   2. 活跃目标里 order 最小的未完成步骤
  ///   3. 都没有 → null，页面显示一个输入框让用户自己写一件小事
  ///
  /// 目标按列表顺序（最近创建的在前）取第一个有未完成步骤的，
  /// 和「方向」页看到的顺序一致 —— 用户能预判今天会看到什么。
  Task? todayThing(DateTime day) {
    for (final t in tasksOn(day)) {
      if (t.isOpen) return t;
    }
    for (final g in activeGoals) {
      for (final t in tasksOf(g.id)) {
        if (t.isOpen) return t;
      }
    }
    return null;
  }

  /// 「换一个」（无惩罚，不是跳过）：
  /// 同目标的下一步 → 别的目标的下一步 → 今天排期的其它 → null（自己写一个）。
  ///
  /// [exclude] 是这一轮已经显示过的 id —— 不然 A→B→A 会来回弹。
  Task? alternativeThing(
    Task current,
    DateTime day, {
    Set<String> exclude = const {},
  }) {
    bool usable(Task t) => t.isOpen && t.id != current.id && !exclude.contains(t.id);

    final goalId = current.goalId;
    if (goalId != null) {
      for (final t in tasksOf(goalId)) {
        if (usable(t)) return t;
      }
    }
    for (final g in activeGoals) {
      if (g.id == goalId) continue;
      for (final t in tasksOf(g.id)) {
        if (usable(t)) return t;
      }
    }
    for (final t in tasksOn(day)) {
      if (usable(t)) return t;
    }
    return null;
  }

  /// 一段时间里「记了预期」的次数，和其中实际比预期好的次数。
  ///
  /// 这就是今日页「你的证据」那一行的数据源：
  /// 「这周 3 次里，2 次比你想的更好」。
  ({int withPrediction, int better}) evidenceSince(DateTime from) {
    var n = 0;
    var better = 0;
    for (final l in _data.logs) {
      if (l.skipped || l.doneAt.isBefore(from)) continue;
      if (l.predMastery <= 0 && l.predPleasure <= 0) continue;
      n++;
      if (l.pleasureGap + l.masteryGap > 0) better++;
    }
    return (withPrediction: n, better: better);
  }

  /// 排到某一天。
  void scheduleTask(Task t, DateTime day) {
    t.scheduledAt = DateTime(day.year, day.month, day.day);
    _touch();
  }

  List<Task> tasksOn(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    return _data.tasks.where((t) {
      final s = t.scheduledAt;
      return s != null &&
          s.year == d.year &&
          s.month == d.month &&
          s.day == d.day;
    }).toList();
  }

  /// 未排期但还没做的任务（今日页单独一块）。
  List<Task> get unscheduledTasks =>
      _data.tasks.where((t) => t.scheduledAt == null && t.status == TaskStatus.todo).toList();

  // ---------- ActivityLog ----------

  ActivityLog addLog(ActivityLog log) {
    _data.logs.add(log);
    _touch();
    return log;
  }

  void removeLog(String id) {
    _data.logs.removeWhere((l) => l.id == id);
    _touch();
  }

  List<ActivityLog> logsBetween(DateTime from, DateTime to) => _data.logs
      .where((l) => l.doneAt.isAfter(from) && l.doneAt.isBefore(to))
      .toList()
    ..sort((a, b) => b.doneAt.compareTo(a.doneAt));

  List<ActivityLog> logsOn(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    return _data.logs.where((l) {
      final t = l.doneAt;
      return t.year == d.year && t.month == d.month && t.day == d.day;
    }).toList();
  }

  ActivityLog? logOfTask(String taskId) {
    for (final l in _data.logs) {
      if (l.taskId == taskId) return l;
    }
    return null;
  }

  // ---------- CBT-I 睡眠日记 ----------

  SleepEntry addSleepEntry(SleepEntry entry) {
    _data.sleepEntries.add(entry);
    _touch();
    return entry;
  }

  void updateSleepEntry(SleepEntry e) => _touch();

  void removeSleepEntry(String id) {
    _data.sleepEntries.removeWhere((e) => e.id == id);
    _touch();
  }

  /// 某一天的日记（同一天可能有多条，取最近的那条）。
  SleepEntry? sleepEntryOn(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    final hits = _data.sleepEntries
        .where((e) =>
            e.date.year == d.year &&
            e.date.month == d.month &&
            e.date.day == d.day)
        .toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return hits.isEmpty ? null : hits.first;
  }

  /// 最近 n 晚的日记（按日期倒序，只取有上床/醒来时间的有效记录）。
  List<SleepEntry> recentSleepEntries({int nights = 7}) => _data.sleepEntries
      .where((e) => e.timeInBedMinutes > 0)
      .toList()
    ..sort((a, b) => b.date.compareTo(a.date))
    ..take(nights)
    .toList();

  // ---------- AI 聊天 ----------

  ChatSession newChatSession({String title = '新对话', String model = ''}) {
    final s = ChatSession(
      id: AppStore.newId('s'),
      title: title,
      model: model,
    );
    _data.chatSessions.insert(0, s);
    _touch();
    return s;
  }

  void updateChatSession(ChatSession s) {
    s.updatedAt = DateTime.now();
    _touch();
  }

  void removeChatSession(String id) {
    _data.chatSessions.removeWhere((s) => s.id == id);
    _data.chatMessages.removeWhere((m) => m.sessionId == id);
    _touch();
  }

  ChatMessage addChatMessage({
    required String sessionId,
    required String role,
    required String content,
    String model = '',
    bool failed = false,
  }) {
    final m = ChatMessage(
      id: AppStore.newId('m'),
      sessionId: sessionId,
      role: role,
      content: content,
      model: model,
      failed: failed,
    );
    _data.chatMessages.add(m);
    final s = _data.chatSessions.where((e) => e.id == sessionId).firstOrNull;
    if (s != null) s.updatedAt = DateTime.now();
    _touch();
    return m;
  }

  void updateChatMessage(ChatMessage m) => _touch();

  List<ChatMessage> messagesOf(String sessionId) => _data.chatMessages
      .where((m) => m.sessionId == sessionId)
      .toList()
    ..sort((a, b) => a.createdAt.compareTo(b.createdAt));

  // ---------- 记忆 ----------

  MemoryEntry addMemory(String content,
      {String source = 'manual', String category = ''}) {
    final m = MemoryEntry(
      id: AppStore.newId('mem'),
      content: content.trim(),
      source: source,
      category: category,
    );
    _data.memories.add(m);
    _touch();
    return m;
  }

  void updateMemory(MemoryEntry m) => _touch();

  void removeMemory(String id) {
    _data.memories.removeWhere((m) => m.id == id);
    _touch();
  }

  /// 记一次「这条记忆被注入过」。
  void markMemoryUsed(MemoryEntry m) {
    m.lastUsedAt = DateTime.now();
    m.useCount++;
    _touch();
  }

  // ---------- LLM profile ----------

  void saveProfile(LlmProfile p) {
    final i = _data.profiles.indexWhere((x) => x.id == p.id);
    if (i >= 0) {
      _data.profiles[i] = p;
    } else {
      _data.profiles.add(p);
    }
    _touch();
  }

  void removeProfile(String id) {
    _data.profiles.removeWhere((p) => p.id == id);
    if (_data.profiles.isNotEmpty && defaultProfile.id == id) {
      _data.profiles.first.isDefault = true;
    }
    _touch();
  }

  void setDefaultProfile(String id) {
    for (final p in _data.profiles) {
      p.isDefault = p.id == id;
    }
    _touch();
  }

}
