// 「预期前置」的数据层测试。
//
// 锁三个不变式：
//   1. 预期只存在 Task 上（做之前记），完成时**快照**进日志 —— 不是完成时新填的
//   2. 没点「开始做」直接「做完了」是允许的：日志里预期是 0，按「没记」处理
//   3. 老存档（v19，没有预期字段）读出来仍是 0，行为不变
//
// 以及偏差文案：高了就是高了，没记就说没记，不能含糊。

import 'package:flutter_test/flutter_test.dart';

import 'package:ba_app/feedback.dart';
import 'package:ba_app/models.dart';
import 'package:ba_app/store.dart';

void main() {
  group('Task 上的预期字段', () {
    test('能存能读', () {
      final t = Task(
        id: 't1',
        title: '打开简历文档',
        predMastery: 3,
        predPleasure: 2,
      );
      final back = Task.fromJson(t.toJson());
      expect(back.predMastery, 3);
      expect(back.predPleasure, 2);
      expect(back.hasPrediction, isTrue);
    });

    test('老存档没有这两个字段 → 0（没记预期），不是报错', () {
      final back = Task.fromJson({
        'id': 't1',
        'title': '老步骤',
        'status': 'todo',
        'order': 0,
      });
      expect(back.predMastery, 0);
      expect(back.predPleasure, 0);
      expect(back.hasPrediction, isFalse);
    });

    test('只记了一个维度也算记过预期', () {
      final t = Task(id: 't1', title: 'x', predMastery: 4);
      expect(t.hasPrediction, isTrue);
    });
  });

  group('完成时快照预期', () {
    test('记了预期再完成 → 日志里带着当时的预期', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final t = store.addTask(goalId: g.id, title: '打开简历文档');

      store.recordPrediction(t, mastery: 2, pleasure: 1);
      final log = store.completeTask(t, actMastery: 4, actPleasure: 2, minutes: 5);

      expect(t.status, TaskStatus.done);
      expect(log.predMastery, 2);
      expect(log.predPleasure, 1);
      expect(log.actMastery, 4);
      expect(log.actPleasure, 2);
      // 偏差 = 实际 - 预期
      expect(log.masteryGap, 2);
      expect(log.pleasureGap, 1);
    });

    test('没记预期直接完成 → 日志里预期是 0，不假装记过', () {
      final store = AppStore.inMemory();
      final t = store.addTask(title: '随手做的');

      final log = store.completeTask(t, actMastery: 3, actPleasure: 3);

      expect(log.predMastery, 0);
      expect(log.predPleasure, 0);
      expect(deviationTextOf(log), '这次没记预期，看不到偏差');
    });

    test('快照之后改 Task 的预期，不影响已经写下的日志', () {
      // 预期是「做之前那个数」。事后回去改 Task 是改未来的预期，不是改历史。
      final store = AppStore.inMemory();
      final t = store.addTask(title: 'x');
      store.recordPrediction(t, mastery: 2, pleasure: 2);
      final log = store.completeTask(t, actMastery: 3, actPleasure: 3);

      store.recordPrediction(t, mastery: 5, pleasure: 5);

      expect(log.predMastery, 2);
      expect(t.predMastery, 5);
    });

    test('完成时不再让用户填预期（LogResult 里没有预期字段）', () {
      // 这条是给读代码的人看的护栏：完成弹窗的返回值里不该再有 pred*。
      final store = AppStore.inMemory();
      final t = store.addTask(title: 'x');
      final log = store.completeTask(t, actMastery: 3, actPleasure: 3);
      expect(log.predMastery, 0);
      expect(log.predPleasure, 0);
    });
  });

  group('跳过', () {
    test('只记一笔、不评分，而且和「作废」不是一回事', () {
      final store = AppStore.inMemory();
      final t = store.addTask(title: 'x');

      final log = store.skipTask(t);

      expect(t.status, TaskStatus.skipped);
      expect(t.status, isNot(TaskStatus.cancelled));
      expect(log.skipped, isTrue);
      expect(log.actMastery, 0);
      expect(log.actPleasure, 0);
      expect(t.isOpen, isFalse);
    });

    test('跳过的记录不算进「你的证据」', () {
      final store = AppStore.inMemory();
      final t = store.addTask(title: 'x');
      store.recordPrediction(t, mastery: 2, pleasure: 2);
      store.skipTask(t);

      final e = store.evidenceSince(DateTime.now().subtract(const Duration(days: 7)));
      expect(e.withPrediction, 0);
    });
  });

  group('偏差文案', () {
    test('比预期高 / 一样 / 比预期低', () {
      expect(gapSentence('掌控', 3, 4), '掌控比你想的高 1 分');
      expect(gapSentence('掌控', 3, 3), '掌控和想的一样');
      expect(gapSentence('掌控', 3, 2), '掌控比你想的低 1 分');
      expect(gapSentence('愉悦', 2, 5), '愉悦比你想的高 3 分');
    });

    test('两个维度分开说，不合成一个分数', () {
      expect(
        deviationText(
          predMastery: 2,
          actMastery: 3,
          predPleasure: 4,
          actPleasure: 4,
        ),
        '掌控比你想的高 1 分 · 愉悦和想的一样',
      );
    });

    test('两个维度都没记 → 明说没记', () {
      expect(
        deviationText(
          predMastery: 0,
          actMastery: 3,
          predPleasure: 0,
          actPleasure: 3,
        ),
        '这次没记预期，看不到偏差',
      );
    });

    test('只记了一个维度 → 只说那一个', () {
      expect(
        deviationText(
          predMastery: 2,
          actMastery: 2,
          predPleasure: 0,
          actPleasure: 5,
        ),
        '掌控和想的一样',
      );
    });

    test('「你的证据」那一行', () {
      expect(evidenceLine(3, 2), '这周 3 次里，2 次比你想的更好。');
      expect(evidenceLine(3, 0), '这周 3 次里，0 次比你想的更好。');
      // 一次都没有时不能留白，要告诉用户怎么才能长出证据
      expect(evidenceLine(0, 0), contains('开始做'));
    });
  });
}
