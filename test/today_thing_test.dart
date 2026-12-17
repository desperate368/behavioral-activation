// 「今天的一件事」怎么选出来的 —— 今日页永不空白的依据。
//
// 用户的真实数据是「目标有，但没变成今天要做的事」，
// 所以今日页不能只显示「今天还没有安排」。这里锁住取数顺序：
//   1. 今天已排期、还没做的第一条
//   2. 活跃目标里 order 最小的未完成步骤
//   3. 都没有 → null（页面显示输入框，让用户自己写一件小事）
//
// 以及「换一个」：同目标的下一步 → 别的目标的下一步 → 今天排期的其它 → 自己写。

import 'package:flutter_test/flutter_test.dart';

import 'package:ba_app/models.dart';
import 'package:ba_app/store.dart';

void main() {
  group('今天的一件事', () {
    test('优先今天已排期、还没做的第一条', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final scheduled = store.addTask(
        goalId: g.id,
        title: '今天排的',
        scheduledAt: DateTime.now(),
      );
      store.addTask(goalId: g.id, title: '没排期的');

      expect(store.todayThing(DateTime.now())?.id, scheduled.id);
    });

    test('今天排期的都做完了 → 退到活跃目标里 order 最小的未完成步骤', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final a = store.addTask(goalId: g.id, title: 'A', scheduledAt: DateTime.now());
      store.addTask(goalId: g.id, title: 'B');
      store.completeTask(a, actMastery: 3, actPleasure: 3);

      final thing = store.todayThing(DateTime.now());
      expect(thing?.title, 'B');
      expect(thing?.goalId, g.id);
    });

    test('目标有、但完全没排期 → 也能给出一件事（这正是用户现在的状态）', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      store.addTask(goalId: g.id, title: '打开简历文档');

      expect(store.todayThing(DateTime.now())?.title, '打开简历文档');
    });

    test('按 order 取最小的那一步，而不是列表里随便一条', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final first = store.addTask(goalId: g.id, title: '第 1 步');
      store.addTask(goalId: g.id, title: '第 2 步');
      store.addTask(goalId: g.id, title: '第 3 步');

      expect(store.todayThing(DateTime.now())?.id, first.id);
    });

    test('已结束的目标不参与', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('学钢琴');
      store.addTask(goalId: g.id, title: '买琴');
      store.dropGoal(g, reason: '太难了');

      expect(store.todayThing(DateTime.now()), isNull);
    });

    test('作废 / 跳过 / 完成的步骤都不算', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final a = store.addTask(goalId: g.id, title: 'A');
      final b = store.addTask(goalId: g.id, title: 'B');
      final c = store.addTask(goalId: g.id, title: 'C');
      store.cancelTask(a);
      store.skipTask(b);
      store.completeTask(c, actMastery: 3, actPleasure: 3);

      expect(store.todayThing(DateTime.now()), isNull);
    });

    test('什么都没有 → null（页面据此显示输入框，而不是空白）', () {
      final store = AppStore.inMemory();
      expect(store.todayThing(DateTime.now()), isNull);
    });
  });

  group('换一个', () {
    test('先给同目标的下一步', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final a = store.addTask(goalId: g.id, title: 'A');
      final b = store.addTask(goalId: g.id, title: 'B');
      final g2 = store.addGoal('学钢琴');
      store.addTask(goalId: g2.id, title: '别的目标的一步');

      expect(store.alternativeThing(a, DateTime.now())?.id, b.id);
    });

    test('同目标没有了 → 别的目标的下一步', () {
      final store = AppStore.inMemory();
      final g1 = store.addGoal('投简历');
      final a = store.addTask(goalId: g1.id, title: 'A');
      final g2 = store.addGoal('学钢琴');
      final other = store.addTask(goalId: g2.id, title: '买琴');

      expect(store.alternativeThing(a, DateTime.now())?.id, other.id);
    });

    test('目标里都没有了 → 今天排期的其它', () {
      final store = AppStore.inMemory();
      final a = store.addTask(title: 'A', scheduledAt: DateTime.now());
      final b = store.addTask(title: 'B', scheduledAt: DateTime.now());

      expect(store.alternativeThing(a, DateTime.now())?.id, b.id);
    });

    test('都没有了 → null（自己写一个）', () {
      final store = AppStore.inMemory();
      final a = store.addTask(title: 'A', scheduledAt: DateTime.now());
      expect(store.alternativeThing(a, DateTime.now()), isNull);
    });

    test('exclude 里的不再换回来（否则 A→B→A 来回弹）', () {
      final store = AppStore.inMemory();
      final a = store.addTask(title: 'A', scheduledAt: DateTime.now());
      final b = store.addTask(title: 'B', scheduledAt: DateTime.now());

      expect(store.alternativeThing(a, DateTime.now(), exclude: {b.id}), isNull);
    });

    test('不会换到已经做完的那条', () {
      final store = AppStore.inMemory();
      final a = store.addTask(title: 'A', scheduledAt: DateTime.now());
      final b = store.addTask(title: 'B', scheduledAt: DateTime.now());
      store.completeTask(b, actMastery: 3, actPleasure: 3);

      expect(store.alternativeThing(a, DateTime.now()), isNull);
    });
  });

  group('你的证据', () {
    test('只数「记了预期」的记录，数对「比预期好」的次数', () {
      final store = AppStore.inMemory();
      final t1 = store.addTask(title: '1');
      final t2 = store.addTask(title: '2');
      final t3 = store.addTask(title: '3');
      final t4 = store.addTask(title: '4');

      store.recordPrediction(t1, mastery: 2, pleasure: 2);
      store.completeTask(t1, actMastery: 4, actPleasure: 3); // 更好
      store.recordPrediction(t2, mastery: 4, pleasure: 4);
      store.completeTask(t2, actMastery: 3, actPleasure: 3); // 更差
      // 没记预期的不算
      store.completeTask(t3, actMastery: 5, actPleasure: 5);
      // 记了预期但没完成也不该有记录
      store.recordPrediction(t4, mastery: 1, pleasure: 1);

      final e = store.evidenceSince(DateTime.now().subtract(const Duration(days: 7)));
      expect(e.withPrediction, 2);
      expect(e.better, 1);
    });

    test('窗口之外的旧记录不算', () {
      final store = AppStore.inMemory();
      store.addLog(ActivityLog(
        id: 'old',
        title: '很久以前的',
        predMastery: 1,
        predPleasure: 1,
        actMastery: 5,
        actPleasure: 5,
        doneAt: DateTime.now().subtract(const Duration(days: 30)),
      ));

      final e = store.evidenceSince(DateTime.now().subtract(const Duration(days: 7)));
      expect(e.withPrediction, 0);
    });

    test('两个维度一个高一个低（合计为 0）不算「比你想的更好」', () {
      final store = AppStore.inMemory();
      final t = store.addTask(title: 'x');
      store.recordPrediction(t, mastery: 3, pleasure: 3);
      store.completeTask(t, actMastery: 4, actPleasure: 2);

      final e = store.evidenceSince(DateTime.now().subtract(const Duration(days: 7)));
      expect(e.withPrediction, 1);
      expect(e.better, 0);
    });
  });
}
