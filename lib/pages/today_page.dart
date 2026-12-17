// 今日页：今天做一件事。
//
// ## 目标：一屏 3 个元素，永不空白
//
//   1. 今天做一件事（开始做 / 做完了）
//   2. 昨晚睡得怎么样？
//   3. 你的证据（偏差 = 证据）
//
// 用户的真实数据是「目标有，但没变成今天要做的事」—— 打开 App 没事可做，
// 于是关掉。这才是坚持不下去的第一原因。所以「今天的一件事」按顺序取第一个
// 可用的（见 AppStore.todayThing），都没有就显示一个输入框，**绝不空白**。
//
// ## 删掉的
//
//   · 进度环 —— 0% 的环没有信息量
//   · 「今天要做 N」标题 —— N 不是要做的事
//   · 未排期任务列表 —— 它是愧疚源（BA 核心逻辑 4：不惩罚回避）
//
// ## 预期前置（BA 核心逻辑 1、3）
//
//   「开始做」→ 只问预期 → 卡片变成「进行中 · 预期 …」
//   「做完了」→ 只问实际 → 同屏立刻显示偏差
//   没点「开始做」直接「做完了」是允许的，只是提示「这次没记预期，看不到偏差」。

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../feedback.dart';
import '../log_sheet.dart';
import '../models.dart';
import '../store.dart';
import 'chat_page.dart';
import 'settings_page.dart';
import 'sleep_entry_page.dart';

const List<String> _weekdays = ['周一', '周二', '周三', '周四', '周五', '周六', '周日'];

class TodayPage extends StatefulWidget {
  const TodayPage({super.key, this.httpClient});

  /// 测试用：注入假的 HTTP 客户端（聊天页用）。
  final http.Client? httpClient;

  @override
  State<TodayPage> createState() => _TodayPageState();
}

class _TodayPageState extends State<TodayPage> {
  /// 用户「换一个」之后手动选中的那条；null = 用自动挑的。
  String? _pickedId;

  /// 这一轮已经显示过的（换一个时不再换回来，否则 A→B→A 来回弹）。
  final Set<String> _seen = {};

  /// 已经换到「自己写一个」了。
  bool _ownMode = false;

  /// 刚才那次的偏差文案 —— 做完立刻显示在「你的证据」里。
  String? _lastFeedback;

  final _ownCtrl = TextEditingController();

  @override
  void dispose() {
    _ownCtrl.dispose();
    super.dispose();
  }

  // ---------- 今天的一件事 ----------

  /// 「开始做」：只问预期。
  Future<void> _start(Task t) async {
    final store = StoreScope.of(context);
    final r = await showPredictionSheet(context, title: t.title);
    if (r == null) return;
    store.recordPrediction(t, mastery: r.mastery, pleasure: r.pleasure);
  }

  /// 「做完了」：只问实际。保存后同屏立刻显示偏差，卡片换成下一件事。
  Future<void> _done(Task t) async {
    final store = StoreScope.of(context);
    final r = await showLogSheet(
      context,
      title: t.title,
      estMinutes: t.estMinutes,
      hasPrediction: t.hasPrediction,
    );
    if (r == null) return;
    final log = store.completeTask(
      t,
      actMastery: r.actMastery,
      actPleasure: r.actPleasure,
      minutes: r.minutes,
      moodBefore: r.moodBefore,
      moodAfter: r.moodAfter,
    );
    setState(() {
      _lastFeedback = deviationTextOf(log);
      // 回到自动推荐：换过的那几条不再特殊对待
      _pickedId = null;
      _seen.clear();
      _ownMode = false;
    });
  }

  /// 「换一个」（无惩罚，不是跳过）：
  /// 同目标的下一步 → 别的目标的下一步 → 今天排期的其它 → 自己写一个。
  void _swap(Task current, DateTime today) {
    final store = StoreScope.of(context);
    _seen.add(current.id);
    final alt = store.alternativeThing(current, today, exclude: _seen);
    setState(() {
      if (alt == null) {
        _ownMode = true;
        _pickedId = null;
      } else {
        _pickedId = alt.id;
      }
    });
  }

