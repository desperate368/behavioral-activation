// 方向页：方向列表 → 详情（下一步 + 三个折叠）。
//
// ## 列表：每个方向一行
//
// 标题 + 一行进度文字。**不要进度条**：3/4 一眼就看得出来，进度条是装饰。
// 「进行中 / 已结束」筛选保留 —— 放下一个目标不是失败，它也是数据。
//
// ## 详情：2 个可见 + 3 个折叠
//
//   可见：why（一行字，不做卡片）、下一步 + 「做完了这一步」
//   折叠：全部步骤（N/M）、让 AI 拆一下、这个目标怎么样了？
//
// ⚠️ 目标**不一定要拆解**才能完成：AI 拆的步骤只是建议，你真实的做法往往不是那样。
// 所以没有步骤时主按钮直接是「做完了这件事」，两个出口（我完成了 / 不想做了）
// 也始终在「这个目标怎么样了？」里。

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../llm.dart';
import '../log_sheet.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

class GoalsPage extends StatefulWidget {
  const GoalsPage({super.key});

  @override
  State<GoalsPage> createState() => _GoalsPageState();
}

class _GoalsPageState extends State<GoalsPage> {
  /// false = 只看进行中；true = 只看已结束。
  bool _showEnded = false;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final active = store.activeGoals;
    final ended = store.endedGoals;
    final goals = _showEnded ? ended : active;

    return Scaffold(
      appBar: AppBar(
        title: const Text('方向'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(46),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SegmentedButton<bool>(
              segments: [
                ButtonSegment(value: false, label: Text('进行中 ${active.length}')),
                ButtonSegment(value: true, label: Text('已结束 ${ended.length}')),
              ],
              selected: {_showEnded},
              onSelectionChanged: (s) => setState(() => _showEnded = s.first),
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        // HomeShell 用 IndexedStack 把所有 Tab 都留在树里，两个 Tab 各有一个 FAB 时
        // 默认 hero tag 会撞（推新页面的过渡动画里会抛断言）。给每个 FAB 一个自己的 tag。
        heroTag: 'goals_fab',
        onPressed: () => _newGoal(context, store),
        icon: const Icon(Icons.flag_outlined),
        label: const Text('新方向'),
      ),
      body: goals.isEmpty
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      _showEnded ? Icons.inventory_2_outlined : Icons.flag_outlined,
                      size: 64,
                      color: scheme.outlineVariant,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      _showEnded ? '还没有结束的方向' : '还没有方向',
                      style: TextStyle(fontSize: 16, color: scheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      _showEnded
                          ? '完成或放弃一个目标后，\n它会出现在这里 —— 放弃的原因也是数据。'
                          : '写下一个想做的大方向。\n可以先不拆解，做完了直接记一笔也行。',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: scheme.outline),
                    ),
                  ],
                ),
              ),
            )
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              itemCount: goals.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (context, i) => _GoalRow(goal: goals[i]),
            ),
    );
  }
}

/// 列表里的一行：标题 + 一行进度文字。没有进度条、没有 why、没有标签。
class _GoalRow extends StatelessWidget {
  const _GoalRow({required this.goal});
  final Goal goal;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final tasks = store.tasksOf(goal.id);
    final done = tasks.where((t) => t.isDone).length;

    final String line;
    if (goal.isEnded) {
      line = _endedSummary(goal, tasks.length, done);
    } else if (tasks.isEmpty) {
      line = '还没拆解 —— 可以直接做，做完记一笔';
    } else {
      line = '$done / ${tasks.length} 个小步骤完成';
    }

    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => GoalDetailPage(goalId: goal.id)),
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      goal.title,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: goal.isEnded
                            ? scheme.onSurfaceVariant
                            : scheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      line,
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: scheme.outline),
            ],
          ),
        ),
      ),
    );
  }

  static String _endedSummary(Goal g, int total, int done) {
    final when = g.endedAt == null ? '' : ' · ${_md(g.endedAt!)}';
    if (g.isDropped) {
      final why = g.outcomeNote.isEmpty ? '' : '：${g.outcomeNote}';
      return '不想做了$why$when';
    }
    if (total == 0) return '完成了，没拆步骤$when';
    return '完成了 · 步骤 $done / $total$when';
  }

  static String _md(DateTime d) => '${d.month}月${d.day}日';
}

