// CBT-I（失眠认知行为治疗）的计算与建议。
//
// CBT-I 的核心不是"放松"，而是**调节睡眠窗口**：
// 躺在床上清醒着越久，越会把床和清醒绑定起来（这是失眠的维持机制）。
// 所以要按睡眠效率来调整在床时间：
//
//   睡眠效率 = 总睡眠时间 / 卧床时间
//   ≥85%  → 窗口够用，可以提前 15 分钟上床（往「睡得够」的方向扩）
//   80~85%→ 维持不动
//   <80%  → 睡不实，把上床时间推迟 15 分钟（先把效率拉回来）
//
// 睡眠窗口 = 最近平均总睡眠时间 + 30 分钟缓冲。
//
// 另一个核心是**刺激控制**：睡不着就起床离开卧室，困了再回床上。
// 判据：入睡潜伏期 > 30 分钟，或夜间清醒 > 30 分钟。

import 'models.dart';

/// 一晚的睡眠窗口安排。
class SleepWindow {
  const SleepWindow({
    required this.bedtime,
    required this.waketime,
    required this.totalMinutes,
  });

  final DateTime bedtime;
  final DateTime waketime;
  final int totalMinutes;
}

/// CBT-I 分析结果。
class CbtiAdvice {
  const CbtiAdvice({
    required this.nightsCount,
    required this.avgEfficiency,
    required this.avgTotalSleepMinutes,
    required this.avgSleepOnsetMinutes,
    required this.avgWasoMinutes,
    required this.avgScreenMinutes,
    required this.offsetMinutes,
    required this.window,
    required this.notes,
  });

  /// 参与统计的有效夜晚数。
  final int nightsCount;

  /// 平均睡眠效率（%）。
  final double avgEfficiency;

  /// 平均总睡眠时间（分钟）。
  final int avgTotalSleepMinutes;

  /// 平均入睡潜伏期（分钟）。没记录入睡时间的夜晚不参与这个平均。
  final int avgSleepOnsetMinutes;

  /// 平均夜间清醒时长（分钟）。
  final int avgWasoMinutes;

  /// 平均睡前屏幕时间（分钟）。
  final int avgScreenMinutes;

  /// 建议的睡眠窗口调整量（分钟）。
  /// 负数 = 提前上床，正数 = 推迟上床，0 = 维持。
  final int offsetMinutes;

  /// 建议的睡眠窗口。
  final SleepWindow? window;

  /// 其它需要注意的点（刺激控制、咖啡因、屏幕时间等）。
  final List<String> notes;

  /// 数据够不够给建议。少于 3 晚就只是看看趋势，不该下结论。
  bool get hasEnoughData => nightsCount >= 3;

  /// 效率高到可以扩窗口。
  bool get canExpand => avgEfficiency >= 85;

  /// 效率低到该收窗口。
  bool get shouldShrink => avgEfficiency < 80;

  String get summary {
    if (!hasEnoughData) {
      return '还差 ${3 - nightsCount} 晚有效记录。先记满 3 晚，再谈调整。';
    }
    if (canExpand) {
      return '平均睡眠效率 ${avgEfficiency.round()}%，睡得够实。可以把上床时间提前 15 分钟。';
    }
    if (shouldShrink) {
      return '平均睡眠效率 ${avgEfficiency.round()}%，躺下但没睡着。把上床时间推迟 15 分钟。';
    }
    return '平均睡眠效率 ${avgEfficiency.round()}%，先维持现在的上床时间，别急着动。';
  }
}

/// 至少要几晚才给建议。
const int kCbtiMinNights = 3;

/// 调整步长（分钟）。临床常规是 15 分钟。
const int kCbtiStepMinutes = 15;

/// 睡眠窗口的缓冲（分钟）。
const int kCbtiBufferMinutes = 30;

