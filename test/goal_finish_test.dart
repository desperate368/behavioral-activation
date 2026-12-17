// 目标「结束方式」的测试。
//
// 这一块以前完全没覆盖，而它恰恰是断裂的：目标只能创建和打勾，**不能结束**，
// 也没法在「没按 AI 的方式拆」的情况下记一次记录。
//
// 这里重点锁三个容易写歪的不变式：
//   1. 不拆解也能完成（目标级记录会补上）
//   2. 拆了解过的目标，完成时**不再**补目标级记录 —— 否则行为配比会重复计数
//   3. 放弃 ≠ 删除：放弃保留记录和数据，删除才真的抹掉

import 'package:flutter_test/flutter_test.dart';

import 'package:ba_app/models.dart';
import 'package:ba_app/store.dart';

void main() {
  group('不拆解也能完成', () {
    test('没拆步骤的目标，完成后补一条目标级记录', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');

      store.finishGoal(g, mastery: 4, pleasure: 3);

      expect(g.isDone, isTrue);
      expect(g.isEnded, isTrue);
      expect(g.endMastery, 4);
      expect(g.endPleasure, 3);
      expect(g.endedAt, isNotNull);

      // 补了且只补了一条
      final logs = store.logsOfGoal(g.id);
      expect(logs.length, 1);
      expect(logs.first.isGoalLevel, isTrue);
      expect(logs.first.taskId, isNull);
      expect(logs.first.actMastery, 4);
      expect(logs.first.actPleasure, 3);
    });

    test('完成的目标从进行中列表消失，出现在已结束列表', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      expect(store.activeGoals.length, 1);

      store.finishGoal(g, mastery: 4, pleasure: 3);

      expect(store.activeGoals, isEmpty);
      expect(store.endedGoals.length, 1);
      expect(store.endedGoals.first.id, g.id);
    });
  });

  group('拆解过的目标：不能重复计数', () {
    test('有步骤级记录时，完成目标不再补目标级记录', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final t = store.addTask(goalId: g.id, title: '打开简历文档');
      store.setTaskStatus(t, TaskStatus.done);
      store.addLog(ActivityLog(
        id: 'l1',
        taskId: t.id,
        goalId: g.id,
        title: t.title,
        actMastery: 3,
        actPleasure: 2,
      ));

      store.finishGoal(g, mastery: 5, pleasure: 4);

      // 只有原来那条步骤记录 —— 行为统计不会被多算一次
      final logs = store.logsOfGoal(g.id);
      expect(logs.length, 1);
      expect(logs.first.isGoalLevel, isFalse);

      // 但目标级的感受照样存下来了
      expect(g.endMastery, 5);
      expect(g.endPleasure, 4);
    });

    test('步骤被「跳过」不算有效记录 —— 仍会补目标级记录', () {
      // skipped 在 BA 里是「回避」，不评分，所以不能当作「这个目标已经有记录了」
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final t = store.addTask(goalId: g.id, title: '打开简历文档');
      store.setTaskStatus(t, TaskStatus.skipped);
      store.addLog(ActivityLog(
        id: 'l1',
        taskId: t.id,
        goalId: g.id,
        title: t.title,
        skipped: true,
      ));

      store.finishGoal(g, mastery: 4, pleasure: 4);

      final goalLevel = store.goalLevelLogOf(g.id);
      expect(goalLevel, isNotNull);
    });
  });

  group('放弃 ≠ 删除', () {
    test('放弃保留记录和原因，不产生行为记录', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('学钢琴');
      final t = store.addTask(goalId: g.id, title: '买琴');

      store.dropGoal(g, reason: '太难了');

      expect(g.isDropped, isTrue);
      expect(g.isEnded, isTrue);
      expect(g.outcomeNote, '太难了');
      // 放弃不评分
      expect(g.endMastery, 0);
      expect(g.endPleasure, 0);
      // 数据都还在
      expect(store.goals.any((x) => x.id == g.id), isTrue);
      expect(store.tasksOf(g.id).length, 1);
      expect(store.tasksOf(g.id).first.id, t.id);
      // 但没有行为记录
      expect(store.logsOfGoal(g.id), isEmpty);
    });

    test('删除则真的抹掉', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('学钢琴');
      store.addTask(goalId: g.id, title: '买琴');

      store.removeGoal(g.id);

      expect(store.goals, isEmpty);
      expect(store.tasks, isEmpty);
    });

    test('删除目标时，它的行为记录也必须一起删', () {
      // 之前漏了：删掉目标后日志还在，会继续出现在回顾页的「记录 N 次」
      // 和行为配比里 —— 统计被已经不存在的目标污染，而删除确认框却说「记录也会删掉」。
      final store = AppStore.inMemory();
      final g = store.addGoal('学钢琴');
      final t = store.addTask(goalId: g.id, title: '买琴');
      store.setTaskStatus(t, TaskStatus.done);
      store.addLog(ActivityLog(
        id: 'l1',
        taskId: t.id,
        goalId: g.id,
        title: t.title,
        actMastery: 4,
        actPleasure: 4,
      ));
      store.finishGoal(g, mastery: 5, pleasure: 5);
      expect(store.logs.length, 1);

      store.removeGoal(g.id);

      expect(store.logs, isEmpty,
          reason: '目标没了，它的记录不该继续污染回顾页统计');
    });

    test('删除一个目标不影响别的目标的记录', () {
      final store = AppStore.inMemory();
      final a = store.addGoal('A');
      final b = store.addGoal('B');
      final ta = store.addTask(goalId: a.id, title: 'a1');
      final tb = store.addTask(goalId: b.id, title: 'b1');
      store.addLog(ActivityLog(id: 'la', taskId: ta.id, goalId: a.id, title: 'a1'));
      store.addLog(ActivityLog(id: 'lb', taskId: tb.id, goalId: b.id, title: 'b1'));

      store.removeGoal(a.id);

      expect(store.logs.length, 1);
      expect(store.logs.first.id, 'lb');
    });

    test('没有 goalId 的独立记录不受影响', () {
      // 「随手记一件事」产生的记录不属于任何目标，删目标时不能误伤
      final store = AppStore.inMemory();
      final g = store.addGoal('A');
      store.addLog(ActivityLog(id: 'free', title: '随手记的'));

      store.removeGoal(g.id);

      expect(store.logs.length, 1);
      expect(store.logs.first.id, 'free');
    });

    test('放弃的原因在预设清单里', () {
      expect(goalDropReasons, contains('太难了'));
      expect(goalDropReasons, contains('目标变了'));
      expect(goalDropReasons, contains('不想面对'));
      // 「太难了」和「目标变了」性质完全不同，必须分开 ——
      // 前者说明目标定太大（该拆解），后者说明该换目标。
      expect(goalDropReasons.length, greaterThanOrEqualTo(4));
    });
  });

  group('重新打开', () {
    test('重开后回到进行中，结局字段清空', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      store.finishGoal(g, mastery: 4, pleasure: 3);

      store.reopenGoal(g);

      expect(g.isEnded, isFalse);
      expect(g.outcome, '');
      expect(g.outcomeNote, '');
      expect(g.endedAt, isNull);
      expect(g.endMastery, 0);
      expect(store.activeGoals.length, 1);
    });

    test('重开时把「直接完成」补的那条记录删掉', () {
      // 不删的话：重开后补步骤记录，行为统计就重复计数了
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      store.finishGoal(g, mastery: 4, pleasure: 3);
      expect(store.logsOfGoal(g.id).length, 1);

      store.reopenGoal(g);

      expect(store.logsOfGoal(g.id), isEmpty);
      expect(store.goalLevelLogOf(g.id), isNull);
    });

    test('重开一个有步骤记录的目标，不动它的步骤记录', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final t = store.addTask(goalId: g.id, title: '打开简历文档');
      store.setTaskStatus(t, TaskStatus.done);
      store.addLog(ActivityLog(
        id: 'l1',
        taskId: t.id,
        goalId: g.id,
        title: t.title,
        actMastery: 3,
        actPleasure: 2,
      ));
      store.finishGoal(g, mastery: 5, pleasure: 4);

      store.reopenGoal(g);

      expect(store.logsOfGoal(g.id).length, 1);
      expect(store.logsOfGoal(g.id).first.taskId, t.id);
    });
  });

  group('作废 ≠ 跳过', () {
    test('cancelled 和 skipped 是两个不同的状态', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final t = store.addTask(goalId: g.id, title: '打印简历');

      store.cancelTask(t);

      expect(t.status, TaskStatus.cancelled);
      expect(t.isCancelled, isTrue);
      expect(t.isOpen, isFalse);
      expect(t.status, isNot(TaskStatus.skipped));
    });

    test('作废的步骤不进「未排期待办」，但仍算进度分母', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final a = store.addTask(goalId: g.id, title: 'A');
      final b = store.addTask(goalId: g.id, title: 'B');
      store.setTaskStatus(a, TaskStatus.done);
      store.cancelTask(b);

      // 进度 = 1/2：作废的仍算分母（它是计划的一部分，只是不做了）
      expect(store.goalProgress(g.id), 0.5);
      expect(store.unscheduledTasks.any((t) => t.id == b.id), isFalse);
    });

    test('老存档里的状态字符串仍能解析（向后兼容）', () {
      final t = Task.fromJson({'id': 't1', 'title': 'x', 'status': 'skipped'});
      expect(t.status, TaskStatus.skipped);
      final t2 = Task.fromJson({'id': 't2', 'title': 'x'});
      expect(t2.status, TaskStatus.todo);
      final t3 = Task.fromJson({'id': 't3', 'title': 'x', 'status': 'cancelled'});
      expect(t3.status, TaskStatus.cancelled);
    });
  });

  group('序列化往返', () {
    test('结局字段能存能读', () {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历', why: '想换工作');
      store.finishGoal(g, mastery: 4, pleasure: 3);

      final json = g.toJson();
      final back = Goal.fromJson(json);

      expect(back.outcome, goalOutcomeDone);
      expect(back.endMastery, 4);
      expect(back.endPleasure, 3);
      expect(back.endedAt, isNotNull);
      expect(back.isDone, isTrue);
      expect(back.isEnded, isTrue);
    });

    test('放弃的原因能存能读', () {
      final g = Goal(id: 'g1', title: '学钢琴');
      g.outcome = goalOutcomeDropped;
      g.outcomeNote = '别的：搬家了';
      g.archived = true;

      final back = Goal.fromJson(g.toJson());

      expect(back.isDropped, isTrue);
      expect(back.outcomeNote, '别的：搬家了');
      expect(back.isEnded, isTrue);
    });

    test('老存档（没有结局字段）读出来仍是进行中', () {
      final back = Goal.fromJson({
        'id': 'g1',
        'title': '老目标',
        'createdAt': DateTime.now().toIso8601String(),
        'archived': false,
      });

      expect(back.outcome, '');
      expect(back.isEnded, isFalse);
      expect(back.endMastery, 0);
    });

    test('只有 archived 没有 outcome 的老数据也算已结束', () {
      // 防御：万一以后有别的入口只设了 archived
      final back = Goal.fromJson({
        'id': 'g1',
        'title': '老目标',
        'archived': true,
      });
      expect(back.isEnded, isTrue);
    });
  });

  group('isGoalLevel 不变式', () {
    test('步骤级记录不算目标级', () {
      final log = ActivityLog(id: 'l1', taskId: 't1', goalId: 'g1', title: 'x');
      expect(log.isGoalLevel, isFalse);
    });

    test('目标级记录 = 没有 taskId 但有 goalId', () {
      final log = ActivityLog(id: 'l1', goalId: 'g1', title: 'x');
      expect(log.isGoalLevel, isTrue);
    });

    test('既没 taskId 也没 goalId 的独立记录不算目标级', () {
      final log = ActivityLog(id: 'l1', title: '随手记的');
      expect(log.isGoalLevel, isFalse);
    });
  });
}
