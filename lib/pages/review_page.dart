// 回顾页：2 张图 + 3 个折叠。
//
// 散点图和睡眠趋势图是这个 App 最有价值的东西 —— 它们是「体检表」：
//   左下（掌控低+愉悦低）= 消耗型行为，回避区
//   右上（掌控高+愉悦高）= 你擅长且愿意做的事
//   点在参考线上方       = 结果比预期好（认知在改变）
//   睡眠效率 85% / 80% 两条线 = CBT-I 的两个阈值
//
// 这一页原来是 8 个区块（最重的一页）。现在：
//   · 删掉 3 个统计框 —— 数字已经在图下面那行说完了
//   · 删掉「预期 vs 实际」卡片 —— 并进散点图那句话
//   · 行为配比检查 / 目标结局 / 记录明细 / AI 洞察 全部折起来（功能一个没删）

import 'package:material_ui/material_ui.dart';

import '../llm.dart';
import '../models.dart';
import '../sleep.dart';
import '../sleep_trend.dart';
import '../store.dart';
import '../widgets.dart';
import 'sleep_page.dart';

class ReviewPage extends StatefulWidget {
  const ReviewPage({super.key});

  @override
  State<ReviewPage> createState() => _ReviewPageState();
}

class _ReviewPageState extends State<ReviewPage> {
  int _days = 7;
  bool _loading = false;
  List<String> _insights = const [];
  String? _insightError;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final now = DateTime.now();
    final from = now.subtract(Duration(days: _days));
    final logs = store.logsBetween(from, now.add(const Duration(days: 1)));
    final scored = logs.where((l) => !l.skipped).toList();

    final masteryAvg = scored.isEmpty
        ? 0.0
        : scored.map((l) => l.actMastery).reduce((a, b) => a + b) / scored.length;
    final pleasureAvg = scored.isEmpty
        ? 0.0
        : scored.map((l) => l.actPleasure).reduce((a, b) => a + b) / scored.length;

    // 预期偏差：填了预期且实际更好的次数
    final withPred = scored
        .where((l) => l.predPleasure > 0 || l.predMastery > 0)
        .toList();
    final betterThanExpected =
        withPred.where((l) => l.pleasureGap + l.masteryGap > 0).length;

    // 掌控感活动占比（BA 配比检查）
    final masteryHeavy = scored.where((l) => l.actMastery >= 4).length;
    final pleasureOnly = scored
        .where((l) => l.actMastery <= 2 && l.actPleasure >= 4)
        .length;

    // 这段时间内结束的目标（按结束时间算，和行为记录同一个窗口）
    final endedGoals = store.endedGoals.where((g) {
      final at = g.endedAt;
      return at != null &&
          at.isAfter(from) &&
          at.isBefore(now.add(const Duration(days: 1)));
    }).toList();
    final goalsDone = endedGoals.where((g) => g.isDone).length;
    final goalsDropped = endedGoals.where((g) => g.isDropped).length;

    // CBT-I 的建议按最近 14 晚算（够长一点，平均值不容易被一晚带偏）
    final advice = analyzeSleep(store.recentSleepEntries(nights: 14));