class GoalDetailPage extends StatefulWidget {
  const GoalDetailPage({super.key, required this.goalId, this.httpClient});
  final String goalId;

  /// 测试用：注入假的 HTTP 客户端，避免真的调 LLM。
  final http.Client? httpClient;

  @override
  State<GoalDetailPage> createState() => _GoalDetailPageState();
}

class _GoalDetailPageState extends State<GoalDetailPage> {
  bool _decomposing = false;
  String? _error;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    // 目标被删掉后 store 会 notifyListeners，页面可能还在退场动画里，
    // 这时候 firstWhere 会抛。用 orElse 兜住，别让删除操作崩在退场上。
    final goal = store.goals.where((g) => g.id == widget.goalId).firstOrNull;
    if (goal == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('目标')),
        body: const Center(child: Text('这个目标已经不在了')),
      );
    }

    final tasks = store.tasksOf(goal.id);
    final done = tasks.where((t) => t.isDone).length;
    final ended = goal.isEnded;
    final leftover = tasks.where((t) => t.isOpen).length;
    final open = tasks.where((t) => t.isOpen).toList();
    final next = open.isEmpty ? null : open.first;
    final nextIndex = next == null ? -1 : tasks.indexWhere((t) => t.id == next.id);

    return Scaffold(
      appBar: AppBar(
        title: Text(goal.title, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: '删除目标',
            icon: const Icon(Icons.delete_outline),
            onPressed: () async {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: const Text('删除这个目标？'),
                  content: const Text(
                    '它下面的所有小步骤和记录都会一起删掉，而且找不回来。\n\n'
                    '如果只是不想做了，用「这个目标怎么样了？」里的「不想做了」—— '
                    '那样会保留记录，回顾时还能看到原因。',
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.of(ctx).pop(false),
                      child: const Text('取消'),
                    ),
                    FilledButton(
                      onPressed: () => Navigator.of(ctx).pop(true),
                      child: const Text('还是删除'),
                    ),
                  ],
                ),
              );
              if (ok == true) {
                store.removeGoal(goal.id);
                if (context.mounted) Navigator.of(context).pop();
              }
            },
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          // 已结束的目标：先说清楚结局，别让人以为还能改
          if (ended) ...[
            _EndedBanner(
              goal: goal,
              onReopen: () => store.reopenGoal(goal),
            ),
            const SizedBox(height: 12),
          ],

          // why：一行字，不做卡片
          if (goal.why.isNotEmpty) ...[
            Text(
              goal.why,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 16),
          ],

          // 可见 1：下一步
          if (!ended) ...[
            const Text(
              '下一步',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Card(
              elevation: 0,
              color: scheme.surfaceContainerLow,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              child: next == null
                  ? Padding(
                      padding: const EdgeInsets.all(14),
                      child: Text(
                        tasks.isEmpty
                            ? '还没有步骤。可以让 AI 拆，也可以不拆直接做。'
                            : '所有步骤都做完了。',
                        style: TextStyle(
                          fontSize: 13,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    )
                  : ListTile(
                      leading: IconButton(
                        padding: EdgeInsets.zero,
                        tooltip: '做完了',
                        onPressed: () => _completeStep(context, store, next),
                        icon: Icon(Icons.radio_button_unchecked,
                            color: scheme.outline),
                      ),
                      title: Text(
                        next.title,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      subtitle: Text(
                        [
                          '${next.estMinutes} 分钟',
                          '第 ${nextIndex + 1} 步',
                          if (next.hasPrediction)
                            '已记预期 掌控 ${next.predMastery} / 愉悦 ${next.predPleasure}',
                        ].join(' · '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 11,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
            ),
            const SizedBox(height: 10),

            // 可见 2：一个主按钮
            if (next != null)
              FilledButton.icon(
                onPressed: () => _completeStep(context, store, next),
                icon: const Icon(Icons.check, size: 18),
                label: const Text('做完了这一步'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              )
            else
              FilledButton.icon(
                onPressed: () => _finishGoal(context, store, goal),
                icon: const Icon(Icons.check, size: 18),
                label: const Text('做完了这件事'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            const SizedBox(height: 8),
          ],

          // 折叠 1：全部步骤
          FoldSection(
            title: tasks.isEmpty
                ? '全部步骤（还没有）'
                : '全部步骤（$done/${tasks.length}）',
            children: [
              if (ended && leftover > 0)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    '还有 $leftover 步没做 —— 目标已经结束，这些步骤不再需要。',
                    style: TextStyle(fontSize: 11, color: scheme.outline),
                  ),
                ),
              if (tasks.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    ended
                        ? (goal.isDropped
                            ? '这个目标没有拆步骤。'
                            : '这个目标没有拆步骤 —— 直接做完了。')
                        : '还没有小步骤。可以让 AI 拆，也可以不拆直接做。',
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                ...tasks.asMap().entries.map(
                      (e) => _StepRow(
                        index: e.key + 1,
                        task: e.value,
                        readOnly: ended,
                        onComplete: () => _completeStep(context, store, e.value),
                        onPredict: () => _predictStep(context, store, e.value),
                        onSchedule: () =>
                            store.scheduleTask(e.value, DateTime.now()),
                        onSkip: () => store.skipTask(e.value),
                        onRename: () => _renameStep(context, store, e.value),
                        onCancel: () => store.cancelTask(e.value),
                        onDelete: () => store.removeTask(e.value.id),
                      ),
                    ),
              if (!ended)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: () => _addStep(context, store, goal),
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('手动加一条'),
                  ),
                ),
            ],
          ),

          // 折叠 2：AI 拆解（已结束的目标不用再拆）
          if (!ended)
            FoldSection(
              title: '让 AI 拆一下',
              children: [
                FilledButton.tonalIcon(
                  onPressed: _decomposing ? null : () => _runDecompose(store),
                  icon: _decomposing
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome),
                  label: Text(
                    _decomposing
                        ? '正在拆解…'
                        : tasks.isEmpty
                            ? 'AI 拆解成小步骤（可选）'
                            : '让 AI 再拆一次',
                  ),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: scheme.errorContainer,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline,
                            size: 16, color: scheme.onErrorContainer),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            _error!,
                            style: TextStyle(
                              fontSize: 11,
                              color: scheme.onErrorContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 12),
              ],
            ),

          // 折叠 3：结束这个目标（两个出口，v19 刚做的核心功能）
          if (!ended)
            FoldSection(
              title: '这个目标怎么样了？',
              children: [
                Text(
                  tasks.isEmpty
                      ? '不用等拆解 —— 做完了直接记一笔就行。'
                      : '不必等所有步骤都打勾。做到你要的程度，就算完成。',
                  style: TextStyle(fontSize: 11, color: scheme.outline),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        onPressed: () => _finishGoal(context, store, goal),
                        icon: const Icon(Icons.check, size: 18),
                        label: const Text('我完成了'),
                        style: FilledButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _dropGoal(context, store, goal),
                        icon: const Icon(Icons.pause_circle_outline, size: 18),
                        label: const Text('不想做了'),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
              ],
            ),
        ],
      ),
    );
  }

  /// 完成目标：整件事做下来，掌控感和愉悦感各打几分。
  Future<void> _finishGoal(
      BuildContext context, AppStore store, Goal goal) async {
    final hasStepLogs = store
        .logsOfGoal(goal.id)
        .any((l) => l.taskId != null && !l.skipped);

    final result = await showModalBottomSheet<_GoalFinishResult>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _GoalFinishSheet(
        title: goal.title,
        hasStepLogs: hasStepLogs,
      ),
    );
    if (result == null) return;
    store.finishGoal(
      goal,
      mastery: result.mastery,
      pleasure: result.pleasure,
    );
  }

  /// 放弃目标：只记原因，不评分。
  ///
  /// 放弃不是失败 ——「为什么放弃」的分布是回顾页最值钱的信号之一，
  /// 所以这里绝不出现「你确定吗」之类的劝阻话术。
  Future<void> _dropGoal(
      BuildContext context, AppStore store, Goal goal) async {
    final reason = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _GoalDropSheet(title: goal.title),
    );
    if (reason == null) return;
    store.dropGoal(goal, reason: reason);
  }

  Future<void> _runDecompose(AppStore store) async {
    final goal = store.goals.where((g) => g.id == widget.goalId).firstOrNull;
    if (goal == null) return;
    final profile = store.defaultProfile;
    setState(() {
      _decomposing = true;
      _error = null;
    });
    try {
      final result = await LlmClient(client: widget.httpClient).decomposeGoal(
        profile: profile,
        goalTitle: goal.title,
        why: goal.why,
      );
      if (!mounted) return;
      setState(() => _decomposing = false);
      await _confirmSteps(context, store, goal, result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _decomposing = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _confirmSteps(
      BuildContext context, AppStore store, Goal goal, DecompositionResult result) async {
    // 默认全选：AI 拆出来的步骤本来就是用户想要的，让用户逐个勾选是白添摩擦。
    // 想删哪一步，取消勾选那一条即可。
    final chosen = <PlanStep>[...result.steps];
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'AI 的拆解思路',
                  style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 6),
                Text(
                  result.thinking.isEmpty ? '（模型没给思路）' : result.thinking,
                  style: TextStyle(
                    fontSize: 13,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: result.steps.map((s) {
                      final checked = chosen.contains(s);
                      return CheckboxListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        value: checked,
                        onChanged: (_) {
                          setSheet(() {
                            if (checked) {
                              chosen.remove(s);
                            } else {
                              chosen.add(s);
                            }
                          });
                        },
                        title: Text(s.title, style: const TextStyle(fontSize: 14)),
                        subtitle: Text(
                          '${s.minutes} 分钟${s.note.isEmpty ? '' : ' · ${s.note}'}',
                          style: const TextStyle(fontSize: 11),
                        ),
                      );
                    }).toList(),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.of(ctx).pop(),
                        child: const Text('取消'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      flex: 2,
                      child: FilledButton(
                        onPressed: chosen.isEmpty
                            ? null
                            : () {
                                for (final s in chosen) {
                                  store.addTask(
                                    goalId: goal.id,
                                    title: s.title,
                                    estMinutes: s.minutes,
                                    note: s.note,
                                  );
                                }
                                Navigator.of(ctx).pop();
                              },
                        child: Text('加入 ${chosen.length} 个步骤'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _addStep(BuildContext context, AppStore store, Goal goal) async {
    final ctrl = TextEditingController();
    final title = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('加一个小步骤'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '小到不可能失败的一步'),
          onSubmitted: (v) => Navigator.of(ctx).pop(v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('添加'),
          ),
        ],
      ),
    );
    if (title != null && title.isNotEmpty) {
      store.addTask(goalId: goal.id, title: title);
    }
  }

  Future<void> _completeStep(
      BuildContext context, AppStore store, Task task) async {
    final result = await showLogSheet(
      context,
      title: task.title,
      estMinutes: task.estMinutes,
      hasPrediction: task.hasPrediction,
    );
    if (result == null) return;
    // 预期从 Task 快照过来（做之前记的），这里只填实际。
    store.completeTask(
      task,
      actMastery: result.actMastery,
      actPleasure: result.actPleasure,
      minutes: result.minutes,
      moodBefore: result.moodBefore,
      moodAfter: result.moodAfter,
    );
  }

  /// 记预期（做之前）。和今日页的「开始做」是同一个弹窗、同一份数据。
  ///
  /// 预期只存在 Task 上 —— 完成弹窗里不再补填（做完再填的是回忆，不是预期）。
  Future<void> _predictStep(
      BuildContext context, AppStore store, Task task) async {
    final r = await showPredictionSheet(context, title: task.title);
    if (r == null) return;
    store.recordPrediction(task, mastery: r.mastery, pleasure: r.pleasure);
  }

  Future<void> _renameStep(
      BuildContext context, AppStore store, Task task) async {
    final ctrl = TextEditingController(text: task.title);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('改一下这一步'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '这一步是什么'),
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
      task.title = name;
      store.updateTask(task);
    }
  }
}

class _StepRow extends StatelessWidget {
  const _StepRow({
    required this.index,
    required this.task,
    required this.onComplete,
    required this.onPredict,
    required this.onSchedule,
    required this.onSkip,
    required this.onRename,
    required this.onCancel,
    required this.onDelete,
    this.readOnly = false,
  });

  final int index;
  final Task task;
  final VoidCallback onComplete;
  final VoidCallback onPredict;
  final VoidCallback onSchedule;
  final VoidCallback onSkip;
  final VoidCallback onRename;
  final VoidCallback onCancel;
  final VoidCallback onDelete;

  /// 目标已结束时，步骤只读（不能打勾、不能改）。
  final bool readOnly;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final log = store.logOfTask(task.id);
    final done = task.isDone;
    final cancelled = task.isCancelled;
    final skipped = task.status == TaskStatus.skipped;

    final Widget leading = done
        ? Icon(Icons.check_circle, color: scheme.primary)
        : cancelled
            ? Icon(Icons.remove_circle_outline, color: scheme.outline)
            : IconButton(
                padding: EdgeInsets.zero,
                onPressed: readOnly ? null : onComplete,
                icon: Icon(Icons.radio_button_unchecked, color: scheme.outline),
              );

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: ListTile(
        leading: SizedBox(width: 26, child: leading),
        title: Text(
          '$index. ${task.title}',
          style: TextStyle(
            fontSize: 14,
            decoration: done || cancelled ? TextDecoration.lineThrough : null,
            color: done || cancelled ? scheme.onSurfaceVariant : scheme.onSurface,
          ),
        ),
        subtitle: Text(
          [
            '${task.estMinutes} 分钟',
            if (task.note.isNotEmpty) task.note,
            if (task.hasPrediction && !done)
              '预期 掌控 ${task.predMastery} / 愉悦 ${task.predPleasure}',
            if (log != null && !log.skipped) '掌控 ${log.actMastery} / 愉悦 ${log.actPleasure}',
            if (skipped) '已跳过（不记分）',
            if (cancelled) '已作废',
          ].join(' · '),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
        trailing: readOnly
            ? null
            : done || cancelled || skipped
                ? IconButton(
                    tooltip: cancelled
                        ? '恢复这一步'
                        : skipped
                            ? '撤销跳过'
                            : '撤销完成',
                    icon: Icon(Icons.undo, size: 18, color: scheme.outline),
                    onPressed: () {
                      task.status = TaskStatus.todo;
                      store.updateTask(task);
                    },
                  )
                : PopupMenuButton<String>(
                    icon: Icon(Icons.more_vert, size: 18, color: scheme.outline),
                    onSelected: (v) {
                      if (v == 'predict') onPredict();
                      if (v == 'today') onSchedule();
                      if (v == 'skip') onSkip();
                      if (v == 'rename') onRename();
                      if (v == 'cancel') onCancel();
                      if (v == 'delete') onDelete();
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'predict',
                        child: Text('记预期（做之前）'),
                      ),
                      PopupMenuItem(value: 'today', child: Text('排到今天')),
                      PopupMenuItem(
                        value: 'skip',
                        child: Text('跳过今天（不记分）'),
                      ),
                      PopupMenuItem(value: 'rename', child: Text('改名')),
                      PopupMenuItem(
                        value: 'cancel',
                        child: Text('作废（计划变了）'),
                      ),
                      PopupMenuItem(value: 'delete', child: Text('删除')),
                    ],
                  ),
      ),
    );
  }
}

/// 已结束目标的结局横幅。
class _EndedBanner extends StatelessWidget {
  const _EndedBanner({required this.goal, required this.onReopen});
  final Goal goal;
  final VoidCallback onReopen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dropped = goal.isDropped;
    final when = goal.endedAt;
    final dateText =
        when == null ? '' : '${when.year}年${when.month}月${when.day}日';

    final lines = <String>[
      if (dropped)
        goal.outcomeNote.isEmpty
            ? '不想做了'
            : '不想做了：${goal.outcomeNote}'
      else ...[
        if (goal.endMastery > 0 || goal.endPleasure > 0)
          '整件事做下来 —— 掌控 ${goal.endMastery} / 愉悦 ${goal.endPleasure}'
        else
          '完成了',
      ],
      if (dateText.isNotEmpty) dateText,
    ];

    return Card(
      elevation: 0,
      color: dropped
          ? scheme.surfaceContainerHighest
          : scheme.primaryContainer.withValues(alpha: 0.6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  dropped ? Icons.pause_circle_outline : Icons.check_circle,
                  size: 20,
                  color: dropped ? scheme.onSurfaceVariant : scheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  dropped ? '这个目标已经放下' : '这个目标完成了',
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
              ],
            ),
            const SizedBox(height: 8),
            for (final line in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 2),
                child: Text(
                  line,
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: onReopen,
                icon: const Icon(Icons.replay, size: 16),
                label: const Text('重新打开'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GoalFinishResult {
  const _GoalFinishResult({required this.mastery, required this.pleasure});

  final int mastery;
  final int pleasure;
}

/// 「我完成了」弹窗。
///
/// 目标级的评分和步骤级是**两个层次**：这里问的是「整件事做下来」的感觉，
/// 所以不复用步骤的 showLogSheet（那个会问「实际耗时」和「预期」，语境不对）。
class _GoalFinishSheet extends StatefulWidget {
  const _GoalFinishSheet({required this.title, required this.hasStepLogs});
  final String title;

  /// 这个目标是否已经有步骤级的记录。
  /// 有的话就不补目标级日志（否则行为配比统计会重复计数）。
  final bool hasStepLogs;

  @override
  State<_GoalFinishSheet> createState() => _GoalFinishSheetState();
}

class _GoalFinishSheetState extends State<_GoalFinishSheet> {
  int _mastery = 3;
  int _pleasure = 3;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '这件事做完了',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                widget.title,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              LabeledSlider(
                label: '掌控感（整件事做下来，我掌控了多少）',
                value: _mastery,
                onChanged: (v) => setState(() => _mastery = v),
                hint: '1 = 几乎没掌控　5 = 很有掌控感',
              ),
              const SizedBox(height: 6),
              LabeledSlider(
                label: '愉悦感（这件事本身让我愉快吗）',
                value: _pleasure,
                onChanged: (v) => setState(() => _pleasure = v),
                hint: '1 = 很不愉快　5 = 很愉快',
              ),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: scheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.info_outline, size: 16, color: scheme.onSurfaceVariant),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.hasStepLogs
                            ? '这个目标已经有步骤记录了，所以这次评分只存在目标上，'
                                '不会再算进「行为配比」—— 不会重复计数。'
                            : '这次没拆步骤，所以这条会算作一次「掌控感行为」，'
                                '出现在回顾页的行为地图里。',
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.5,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(
                        _GoalFinishResult(mastery: _mastery, pleasure: _pleasure),
                      ),
                      child: const Text('记下来'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 「不想做了」弹窗：选一个原因，不评分。
///
/// 措辞上刻意不劝阻 —— BA 不惩罚回避。放弃了也是数据，
/// 「太难了」和「目标变了」给出的建议完全不同，所以要分清。
class _GoalDropSheet extends StatefulWidget {
  const _GoalDropSheet({required this.title});
  final String title;

  @override
  State<_GoalDropSheet> createState() => _GoalDropSheetState();
}

class _GoalDropSheetState extends State<_GoalDropSheet> {
  String _reason = goalDropReasons.first;
  final _otherCtrl = TextEditingController();

  @override
  void dispose() {
    _otherCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isOther = _reason == '别的';

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '不想做了',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                widget.title,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              Text(
                '放下一个目标不是失败。记下原因，以后回顾时能看出模式。',
                style: TextStyle(fontSize: 12, height: 1.5, color: scheme.outline),
              ),
              const SizedBox(height: 12),
              // RadioGroup 是 3.32 之后的新写法：groupValue / onChanged 提到父节点，
              // RadioListTile 本身不再需要（那两个参数已被废弃）。
              RadioGroup<String>(
                groupValue: _reason,
                onChanged: (v) => setState(() => _reason = v ?? _reason),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (final r in goalDropReasons)
                      RadioListTile<String>(
                        value: r,
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(r, style: const TextStyle(fontSize: 14)),
                      ),
                  ],
                ),
              ),
              if (isOther)
                Padding(
                  padding: const EdgeInsets.only(top: 4, bottom: 8),
                  child: TextField(
                    controller: _otherCtrl,
                    autofocus: true,
                    decoration: const InputDecoration(
                      hintText: '想说点什么（可选）',
                      isDense: true,
                    ),
                  ),
                ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(
                        isOther && _otherCtrl.text.trim().isNotEmpty
                            ? '别的：${_otherCtrl.text.trim()}'
                            : _reason,
                      ),
                      child: const Text('放下它'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

Future<void> _newGoal(BuildContext context, AppStore store) async {
  final titleCtrl = TextEditingController();
  final whyCtrl = TextEditingController();
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('新方向'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: titleCtrl,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: '想做的大目标',
              hintText: '例如：投完简历并开始面试',
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: whyCtrl,
            decoration: const InputDecoration(
              labelText: '为什么想做（可选）',
              hintText: '回顾时你会用得上',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('创建'),
        ),
      ],
    ),
  );
  if (ok == true && titleCtrl.text.trim().isNotEmpty) {
    store.addGoal(titleCtrl.text, why: whyCtrl.text);
  }
}