  void _backToAuto() {
    setState(() {
      _ownMode = false;
      _pickedId = null;
      _seen.clear();
      _ownCtrl.clear();
    });
  }

  /// 跳过今天（不记分、不惩罚）—— 它是 BA 的「回避」信号，所以要记一笔。
  void _skip(Task t) {
    StoreScope.of(context).skipTask(t);
    setState(() {
      _pickedId = null;
      _seen.clear();
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已记为「跳过」，不扣分。')),
    );
  }

  Future<void> _rename(Task t) async {
    final store = StoreScope.of(context);
    final ctrl = TextEditingController(text: t.title);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('改一下这件事'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '这件事是什么'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) {
      t.title = name;
      store.updateTask(t);
    }
  }

  /// 「自己写一个」：把输入框里的字变成今天的一条步骤。
  Task? _ownTask(AppStore store, DateTime today) {
    final title = _ownCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('先写下这件事是什么')),
      );
      return null;
    }
    final t = store.addTask(title: title, estMinutes: 5, scheduledAt: today);
    _ownCtrl.clear();
    setState(() {
      _ownMode = false;
      _pickedId = t.id;
      _seen.add(t.id);
    });
    return t;
  }

  Future<void> _ownStart(AppStore store, DateTime today) async {
    final t = _ownTask(store, today);
    if (t != null) await _start(t);
  }

  Future<void> _ownDone(AppStore store, DateTime today) async {
    final t = _ownTask(store, today);
    if (t != null) await _done(t);
  }

  void _openSleep(SleepEntry? entry) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SleepEntryPage(entry: entry)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    // 今天的一件事（绝不空白）
    Task? thing;
    if (!_ownMode) {
      if (_pickedId != null) {
        thing = store.tasks.where((t) => t.id == _pickedId && t.isOpen).firstOrNull;
      }
      thing ??= store.todayThing(today);
    }

    final evidence = store.evidenceSince(now.subtract(const Duration(days: 7)));
    final sleepToday = store.sleepEntryOn(today);

    return Scaffold(
      appBar: AppBar(
        title: Text('${now.month}月${now.day}日 ${_weekdays[now.weekday - 1]}'),
        actions: [
          // 聊天是高级功能：开关打开才出现（默认关）
          if (store.features.chat)
            IconButton(
              tooltip: 'AI 聊天',
              icon: const Icon(Icons.forum_outlined),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => ChatPage(httpClient: widget.httpClient),
                ),
              ),
            ),
          IconButton(
            tooltip: '设置',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SettingsPage()),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          const _SectionTitle('今天做一件事'),
          const SizedBox(height: 8),
          _thingCard(store, thing, today),
          const SizedBox(height: 16),

          _SleepRow(entry: sleepToday, onTap: () => _openSleep(sleepToday)),
          const SizedBox(height: 18),

          _EvidenceBlock(
            line: evidenceLine(evidence.withPrediction, evidence.better),
            lastFeedback: _lastFeedback,
          ),
        ],
      ),
    );
  }

  /// 「今天做一件事」卡片。thing == null 时是「自己写一个」的输入框。
  Widget _thingCard(AppStore store, Task? thing, DateTime today) {
    final scheme = Theme.of(context).colorScheme;
    final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(16));

    if (thing == null) {
      final hasAuto = store.todayThing(today) != null;
      return Card(
        elevation: 0,
        color: scheme.surfaceContainerLow,
        shape: shape,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _ownCtrl,
                textInputAction: TextInputAction.done,
                decoration: const InputDecoration(
                  labelText: '今天想做的一件小事',
                  hintText: '比如：下楼走走',
                  isDense: true,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                '写一件小事，小到 5 分钟就能做完。',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _ownStart(store, today),
                      child: const Text('开始做'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => _ownDone(store, today),
                      child: const Text('做完了'),
                    ),
                  ),
                ],
              ),
              if (hasAuto) ...[
                const SizedBox(height: 2),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: _backToAuto,
                    child: const Text('换回推荐的那件'),
                  ),
                ),
              ],
            ],
          ),
        ),
      );
    }

    final inProgress = thing.hasPrediction;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: shape,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 8, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(
                      thing.title,
                      style: const TextStyle(
                        fontSize: 17,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => _swap(thing, today),
                  child: const Text('换一个'),
                ),
                PopupMenuButton<String>(
                  tooltip: '更多',
                  icon: Icon(Icons.more_vert, size: 18, color: scheme.outline),
                  onSelected: (v) {
                    if (v == 'predict') _start(thing);
                    if (v == 'skip') _skip(thing);
                    if (v == 'rename') _rename(thing);
                    if (v == 'delete') {
                      StoreScope.of(context).removeTask(thing.id);
                      setState(() {
                        _pickedId = null;
                        _seen.clear();
                      });
                    }
                  },
                  itemBuilder: (_) => [
                    if (inProgress)
                      const PopupMenuItem(value: 'predict', child: Text('改预期')),
                    const PopupMenuItem(
                      value: 'skip',
                      child: Text('跳过今天（不记分）'),
                    ),
                    const PopupMenuItem(value: 'rename', child: Text('改名')),
                    const PopupMenuItem(value: 'delete', child: Text('删除')),
                  ],
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: Text(
                inProgress
                    ? '进行中 · 预期 掌控 ${_predText(thing.predMastery)} / 愉悦 ${_predText(thing.predPleasure)}'
                    : _subtitle(store, thing),
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: inProgress
                  ? SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => _done(thing),
                        child: const Text('做完了'),
                      ),
                    )
                  : Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => _start(thing),
                            child: const Text('开始做'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => _done(thing),
                            child: const Text('做完了'),
                          ),
                        ),
                      ],
                    ),
            ),
          ],
        ),
      ),
    );
  }

  static String _predText(int v) => v > 0 ? '$v' : '没记';

  /// 「5 分钟 · 投简历 的第 2 步」
  static String _subtitle(AppStore store, Task t) {
    final parts = <String>[];
    if (t.estMinutes > 0) parts.add('${t.estMinutes} 分钟');
    final goalId = t.goalId;
    if (goalId == null) {
      parts.add('自己写的');
    } else {
      final g = store.goals.where((x) => x.id == goalId).firstOrNull;
      if (g == null) {
        parts.add('目标已删');
      } else {
        final i = store.tasksOf(goalId).indexWhere((x) => x.id == t.id);
        parts.add(i >= 0 ? '${g.title} 的第 ${i + 1} 步' : g.title);
      }
    }
    return parts.join(' · ');
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
    );
  }
}