    return Scaffold(
      appBar: AppBar(
        title: const Text('回顾'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(46),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SegmentedButton<int>(
              segments: const [
                ButtonSegment(value: 7, label: Text('7 天')),
                ButtonSegment(value: 30, label: Text('30 天')),
                ButtonSegment(value: 90, label: Text('全部')),
              ],
              selected: {_days == 90 ? 0 : _days},
              onSelectionChanged: (s) {
                final v = s.first;
                setState(() => _days = v == 0 ? 90 : v);
              },
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          // 图 1：掌控感 × 愉悦感
          _ScatterCard(
            scored: scored,
            masteryAvg: masteryAvg,
            pleasureAvg: pleasureAvg,
            withPrediction: withPred.length,
            better: betterThanExpected,
          ),
          const SizedBox(height: 14),

          // 图 2：睡眠趋势（也是睡眠页的入口 —— 睡眠从 Tab 降级成入口）
          _SleepCard(
            advice: advice,
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute(builder: (_) => const SleepPage()),
            ),
          ),
          const SizedBox(height: 6),

          if (scored.isNotEmpty)
            FoldSection(
              title: '行为配比检查',
              children: [
                _RatioBlock(
                  scored: scored.length,
                  masteryHeavy: masteryHeavy,
                  pleasureOnly: pleasureOnly,
                ),
              ],
            ),

          FoldSection(
            title: '目标：完成 $goalsDone · 放下 $goalsDropped',
            children: [
              if (endedGoals.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '这段时间没有结束的目标。完成或放下一个目标后，'
                    '这里会显示结局和放下的原因分布 —— 放弃的原因也是数据。',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.6,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                _GoalReviewCard(goals: endedGoals),
            ],
          ),

          FoldSection(
            title: '记录明细（${logs.length} 条）',
            children: [
              if (logs.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    '这段时间还没有记录。',
                    style: TextStyle(
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ),
                )
              else
                ...logs.take(50).map((l) => _LogTile(log: l)),
            ],
          ),

          // AI 洞察是高级功能：开关打开才出现（默认关）
          if (store.features.insights)
            FoldSection(
              title: '让 AI 读一遍这段时间的记录',
              children: [
                OutlinedButton.icon(
                  onPressed: _loading ? null : () => _runInsights(store, logs),
                  icon: _loading
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.auto_awesome),
                  label: Text(_loading ? 'AI 正在看你的数据…' : '开始读'),
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                  ),
                ),
                if (_insightError != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _insightError!,
                    style: TextStyle(
                      fontSize: 11,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
                if (_insights.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  _InsightsCard(insights: _insights),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Future<void> _runInsights(AppStore store, List<ActivityLog> logs) async {
    setState(() {
      _loading = true;
      _insightError = null;
    });
    try {
      final out = await LlmClient().reviewInsights(
        profile: store.defaultProfile,
        logs: logs.where((l) => !l.skipped).toList(),
        days: _days,
      );
      if (!mounted) return;
      setState(() {
        _loading = false;
        _insights = out;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _insightError = e.toString();
      });
    }
  }
}

/// 图 1：掌控感 × 愉悦感散点图 + 两行说明。
///
/// 「预期 vs 实际」那张卡片并进了第二行：数字和结论都在图下面。
class _ScatterCard extends StatelessWidget {
  const _ScatterCard({
    required this.scored,
    required this.masteryAvg,
    required this.pleasureAvg,
    required this.withPrediction,
    required this.better,
  });

  final List<ActivityLog> scored;
  final double masteryAvg;
  final double pleasureAvg;
  final int withPrediction;
  final int better;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final empty = scored.isEmpty;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 14, 14, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: Text(
                '掌控感 × 愉悦感',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                '点的大小 = 耗时。高亮 = 实际比预期好。',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 6),
            if (empty)
              // 空态给引导，不留白
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 30, horizontal: 8),
                child: Center(
                  child: Text(
                    '还没有记录。\n做一件事并记下掌控感 / 愉悦感，这里就会长出你的行为地图。',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.6,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else ...[
              ScatterChart(logs: scored),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  '${scored.length} 次 · 掌控 ${masteryAvg.toStringAsFixed(1)} · 愉悦 ${pleasureAvg.toStringAsFixed(1)}',
                  style: const TextStyle(fontSize: 12),
                ),
              ),
              const SizedBox(height: 2),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: Text(
                  _gapLine(),
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// 「预期 vs 实际」并进散点图这句话。
  String _gapLine() {
    if (withPrediction == 0) {
      return '还没有记过预期 —— 做之前点「开始做」，这里就能看出实际是不是比你想的更好。';
    }
    final head = withPrediction == scored.length
        ? '其中 $better 次比你想的更好'
        : '记了预期的 $withPrediction 次里，$better 次比你想的更好';
    if (better >= 3) {
      return '$head。这不是巧合 —— 你对「要做的事」的预期在系统性地偏低，事实比你想的更好。';
    }
    return head;
  }
}

/// 图 2：睡眠趋势 + 一行结论。点整张卡片进睡眠页。
class _SleepCard extends StatelessWidget {
  const _SleepCard({required this.advice, required this.onTap});

  final CbtiAdvice advice;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Row(
                  children: [
                    Icon(Icons.bedtime_outlined, size: 16, color: scheme.primary),
                    const SizedBox(width: 6),
                    const Text(
                      '睡眠',
                      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                    const Spacer(),
                    Text(
                      '全部',
                      style: TextStyle(fontSize: 11, color: scheme.primary),
                    ),
                    Icon(Icons.chevron_right, size: 16, color: scheme.primary),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              const SleepTrendChart(height: 170),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Text(
                  sleepCaption(advice),
                  style: const TextStyle(fontSize: 12),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 行为配比检查（折在「▸ 行为配比检查」里）。
///
/// BA 强调「每天至少一个掌控感活动 + 一个愉悦感活动」，所以这里会显式
/// 提示掌控感活动是否缺失 —— 只盯着愉悦感，App 会变成新的回避工具。
class _RatioBlock extends StatelessWidget {
  const _RatioBlock({
    required this.scored,
    required this.masteryHeavy,
    required this.pleasureOnly,
  });

  final int scored;
  final int masteryHeavy;
  final int pleasureOnly;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _RatioLine(
            label: '掌控感活动（掌控 ≥ 4）',
            value: masteryHeavy,
            total: scored,
            color: scheme.primary,
          ),
          const SizedBox(height: 8),
          _RatioLine(
            label: '纯愉悦活动（掌控 ≤ 2 且愉悦 ≥ 4）',
            value: pleasureOnly,
            total: scored,
            color: scheme.tertiary,
          ),
          const SizedBox(height: 10),
          Text(
            masteryHeavy == 0
                ? '这段时间没有任何掌控感活动。BA 要求每天至少一个掌控感活动——不然你只是在用「舒服」换「不做事」。'
                : pleasureOnly > masteryHeavy
                    ? '纯愉悦活动比掌控感活动还多。当心：你可能在用低阻力的愉快活动回避真正想做的事。'
                    : '配比还算健康——掌控感活动没有明显缺席。',
            style: TextStyle(
              fontSize: 11,
              height: 1.5,
              color: scheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }
}

class _InsightsCard extends StatelessWidget {
  const _InsightsCard({required this.insights});

  final List<String> insights;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.tertiaryContainer.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final i in insights)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('· ',
                        style: TextStyle(color: scheme.onTertiaryContainer)),
                    Expanded(
                      child: Text(
                        i,
                        style: TextStyle(
                          fontSize: 12,
                          height: 1.6,
                          color: scheme.onTertiaryContainer,
                        ),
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
}

class _StatBox extends StatelessWidget {
  const _StatBox({required this.label, required this.value, required this.unit});
  final String label;
  final String value;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Card(
        elevation: 0,
        margin: const EdgeInsets.only(right: 8),
        color: scheme.surfaceContainerLow,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
          child: Column(
            children: [
              Text(
                label,
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 4),
              RichText(
                text: TextSpan(
                  children: [
                    TextSpan(
                      text: value,
                      style: TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w700,
                        color: scheme.onSurface,
                      ),
                    ),
                    TextSpan(
                      text: ' $unit',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 目标层的回顾：完成了几个、放下几个、为什么放下。
///
/// 这一层以前完全不存在 —— 目标完成后除了归档什么反馈都没有，
/// 所以「我到底把想做的事做成了多少」这个问题 App 从来没回答过。
class _GoalReviewCard extends StatelessWidget {
  const _GoalReviewCard({required this.goals});
  final List<Goal> goals;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final done = goals.where((g) => g.isDone).toList();
    final dropped = goals.where((g) => g.isDropped).toList();

    // 目标级的掌控感（只算填了的）
    final rated = done.where((g) => g.endMastery > 0).toList();
    final masteryAvg = rated.isEmpty
        ? 0.0
        : rated.map((g) => g.endMastery).reduce((a, b) => a + b) / rated.length;

    // 放弃原因分布：按「别的：xxx」的前缀归并，不然一条一个桶看不出模式
    final reasons = <String, int>{};
    for (final g in dropped) {
      final r = g.outcomeNote.isEmpty ? '没记原因' : _baseReason(g.outcomeNote);
      reasons[r] = (reasons[r] ?? 0) + 1;
    }
    final sortedReasons = reasons.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _StatBox(label: '完成', value: '${done.length}', unit: '个'),
              _StatBox(label: '放下', value: '${dropped.length}', unit: '个'),
              _StatBox(
                label: '目标掌控感',
                value: rated.isEmpty ? '—' : masteryAvg.toStringAsFixed(1),
                unit: rated.isEmpty ? '' : '/5',
              ),
            ],
          ),
          if (sortedReasons.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              '放下的原因',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: scheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 6),
            for (final e in sortedReasons)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: _RatioLine(
                  label: e.key,
                  value: e.value,
                  total: dropped.length,
                  color: scheme.outline,
                ),
              ),
            const SizedBox(height: 4),
            Text(
              _reasonInsight(sortedReasons),
              style: TextStyle(
                fontSize: 11,
                height: 1.6,
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
          if (done.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (final g in done.take(5))
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Row(
                  children: [
                    Icon(Icons.check_circle, size: 13, color: scheme.primary),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        g.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 12),
                      ),
                    ),
                    if (g.endMastery > 0)
                      Text(
                        '掌控 ${g.endMastery}',
                        style: TextStyle(
                          fontSize: 10,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }

  /// 「别的：具体说明」归并成「别的」，否则每个自定义说明自成一桶，看不出模式。
  static String _baseReason(String raw) {
    final i = raw.indexOf('：');
    return i > 0 ? raw.substring(0, i) : raw;
  }

  /// 按最常见的原因给一句有针对性的建议 —— 「太难了」和「目标变了」完全不同。
  static String _reasonInsight(List<MapEntry<String, int>> sorted) {
    final top = sorted.first;
    if (top.value < 2) {
      return '放下的原因还太分散，攒够几次才能看出模式。';
    }
    switch (top.key) {
      case '太难了':
        return '「太难了」出现得最多 —— 这通常不是懒，是目标定得太大。'
            '下次定目标时先拆一步小到不可能失败的动作，做完再谈下一步。';
      case '目标变了':
        return '「目标变了」最多 —— 说明你在不断校准方向，这是好事。'
            '放下旧目标是把精力腾出来，不是失败。';
      case '不想面对':
        return '「不想面对」最多 —— 这正是 BA 要处理的东西。'
            '把那个目标拆到「只做 2 分钟」的程度，先动起来，状态会跟着变。';
      case '没时间':
        return '「没时间」最多 —— 时间挤不出来，多半是这件事排不进优先级。'
            '值得问一句：它真的是现在的目标吗？';
      default:
        return '「${top.key}」是最常见的放下原因。';
    }
  }
}

class _RatioLine extends StatelessWidget {
  const _RatioLine({
    required this.label,
    required this.value,
    required this.total,
    required this.color,
  });

  final String label;
  final int value;
  final int total;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ratio = total == 0 ? 0.0 : value / total;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(label, style: const TextStyle(fontSize: 11)),
            ),
            Text(
              '$value / $total',
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: color,
              ),
            ),
          ],
        ),
        const SizedBox(height: 4),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: ratio,
            minHeight: 5,
            color: color,
            backgroundColor: scheme.surfaceContainerHighest,
          ),
        ),
      ],
    );
  }
}

class _LogTile extends StatelessWidget {
  const _LogTile({required this.log});
  final ActivityLog log;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final gap = log.pleasureGap + log.masteryGap;
    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 6),
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      child: ListTile(
        dense: true,
        leading: Icon(
          log.skipped ? Icons.skip_next : Icons.bolt,
          size: 18,
          color: log.skipped ? scheme.outline : scheme.tertiary,
        ),
        title: Text(log.title, style: const TextStyle(fontSize: 13)),
        subtitle: Text(
          '${log.doneAt.month}/${log.doneAt.day}'
          '${log.minutes > 0 ? ' · ${log.minutes} 分钟' : ''}'
          '${log.predPleasure > 0 ? ' · 预期${log.predPleasure}/${log.predMastery}→实际${log.actPleasure}/${log.actMastery}' : ''}',
          style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
        ),
        trailing: log.skipped
            ? Text('跳过', style: TextStyle(fontSize: 11, color: scheme.outline))
            : Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (log.predPleasure > 0 || log.predMastery > 0)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: Text(
                        gap > 0 ? '+$gap' : '$gap',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: gap > 0 ? scheme.tertiary : scheme.outline,
                        ),
                      ),
                    ),
                  ScorePair(mastery: log.actMastery, pleasure: log.actPleasure),
                ],
              ),
      ),
    );
  }
}
