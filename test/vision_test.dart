// 读图导入的单元测试。
//
// 这里测的是**换算算法**——手表报告的数字和 App 的公式不是一回事，
// 换算错了睡眠效率就会虚高，CBT-I 建议的方向会整个反过来。
//
// 用的是真实例子：手表说 23:12 入睡、07:05 起床、总睡眠 375 分、夜醒 25 分。

import 'package:flutter_test/flutter_test.dart';

import 'package:ba_app/models.dart';
import 'package:ba_app/vision.dart';

/// 2026-12-05（今天）。
final _today = DateTime(2026, 12, 5);

void main() {
  group('解析模型返回的 JSON', () {
    test('正常的一份报告', () {
      final draft = draftFromJson({
        'sleepDate': '12月4日',
        'bedTime': null,
        'sleepOnset': '23:12',
        'finalWake': '07:05',
        'totalSleepMinutes': 375,
        'awakenings': 2,
        'wasoMinutes': 25,
        'screenMinutes': null,
        'caffeine': false,
        'alcohol': false,
      }, _today);

      expect(draft.sleepOnset!.hour, 23);
      expect(draft.sleepOnset!.minute, 12);
      expect(draft.finalWake!.hour, 7);
      expect(draft.totalSleepMinutes, 375);
      expect(draft.awakenings, 2);
      expect(draft.bedTime, isNull, reason: '截图没给上床时间');
    });

    test('null 和空串都当「没读到」', () {
      final draft = draftFromJson({
        'bedTime': 'null',
        'sleepOnset': '',
        'finalWake': null,
        'totalSleepMinutes': null,
      }, _today);
      expect(draft.bedTime, isNull);
      expect(draft.sleepOnset, isNull);
      expect(draft.finalWake, isNull);
      expect(draft.totalSleepMinutes, isNull);
      expect(draft.hasAnything, isFalse);
    });

    test('日期只给月日，用今年补上', () {
      final draft = draftFromJson({'sleepDate': '11月20日'}, _today);
      expect(draft.date, '11月20日');
    });

    test('非法的时间不给（防模型瞎编）', () {
      final draft = draftFromJson({
        'bedTime': '99:99',
        'sleepOnset': 'abc',
        'finalWake': '25:00',
      }, _today);
      expect(draft.bedTime, isNull);
      expect(draft.sleepOnset, isNull);
      expect(draft.finalWake, isNull);
    });
  });

  group('换算成 App 的口径', () {
    test('真实例子：App 算出的总睡眠要等于手表报的 375 分钟', () {
      final draft = draftFromJson({
        'sleepOnset': '23:12',
        'finalWake': '07:05',
        'totalSleepMinutes': 375,
        'wasoMinutes': 25,
      }, _today);

      final imported = resolveImportedSleep(draft, _today);

      // 截图没给上床时间 → 用入睡时间顶上
      expect(imported.bedTime!.hour, 23);
      expect(imported.bedTime!.minute, 12);

      // 关键：夜醒被上调到 98 分钟（= 473 - 375），
      // 这样 App 算出来的 TST 正好是 375，和手表一致
      expect(imported.wasoMinutes, 98);

      final entry = SleepEntry(
        id: 'x',
        date: _today,
        bedTime: imported.bedTime!,
        sleepOnset: imported.sleepOnset!,
        finalWake: imported.finalWake!,
        wasoMinutes: imported.wasoMinutes,
      );
      expect(entry.totalSleepMinutes, 375);
      // 效率 = 375 / 473 ≈ 79%，不能虚高
      expect(entry.sleepEfficiency, closeTo(79.3, 0.3));
      // 关键：效率 < 80% → CBT-I 应该说「推迟上床」，不是「提前」
      expect(entry.sleepEfficiency < 80, isTrue);
    });

    test('手表的数据自洽时，原样保留夜醒时长', () {
      // 23:12 → 07:05 = 473 分钟，其中 375 睡 + 25 醒 = 400，还差 73…
      // 换个自洽的例子：23:00 → 07:00 = 480，400 睡 + 80 醒
      final draft = draftFromJson({
        'sleepOnset': '23:00',
        'finalWake': '07:00',
        'totalSleepMinutes': 400,
        'wasoMinutes': 80,
      }, _today);

      final imported = resolveImportedSleep(draft, _today);
      expect(imported.wasoMinutes, 80, reason: '手表说 80 就是 80，不用改');

      final entry = SleepEntry(
        id: 'x',
        date: _today,
        bedTime: imported.bedTime!,
        sleepOnset: imported.sleepOnset!,
        finalWake: imported.finalWake!,
        wasoMinutes: imported.wasoMinutes,
      );
      expect(entry.totalSleepMinutes, 400);
    });

    test('截图里本来就有上床时间，就用它，不乱改', () {
      final draft = draftFromJson({
        'bedTime': '22:30',
        'sleepOnset': '23:12',
        'finalWake': '07:05',
        'totalSleepMinutes': 375,
        'wasoMinutes': 25,
      }, _today);

      final imported = resolveImportedSleep(draft, _today);
      expect(imported.bedTime!.hour, 22);
      expect(imported.bedTime!.minute, 30);
      // 上床时间有了，潜伏期就出来了：23:12 - 22:30 = 42 分钟
      final entry = SleepEntry(
        id: 'x',
        date: _today,
        bedTime: imported.bedTime!,
        sleepOnset: imported.sleepOnset!,
        finalWake: imported.finalWake!,
        wasoMinutes: imported.wasoMinutes,
      );
      expect(entry.sleepOnsetMinutes, 42);
    });

    test('没有总睡眠时长时不动夜醒', () {
      final draft = draftFromJson({
        'sleepOnset': '23:12',
        'finalWake': '07:05',
        'wasoMinutes': 25,
      }, _today);

      final imported = resolveImportedSleep(draft, _today);
      expect(imported.wasoMinutes, 25);
    });

    test('替用户猜的地方都会写进 notes（不能默默改数据）', () {
      final draft = draftFromJson({
        'sleepOnset': '23:12',
        'finalWake': '07:05',
        'totalSleepMinutes': 375,
        'wasoMinutes': 25,
      }, _today);

      final imported = resolveImportedSleep(draft, _today);
      expect(imported.notes.length, greaterThanOrEqualTo(2));
      // 至少有一条在说「上床时间是我猜的」，一条在说「夜醒被调整了」
      expect(imported.notes.any((n) => n.contains('上床时间')), isTrue);
      expect(imported.notes.any((n) => n.contains('夜间清醒')), isTrue);
    });

    test('截图里有日期就用它', () {
      final draft = draftFromJson({
        'sleepDate': '12月4日',
        'sleepOnset': '23:12',
        'finalWake': '07:05',
      }, _today);

      final imported = resolveImportedSleep(draft, _today);
      expect(imported.date!.month, 12);
      expect(imported.date!.day, 4);
    });
  });
}
