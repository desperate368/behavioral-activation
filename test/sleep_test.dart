// CBT-I 睡眠计算与建议的单元测试。
//
// 这里测的是**算法**（睡眠效率、潜伏期、跨夜、窗口调整规则），
// 不是 UI。算法错了整个模块就没意义，所以单独测。

import 'package:flutter_test/flutter_test.dart';

import 'package:ba_app/models.dart';
import 'package:ba_app/sleep.dart';

/// 造一晚记录。上床 23:00，起床 07:00 是跨夜。
SleepEntry entry({
  String id = 's1',
  int bedHour = 23,
  int bedMinute = 0,
  int? onsetHour,
  int? onsetMinute,
  int wakeHour = 7,
  int wakeMinute = 0,
  int waso = 0,
  int awakenings = 0,
  int screen = 0,
  int daysAgo = 0,
}) {
  final wake = DateTime(2026, 12, 5 - daysAgo, wakeHour, wakeMinute);
  final bed = DateTime(2026, 12, 4 - daysAgo, bedHour, bedMinute);
  final onset = onsetHour == null
      ? null
      : DateTime(2026, 12, 4 - daysAgo, onsetHour, onsetMinute ?? 0);
  return SleepEntry(
    id: id,
    date: DateTime(2026, 12, 5 - daysAgo),
    bedTime: bed,
    lightsOut: bed,
    sleepOnset: onset,
    finalWake: wake,
    wasoMinutes: waso,
    awakenings: awakenings,
    screenMinutes: screen,
  );
}

void main() {
  group('一晚的计算', () {
    test('跨夜：23:00 上床 07:00 起床 = 卧床 480 分钟', () {
      final e = entry();
      expect(e.timeInBedMinutes, 480);
    });

    test('入睡潜伏期 = 关灯到睡着', () {
      final e = entry(onsetHour: 23, onsetMinute: 30);
      expect(e.sleepOnsetMinutes, 30);
    });

    test('没填入睡时间就算不出潜伏期（返回 null，而不是假装是 0）', () {
      expect(entry().sleepOnsetMinutes, isNull);
    });

    test('总睡眠时间 = 卧床 - 潜伏期 - 夜里清醒', () {
      final e = entry(onsetHour: 23, onsetMinute: 30, waso: 30);
      expect(e.totalSleepMinutes, 480 - 30 - 30);
    });

    test('睡眠效率 = 总睡眠 / 卧床', () {
      final e = entry(onsetHour: 23, onsetMinute: 30, waso: 30);
      expect(e.sleepEfficiency, closeTo(87.5, 0.01));
    });

    test('夜里清醒超过卧床时间时不会算出负数', () {
      final e = entry(waso: 900);
      expect(e.totalSleepMinutes, 0);
      expect(e.sleepEfficiency, 0);
    });

    test('关灯时间早于上床时间时，按上床时间算潜伏期（不变式兜底）', () {
      // 脏数据：关灯 23:00 比上床 23:12 还早
      final e = SleepEntry(
        id: 'dirty',
        date: DateTime(2026, 12, 5),
        bedTime: DateTime(2026, 12, 4, 23, 12),
        lightsOut: DateTime(2026, 12, 4, 23, 0),
        sleepOnset: DateTime(2026, 12, 4, 23, 12),
        finalWake: DateTime(2026, 12, 5, 7, 5),
      );
      expect(e.effectiveLightsOut!.hour, 23);
      expect(e.effectiveLightsOut!.minute, 12);
      expect(e.sleepOnsetMinutes, 0, reason: '潜伏期不能是负数或离谱的值');
    });
  });

  group('CBT-I 窗口调整规则', () {
    test('没有记录时不建议', () {
      final a = analyzeSleep([]);
      expect(a.nightsCount, 0);
      expect(a.hasEnoughData, isFalse);
      expect(a.window, isNull);
    });

    test('少于 3 晚不给调整建议（宁可少说也不要瞎说）', () {
      final a = analyzeSleep([entry(id: 'a'), entry(id: 'b', daysAgo: 1)]);
      expect(a.nightsCount, 2);
      expect(a.hasEnoughData, isFalse);
      expect(a.offsetMinutes, 0);
      expect(a.window, isNull);
    });

    test('效率 ≥ 85% → 建议提前 15 分钟上床', () {
      // 23:00-07:00 卧床 480，入睡用时 20，夜里清醒 20 → 效率 91.7%
      final list = [
        for (var i = 0; i < 3; i++)
          entry(id: 'e$i', onsetHour: 23, onsetMinute: 20, waso: 20, daysAgo: i),
      ];
      final a = analyzeSleep(list);
      expect(a.hasEnoughData, isTrue);
      expect(a.canExpand, isTrue);
      expect(a.offsetMinutes, -15);
      expect(a.window, isNotNull);
    });

    test('效率 < 80% → 建议推迟 15 分钟上床', () {
      // 卧床 480，入睡用时 90，夜里清醒 60 → 效率 68.75%
      final list = [
        for (var i = 0; i < 3; i++)
          entry(
              id: 'e$i',
              onsetHour: 0,
              onsetMinute: 30,
              waso: 60,
              daysAgo: i),
      ];
      final a = analyzeSleep(list);
      expect(a.shouldShrink, isTrue);
      expect(a.offsetMinutes, 15);
    });

    test('效率 80~85% → 维持不动', () {
      // 卧床 480，入睡 40，夜里清醒 40 → 效率 83.3%
      final list = [
        for (var i = 0; i < 3; i++)
          entry(
              id: 'e$i',
              onsetHour: 23,
              onsetMinute: 40,
              waso: 40,
              daysAgo: i),
      ];
      final a = analyzeSleep(list);
      expect(a.offsetMinutes, 0);
      expect(a.canExpand, isFalse);
      expect(a.shouldShrink, isFalse);
    });

    test('睡眠窗口长度 = 平均总睡眠时间 + 30 分钟缓冲', () {
      final list = [
        for (var i = 0; i < 3; i++)
          entry(id: 'e$i', onsetHour: 23, onsetMinute: 20, waso: 20, daysAgo: i),
      ];
      final a = analyzeSleep(list);
      // 每晚 TST = 480 - 20 - 20 = 440，+30 = 470
      expect(a.avgTotalSleepMinutes, 440);
      expect(a.window!.totalMinutes, 470);
    });

    test('潜伏期超 30 分钟会给刺激控制的提醒', () {
      final list = [
        for (var i = 0; i < 3; i++)
          entry(
              id: 'e$i',
              onsetHour: 0,
              onsetMinute: 45,
              waso: 10,
              daysAgo: i),
      ];
      final a = analyzeSleep(list);
      expect(a.notes.any((n) => n.contains('离开卧室')), isTrue);
    });
  });

  group('格式化', () {
    test('分钟数转成「7 小时 30 分」', () {
      expect(durationText(450), '7 小时 30 分');
      expect(durationText(60), '1 小时');
      expect(durationText(45), '45 分钟');
    });

    test('时间转成 HH:mm', () {
      expect(hhmm(DateTime(2026, 12, 5, 23, 5)), '23:05');
    });
  });
}