/// 把 DateTime 变成 HH:mm。
String hhmm(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// 把分钟数变成「7 小时 30 分」这样的中文。
String durationText(int minutes) {
  if (minutes < 60) return '$minutes 分钟';
  final h = minutes ~/ 60;
  final m = minutes % 60;
  return m == 0 ? '$h 小时' : '$h 小时 $m 分';
}

/// 算最近若干晚的 CBT-I 指标与建议。
///
/// [entries] 按日期倒序传（AppStore.sleepEntries 就是这个顺序）。
CbtiAdvice analyzeSleep(List<SleepEntry> entries) {
  final valid = entries.where((e) => e.timeInBedMinutes > 0).toList();
  if (valid.isEmpty) {
    return const CbtiAdvice(
      nightsCount: 0,
      avgEfficiency: 0,
      avgTotalSleepMinutes: 0,
      avgSleepOnsetMinutes: 0,
      avgWasoMinutes: 0,
      avgScreenMinutes: 0,
      offsetMinutes: 0,
      window: null,
      notes: [],
    );
  }

  final n = valid.length;
  double sumEff = 0;
  int sumTst = 0;
  int sumWaso = 0;
  int sumScreen = 0;
  final sols = <int>[];

  for (final e in valid) {
    sumEff += e.sleepEfficiency;
    sumTst += e.totalSleepMinutes;
    sumWaso += e.wasoMinutes;
    sumScreen += e.screenMinutes;
    final sol = e.sleepOnsetMinutes;
    if (sol != null) sols.add(sol);
  }

  final avgEff = sumEff / n;
  final avgTst = sumTst ~/ n;
  final avgWaso = sumWaso ~/ n;
  final avgScreen = sumScreen ~/ n;
  final avgSol = sols.isEmpty ? 0 : (sols.reduce((a, b) => a + b) ~/ sols.length);

  int offset = 0;
  if (n >= kCbtiMinNights) {
    if (avgEff >= 85) {
      offset = -kCbtiStepMinutes;
    } else if (avgEff < 80) {
      offset = kCbtiStepMinutes;
    }
  }

  // 建议的睡眠窗口：以最近一晚的上床时间为锚点，往前/往后挪 offset，
  // 长度 = 平均总睡眠时间 + 缓冲。
  SleepWindow? window;
  if (n >= kCbtiMinNights) {
    final anchor = valid.first;
    final length = avgTst + kCbtiBufferMinutes;
    final bed = anchor.bedTime.add(Duration(minutes: offset));
    final wake = bed.add(Duration(minutes: length));
    window = SleepWindow(bedtime: bed, waketime: wake, totalMinutes: length);
  }

  final notes = <String>[];

  // 刺激控制：躺着睡不着就起来。这是最重要的一条，效率低时先做这个。
  if (avgSol > 30) {
    notes.add('入睡平均要 ${durationText(avgSol)}。超过 30 分钟还醒着就起床离开卧室，困了再回来。');
  }
  if (avgWaso > 30) {
    notes.add('夜里平均清醒 ${durationText(avgWaso)}。醒了就起床上厕所，然后回床上，别看手机。');
  }
  if (avgScreen > 30) {
    notes.add('睡前看屏幕平均 ${durationText(avgScreen)}。试试提前一小时放下。');
  }
  if (valid.any((e) => e.caffeine)) {
    notes.add('有记录显示当天喝了咖啡因。下午两点后就别喝了。');
  }
  if (valid.any((e) => e.alcohol)) {
    notes.add('有记录显示当天喝了酒。酒精会压深睡眠、也让人后半夜容易醒。');
  }
  if (valid.any((e) => e.napMinutes > 30)) {
    notes.add('有记录显示白天睡过觉。白天小睡别超过 30 分钟，否则晚上更难睡。');
  }
  if (notes.isEmpty && n >= kCbtiMinNights) {
    notes.add('目前没有明显的睡眠卫生问题，继续保持这个作息记满 1~2 周再评估。');
  }

  return CbtiAdvice(
    nightsCount: n,
    avgEfficiency: avgEff,
    avgTotalSleepMinutes: avgTst,
    avgSleepOnsetMinutes: avgSol,
    avgWasoMinutes: avgWaso,
    avgScreenMinutes: avgScreen,
    offsetMinutes: offset,
    window: window,
    notes: notes,
  );
}
