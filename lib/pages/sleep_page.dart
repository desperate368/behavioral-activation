// 睡眠日记页：CBT-I 建议 + 趋势图 + 日记列表。
//
// 这一页的重点不是「记得全」，而是「知道下一步往哪调」。
// CBT-I 只认睡眠效率这一个数：
//   ≥85%    睡得实 → 上床时间提前 15 分钟
//   80~85%        → 维持，先别乱动
//   <80%    躺着很久没睡着 → 上床时间推迟 15 分钟
//
// 所以「建议卡片」放最上面，趋势图把 85% / 80% 两条参考线画出来当锚点，
// 让用户一眼看出自己是「睡不实」还是「睡得少」。

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../sleep.dart';
import '../sleep_trend.dart';
import '../store.dart';
import 'sleep_entry_page.dart';

/// 睡眠日记主页。
class SleepPage extends StatelessWidget {
  const SleepPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final entries = store.sleepEntries;
    // CBT-I 的建议按最近 14 晚算（够长一点，平均值不容易被一晚带偏）。
    final advice = analyzeSleep(store.recentSleepEntries(nights: 14));

    return Scaffold(
      appBar: AppBar(
        title: const Text('睡眠日记'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(30),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                'CBT-I：按睡眠效率调整作息',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        // 和「方向」页的 FAB 区分开：HomeShell 用 IndexedStack 留着所有 Tab，
        // 不给 tag 的话推新页面的过渡动画里两个 FAB 的 hero tag 会撞。
        heroTag: 'sleep_fab',
        onPressed: () => _openEntry(context),
        child: const Icon(Icons.add),
      ),
      body: entries.isEmpty
          ? _SleepEmpty(onTap: () => _openEntry(context))
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              children: [
                _AdviceCard(advice: advice),
                const SizedBox(height: 14),
                const SleepTrendCard(),
                const SizedBox(height: 18),
                Row(
                  children: [
                    const Text(
                      '睡眠日记',
                      style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      '${entries.length}',
                      style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ...entries.map(
                  (e) => _SleepRow(
                    entry: e,
                    onTap: () => _openEntry(context, e),
                  ),
                ),
              ],
            ),
    );
  }

  /// 打开新建 / 编辑日记页。
  void _openEntry(BuildContext context, [SleepEntry? entry]) {
    Navigator.of(context).push(
      MaterialPageRoute(builder: (_) => SleepEntryPage(entry: entry)),
    );
  }
}

/// 睡眠效率配色：≥85% 好、80~85% 一般、<80% 偏低。
Color _effColor(BuildContext context, double eff) {
  final scheme = Theme.of(context).colorScheme;
  if (eff >= 85) return scheme.primary;
  if (eff >= 80) return scheme.tertiary;
  return scheme.error;
}

// ---------------------------------------------------------------------------
// CBT-I 建议卡片
// ---------------------------------------------------------------------------

class _AdviceCard extends StatelessWidget {
  const _AdviceCard({required this.advice});

  final CbtiAdvice advice;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final muted = scheme.onPrimaryContainer.withValues(alpha: 0.75);
    final hasData = advice.nightsCount > 0;
    final effColor = _effColor(context, advice.avgEfficiency);

    return Card(
      elevation: 0,
      color: scheme.primaryContainer.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  Icons.bedtime_outlined,
                  size: 18,
                  color: scheme.onPrimaryContainer,
                ),
                const SizedBox(width: 6),
                const Text(
                  'CBT-I 建议',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  '最近 ${advice.nightsCount} 晚',
                  style: TextStyle(fontSize: 11, color: muted),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // 三个关键数字
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _AdviceStat(
                  label: '平均睡眠效率',
                  value: hasData ? '${advice.avgEfficiency.round()}%' : '—',
                  color: hasData ? effColor : null,
                ),
                _AdviceStat(
                  label: '平均睡着时长',
                  value: hasData ? durationText(advice.avgTotalSleepMinutes) : '—',
                ),
                _AdviceStat(
                  label: '平均入睡用时',
                  value: hasData && advice.avgSleepOnsetMinutes > 0
                      ? durationText(advice.avgSleepOnsetMinutes)
                      : '—',
                ),
              ],
            ),
            const SizedBox(height: 12),

            Text(
              advice.summary,
              style: TextStyle(
                fontSize: 13,
                height: 1.5,
                fontWeight: FontWeight.w600,
                color: scheme.onPrimaryContainer,
              ),
            ),

            // 建议睡眠窗口（数据够了才会给）
            if (advice.window != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: scheme.surface.withValues(alpha: 0.7),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(Icons.schedule, size: 16, color: scheme.primary),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '${hhmm(advice.window!.bedtime)} → ${hhmm(advice.window!.waketime)}',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: scheme.onSurface,
                        ),
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: scheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        _offsetLabel(advice.offsetMinutes),
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: scheme.primary,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            // 数据不够就明说还差几晚，不给调整建议
            if (!advice.hasEnoughData) ...[
              const SizedBox(height: 10),
              Row(
                children: [
                  Icon(Icons.hourglass_bottom, size: 14, color: muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      advice.nightsCount == 0
                          ? '还没有有效记录，先记一晚试试。'
                          : '还差 ${kCbtiMinNights - advice.nightsCount} 晚，再谈怎么调。',
                      style: TextStyle(fontSize: 11, color: muted),
                    ),
                  ),
                ],
              ),
            ],