/// 「昨晚睡得怎么样？」—— 睡眠从 Tab 降级成入口，但就在今天这一屏上。
class _SleepRow extends StatelessWidget {
  const _SleepRow({required this.entry, required this.onTap});

  final SleepEntry? entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final e = entry;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 10, 10),
          child: Row(
            children: [
              Icon(Icons.bedtime_outlined, size: 20, color: scheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '昨晚睡得怎么样？',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
                    ),
                    if (e != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        '已记 · 睡眠效率 ${e.sleepEfficiency.round()}%',
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              FilledButton.tonal(
                onPressed: onTap,
                child: Text(e == null ? '记一下' : '改一下'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 「你的证据」：偏差 = 证据。做完那一刻的差值就留在这里。
class _EvidenceBlock extends StatelessWidget {
  const _EvidenceBlock({required this.line, required this.lastFeedback});

  final String line;
  final String? lastFeedback;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final last = lastFeedback;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(child: Divider(height: 1)),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                '你的证据',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
            const Expanded(child: Divider(height: 1)),
          ],
        ),
        const SizedBox(height: 10),
        if (last != null) ...[
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.primaryContainer.withValues(alpha: 0.5),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.check_circle_outline,
                    size: 18, color: scheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '刚才：$last',
                    style: const TextStyle(
                      fontSize: 13,
                      height: 1.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
        Text(
          line,
          style: TextStyle(
            fontSize: 13,
            height: 1.6,
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
