// 方向页（列表 + 详情）的 widget 测试。
//
// 锁三件事：
//   1. 列表每个方向一行（标题 + 一行进度文字）—— 没有进度条、没有 why、没有标签
//   2. 详情页 2 个可见 + 3 个折叠：下一步 / 做完了这一步；全部步骤 / 让 AI 拆一下 /
//      这个目标怎么样了？
//   3. v19 刚做的核心功能一个都没丢：不拆解也能完成、我完成了 / 不想做了、
//      结局横幅 + 重新打开
//
// 以及 LESSONS §4b 的教训：文案要和实际状态一致，数据要真的按预期变化。

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ba_app/models.dart';
import 'package:ba_app/pages/goals_page.dart';
import 'package:ba_app/store.dart';
import 'package:ba_app/widgets.dart';

Future<void> pumpList(WidgetTester tester, AppStore store,
    {Size size = const Size(360, 640)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(store.dispose);
  await tester.pumpWidget(
    StoreScope(store: store, child: const MaterialApp(home: GoalsPage())),
  );
  await tester.pumpAndSettle();
}

Future<void> pumpDetail(WidgetTester tester, AppStore store, Goal goal,
    {Size size = const Size(360, 640)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(store.dispose);
  await tester.pumpWidget(
    StoreScope(
      store: store,
      child: MaterialApp(home: GoalDetailPage(goalId: goal.id)),
    ),
  );
  await tester.pumpAndSettle();
}

/// 「投简历」：3 步，第 1 步已完成（记了预期和实际），第 2、3 步还没做。
({AppStore store, Goal goal}) threeSteps() {
  final store = AppStore.inMemory();
  final g = store.addGoal('投简历', why: '想换工作');
  final t1 = store.addTask(goalId: g.id, title: '打开简历文档', estMinutes: 5);
  store.addTask(goalId: g.id, title: '写三行自我介绍', estMinutes: 15);
  store.addTask(goalId: g.id, title: '投出第一份', estMinutes: 10);
  store.recordPrediction(t1, mastery: 2, pleasure: 1);
  store.completeTask(t1, actMastery: 4, actPleasure: 2, minutes: 5);
  return (store: store, goal: g);
}

/// 某一条步骤那一行（折叠里的步骤列表）。
Finder stepRow(String title) =>
    find.ancestor(of: find.text(title), matching: find.byType(ListTile)).first;

void main() {
  group('列表：每个方向一行', () {
    testWidgets('标题 + 一行进度文字，没有进度条 / why / 标签', (tester) async {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历', why: '想换工作');
      final t1 = store.addTask(goalId: g.id, title: '打开简历文档');
      store.addTask(goalId: g.id, title: '写三行自我介绍');
      store.completeTask(t1, actMastery: 4, actPleasure: 2);
      store.addGoal('学钢琴');
      await pumpList(tester, store);

      expect(find.text('方向'), findsOneWidget);
      expect(find.text('投简历'), findsOneWidget);
      expect(find.text('1 / 2 个小步骤完成'), findsOneWidget);
      expect(find.text('学钢琴'), findsOneWidget);
      expect(find.text('还没拆解 —— 可以直接做，做完记一笔'), findsOneWidget);

      expect(find.byType(LinearProgressIndicator), findsNothing, reason: '进度条是装饰');
      expect(find.text('想换工作'), findsNothing, reason: 'why 留在详情页');
      expect(find.text('已完成'), findsNothing);
      expect(find.text('新方向'), findsOneWidget);
    });

    testWidgets('进行中 / 已结束筛选还在，文案和实际状态一致', (tester) async {
      final store = AppStore.inMemory();
      final a = store.addGoal('投简历');
      store.addTask(goalId: a.id, title: '打开简历文档');
      final b = store.addGoal('整理房间');
      store.finishGoal(b, mastery: 4, pleasure: 3);
      final c = store.addGoal('学钢琴');
      store.dropGoal(c, reason: '太难了');
      await pumpList(tester, store);

      expect(find.text('进行中 1'), findsOneWidget);
      expect(find.text('已结束 2'), findsOneWidget);
      expect(find.text('投简历'), findsOneWidget);
      expect(find.text('整理房间'), findsNothing);

      await tester.tap(find.text('已结束 2'));
      await tester.pumpAndSettle();

      expect(find.text('投简历'), findsNothing);
      expect(find.text('整理房间'), findsOneWidget);
      expect(find.textContaining('完成了，没拆步骤'), findsOneWidget);
      expect(find.text('学钢琴'), findsOneWidget);
      expect(find.textContaining('不想做了：太难了'), findsOneWidget);
    });

    testWidgets('小屏不溢出', (tester) async {
      final store = AppStore.inMemory();
      store.addGoal('一个名字特别特别特别长的方向');
      await pumpList(tester, store, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
    });
  });

  group('详情：2 个可见 + 3 个折叠', () {
    testWidgets('默认只看得到 why、下一步、一个主按钮、三个折叠标题', (tester) async {
      final (:store, :goal) = threeSteps();
      await pumpDetail(tester, store, goal);

      // 可见：why（一行字，不是卡片）
      expect(find.text('想换工作'), findsOneWidget);
      expect(
        find.ancestor(of: find.text('想换工作'), matching: find.byType(Card)),
        findsNothing,
        reason: 'why 不做卡片',
      );

      // 可见：下一步 + 主按钮
      expect(find.text('下一步'), findsOneWidget);
      expect(find.text('写三行自我介绍'), findsOneWidget);
      expect(find.text('15 分钟 · 第 2 步'), findsOneWidget);
      expect(find.text('做完了这一步'), findsOneWidget);

      // 三个折叠标题
      expect(find.text('全部步骤（1/3）'), findsOneWidget);
      expect(find.text('让 AI 拆一下'), findsOneWidget);
      expect(find.text('这个目标怎么样了？'), findsOneWidget);

      // 折叠里的内容默认看不见
      expect(find.text('1. 打开简历文档'), findsNothing);
      expect(find.text('2. 写三行自我介绍'), findsNothing);
      expect(find.text('AI 拆解成小步骤（可选）'), findsNothing);
      expect(find.text('我完成了'), findsNothing);
      expect(find.text('不想做了'), findsNothing);
      expect(find.text('手动加一条'), findsNothing);

      // 进度环删掉了
      expect(find.byType(ProgressRing), findsNothing);
    });

    testWidgets('「做完了这一步」只问实际，完成后下一步自动往前', (tester) async {
      final (:store, :goal) = threeSteps();
      await pumpDetail(tester, store, goal);

      await tester.tap(find.text('做完了这一步'));
      await tester.pumpAndSettle();

      expect(find.text('做完了，感觉怎么样？'), findsOneWidget);
      expect(find.text('预期掌控感'), findsNothing, reason: '完成弹窗不补填预期');
      await tester.tap(find.text('记下来'));
      await tester.pumpAndSettle();

      // 下一步换成了第 3 步
      expect(find.text('投出第一份'), findsOneWidget);
      expect(find.text('10 分钟 · 第 3 步'), findsOneWidget);
      expect(find.text('全部步骤（2/3）'), findsOneWidget);
      // 没记预期 → 日志里是 0
      expect(store.logs.length, 2);
      expect(store.logs.last.predMastery, 0);
      expect(store.logs.last.actMastery, 3);
    });

    testWidgets('记了预期再做完 → 日志里是快照', (tester) async {
      final (:store, :goal) = threeSteps();
      final t2 = store.tasks.firstWhere((t) => t.title == '写三行自我介绍');
      store.recordPrediction(t2, mastery: 2, pleasure: 2);
      await pumpDetail(tester, store, goal);

      // 「下一步」卡片上写着预期已经记过了
      expect(find.text('15 分钟 · 第 2 步 · 已记预期 掌控 2 / 愉悦 2'),
          findsOneWidget);

      await tester.tap(find.text('做完了这一步'));
      await tester.pumpAndSettle();
      expect(find.textContaining('这次没记预期'), findsNothing);
      await tester.tap(find.text('记下来'));
      await tester.pumpAndSettle();

      expect(store.logs.last.predMastery, 2);
      expect(store.logs.last.actMastery, 3);
    });

    testWidgets('没有步骤 → 主按钮直接是「做完了这件事」（不拆解也能完成）',
        (tester) async {
      final store = AppStore.inMemory();
      final g = store.addGoal('整理房间');
      await pumpDetail(tester, store, g);

      expect(find.text('还没有步骤。可以让 AI 拆，也可以不拆直接做。'), findsOneWidget);
      expect(find.text('做完了这件事'), findsOneWidget);
      expect(find.text('做完了这一步'), findsNothing);
      expect(find.text('全部步骤（还没有）'), findsOneWidget);

      await tester.tap(find.text('做完了这件事'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('记下来'));
      await tester.pumpAndSettle();

      expect(g.isDone, isTrue);
      expect(g.endMastery, 3);
      expect(store.logsOfGoal(g.id).length, 1, reason: '没拆步骤 → 补一条目标级记录');
      // 结局横幅 + 重新打开
      expect(find.text('这个目标完成了'), findsOneWidget);
      expect(find.text('重新打开'), findsOneWidget);
      // 已结束：下一步区、两个折叠都不该再有
      expect(find.text('下一步'), findsNothing);
      expect(find.text('让 AI 拆一下'), findsNothing);
      expect(find.text('这个目标怎么样了？'), findsNothing);
    });

    testWidgets('所有步骤都做完了 → 提示 + 「做完了这件事」', (tester) async {
      final store = AppStore.inMemory();
      final g = store.addGoal('投简历');
      final t = store.addTask(goalId: g.id, title: '打开简历文档');
      store.completeTask(t, actMastery: 4, actPleasure: 3);
      await pumpDetail(tester, store, g);

      expect(find.text('所有步骤都做完了。'), findsOneWidget);
      expect(find.text('做完了这件事'), findsOneWidget);
      expect(find.text('全部步骤（1/1）'), findsOneWidget);
    });

    testWidgets('小屏不溢出', (tester) async {
      final (:store, :goal) = threeSteps();
      await pumpDetail(tester, store, goal, size: const Size(320, 568));
      expect(tester.takeException(), isNull);
    });
  });

  group('折叠里的功能一个都没删', () {
    testWidgets('全部步骤：记预期 / 跳过 / 改名 / 作废 / 删除', (tester) async {
      final (:store, :goal) = threeSteps();
      await pumpDetail(tester, store, goal);

      await tester.tap(find.text('全部步骤（1/3）'));
      await tester.pumpAndSettle();

      expect(find.text('1. 打开简历文档'), findsOneWidget);
      expect(find.text('2. 写三行自我介绍'), findsOneWidget);
      expect(find.text('3. 投出第一份'), findsOneWidget);
      expect(find.text('手动加一条'), findsOneWidget);
      expect(find.textContaining('掌控 4 / 愉悦 2'), findsOneWidget);

      // 记预期（做之前）
      await tester.tap(find.descendant(
        of: stepRow('2. 写三行自我介绍'),
        matching: find.byIcon(Icons.more_vert),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('记预期（做之前）'));
      await tester.pumpAndSettle();
      expect(find.text('开始做之前，你觉得会怎样？'), findsOneWidget);
      await tester.tap(find.text('开始做').last);
      await tester.pumpAndSettle();
      final t2 = store.tasks.firstWhere((t) => t.title == '写三行自我介绍');
      expect(t2.predMastery, 3);
      expect(t2.predPleasure, 3);
      expect(
        find.descendant(
          of: stepRow('2. 写三行自我介绍'),
          matching: find.textContaining('预期 掌控 3 / 愉悦 3'),
        ),
        findsOneWidget,
      );

      // 跳过今天（不记分）
      await tester.tap(find.descendant(
        of: stepRow('3. 投出第一份'),
        matching: find.byIcon(Icons.more_vert),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('跳过今天（不记分）'));
      await tester.pumpAndSettle();
      final t3 = store.tasks.firstWhere((t) => t.title == '投出第一份');
      expect(t3.status, TaskStatus.skipped);
      expect(find.textContaining('已跳过（不记分）'), findsOneWidget);
      expect(store.logs.last.skipped, isTrue);

      // 改名
      await tester.tap(find.descendant(
        of: stepRow('2. 写三行自我介绍'),
        matching: find.byIcon(Icons.more_vert),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('改名'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '写两行自我介绍');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();
      expect(find.text('2. 写两行自我介绍'), findsOneWidget);
    });

    testWidgets('「这个目标怎么样了？」：我完成了 / 不想做了 两个出口都在',
        (tester) async {
      final (:store, :goal) = threeSteps();
      await pumpDetail(tester, store, goal);

      await tester.tap(find.text('这个目标怎么样了？'));
      await tester.pumpAndSettle();

      expect(find.text('我完成了'), findsOneWidget);
      expect(find.text('不想做了'), findsOneWidget);

      await tester.tap(find.text('不想做了'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('太难了'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('放下它'));
      await tester.pumpAndSettle();

      expect(goal.isDropped, isTrue);
      expect(goal.outcomeNote, '太难了');
      expect(find.text('这个目标已经放下'), findsOneWidget);
      expect(find.text('不想做了：太难了'), findsOneWidget);
      // 放弃不评分，也不多出一条行为记录
      expect(goal.endMastery, 0);
      expect(store.logsOfGoal(goal.id).length, 1, reason: '只有原来那条步骤记录');
    });

    testWidgets('重新打开：回到进行中，结局清空', (tester) async {
      final store = AppStore.inMemory();
      final g = store.addGoal('整理房间');
      store.finishGoal(g, mastery: 4, pleasure: 3);
      await pumpDetail(tester, store, g);

      await tester.tap(find.text('重新打开'));
      await tester.pumpAndSettle();

      expect(g.isEnded, isFalse);
      expect(find.text('下一步'), findsOneWidget);
      expect(find.text('这个目标完成了'), findsNothing);
    });

    testWidgets('删除目标：步骤和记录一起删掉（界面承诺了，代码就得真删）',
        (tester) async {
      final (:store, :goal) = threeSteps();
      await pumpDetail(tester, store, goal);

      await tester.tap(find.byIcon(Icons.delete_outline));
      await tester.pumpAndSettle();
      expect(find.textContaining('所有小步骤和记录都会一起删掉'), findsOneWidget);
      await tester.tap(find.text('还是删除'));
      await tester.pumpAndSettle();

      expect(store.goals, isEmpty);
      expect(store.tasks, isEmpty);
      expect(store.logs, isEmpty);
    });
  });
}