            // 其它要注意的点
            if (advice.hasEnoughData && advice.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final n in advice.notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.lightbulb_outline,
                        size: 14,
                        color: scheme.onPrimaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          n,
                          style: TextStyle(
                            fontSize: 12,
                            height: 1.5,
                            color: scheme.onPrimaryContainer,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// 上床时间该怎么挪。
  String _offsetLabel(int offset) {
    if (offset < 0) return '提前 ${-offset} 分钟上床';
    if (offset > 0) return '推迟 $offset 分钟上床';
    return '维持现在的上床时间';
  }
}

/// 建议卡片里的一个小数字。
class _AdviceStat extends StatelessWidget {
  const _AdviceStat({required this.label, required this.value, this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 11,
              color: scheme.onPrimaryContainer.withValues(alpha: 0.75),
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 2,
            style: TextStyle(
              fontSize: 15,
              height: 1.3,
              fontWeight: FontWeight.w700,
              color: color ?? scheme.onPrimaryContainer,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 日记列表
// ---------------------------------------------------------------------------

/// 一晚睡眠日记的一行。
class _SleepRow extends StatelessWidget {
  const _SleepRow({required this.entry, required this.onTap});

  final SleepEntry entry;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final eff = entry.sleepEfficiency;
    final color = _effColor(context, eff);
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final isToday =
        entry.date.year == today.year &&
        entry.date.month == today.month &&
        entry.date.day == today.day;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 8),
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${entry.date.month}月${entry.date.day}日'
                      '${isToday ? '（今天）' : ''}',
                      style: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '${hhmm(entry.bedTime)} 上床 → ${hhmm(entry.finalWake)} 起床',
                      style: TextStyle(
                        fontSize: 12,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      '卧床 ${durationText(entry.timeInBedMinutes)}'
                      ' · 醒 ${entry.awakenings} 次'
                      ' · 清醒 ${entry.wasoMinutes} 分钟',
                      style: TextStyle(
                        fontSize: 11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${eff.round()}%',
                    style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                      color: color,
                    ),
                  ),
                  Text(
                    '睡眠效率',
                    style: TextStyle(
                      fontSize: 10,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
              Icon(Icons.chevron_right, size: 18, color: scheme.outline),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 空状态
// ---------------------------------------------------------------------------

class _SleepEmpty extends StatelessWidget {
  const _SleepEmpty({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.bedtime_outlined, size: 64, color: scheme.outlineVariant),
            const SizedBox(height: 12),
            Text(
              '还没有睡眠日记',
              style: TextStyle(fontSize: 16, color: scheme.onSurfaceVariant),
            ),
            const SizedBox(height: 6),
            Text(
              '记下昨晚几点睡的，几点醒的',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: scheme.outline),
            ),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: onTap,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('记一晚'),
            ),
          ],
        ),
      ),
    );
  }
}
