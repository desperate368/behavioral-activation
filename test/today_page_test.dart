// 今日页的 widget 测试。
//
// 这一页是「坚持不下去」的第一原因：打开 App 没事可做 → 关掉。
// 所以这里重点锁：
//   1. 永不空白 —— 没有任何排期时也要给出一件事，或者一个输入框
//   2. 预期前置 —— 「开始做」只问预期，「做完了」只问实际，时序不能反
//   3. 偏差 = 证据 —— 做完立刻在同屏看到差值（没记预期就明说没记）
//   4. 不惩罚回避 —— 「换一个」不是跳过；跳过不扣分
//   5. 愧疚源真的删掉了（未排期列表、进度环、「今天还没有安排」）

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ba_app/main.dart';
import 'package:ba_app/models.dart';
import 'package:ba_app/store.dart';
import 'package:ba_app/widgets.dart';

Future<void> pumpApp(
  WidgetTester tester,
  AppStore store, {
  Size size = const Size(360, 640),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(store.dispose);
  await tester.pumpWidget(BaApp(store: store));
  await tester.pumpAndSettle();
}

/// 一个「目标有、但没排期」的用户 —— 这正是用户现在的真实状态。
AppStore storeWithGoal() {
  final store = AppStore.inMemory();
  final g = store.addGoal('投简历', why: '想换工作');
  store.addTask(goalId: g.id, title: '打开简历文档', estMinutes: 5);
  store.addTask(goalId: g.id, title: '写三行自我介绍', estMinutes: 15);
  return store;
}

void main() {
  group('永不空白', () {
    testWidgets('目标有、但没排期 → 直接给出一件事', (tester) async {
      await pumpApp(tester, storeWithGoal());

      expect(find.text('今天做一件事'), findsOneWidget);
      expect(find.text('打开简历文档'), findsOneWidget);
      expect(find.text('5 分钟 · 投简历 的第 1 步'), findsOneWidget);
      expect(find.text('开始做'), findsOneWidget);
      expect(find.text('做完了'), findsOneWidget);
      expect(find.text('今天还没有安排'), findsNothing);
    });

    testWidgets('今天排期的那条优先', (tester) async {
      final store = storeWithGoal();
      store.addTask(title: '今天要做的', scheduledAt: DateTime.now());
      await pumpApp(tester, store);

      expect(find.text('今天要做的'), findsOneWidget);
      expect(find.text('打开简历文档'), findsNothing);
    });

    testWidgets('什么都没有 → 显示输入框，不是空白', (tester) async {
      await pumpApp(tester, AppStore.inMemory());

      expect(find.text('今天想做的一件小事'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('开始做'), findsOneWidget);
      expect(find.text('做完了'), findsOneWidget);
      // 空态给引导
      expect(find.textContaining('小到 5 分钟就能做完'), findsOneWidget);
      expect(find.textContaining('还没有「预期 vs 实际」的记录'), findsOneWidget);
      // 没有推荐的事时，不该出现「换回推荐的那件」
      expect(find.text('换回推荐的那件'), findsNothing);
    });

    testWidgets('自己写一件 → 做完 → 记进日志', (tester) async {
      final store = AppStore.inMemory();
      await pumpApp(tester, store);

      await tester.enterText(find.byType(TextField), '下楼买了瓶水');
      await tester.tap(find.text('做完了'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('记下来'));
      await tester.pumpAndSettle();

      expect(store.logs.length, 1);
      expect(store.logs.first.title, '下楼买了瓶水');
      expect(store.logs.first.taskId, isNotNull);
      expect(store.logs.first.predMastery, 0, reason: '没点「开始做」就没有预期');
      expect(find.text('刚才：这次没记预期，看不到偏差'), findsOneWidget);
    });

    testWidgets('自己写一件时空着 → 提示先写下，不静默失败', (tester) async {
      final store = AppStore.inMemory();
      await pumpApp(tester, store);

      await tester.tap(find.text('做完了'));
      await tester.pumpAndSettle();

      expect(find.text('先写下这件事是什么'), findsOneWidget);
      expect(store.tasks, isEmpty);
    });
  });

  group('预期前置', () {
    testWidgets('「开始做」只问预期（两个滑块），不出现「实际」', (tester) async {
      final store = storeWithGoal();
      await pumpApp(tester, store);

      await tester.tap(find.text('开始做'));
      await tester.pumpAndSettle();

      expect(find.text('开始做之前，你觉得会怎样？'), findsOneWidget);
      expect(find.text('预期掌控感'), findsOneWidget);
      expect(find.text('预期愉悦感'), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(2));
      expect(find.text('做完了，感觉怎么样？'), findsNothing);
      // 完成弹窗里那个「补填预期」折叠区不该在这里出现
      expect(find.textContaining('补充'), findsNothing);

      await tester.tap(find.text('开始做').last);
      await tester.pumpAndSettle();

      // 卡片变成「进行中」，而且这时还没有任何行为记录
      expect(find.text('进行中 · 预期 掌控 3 / 愉悦 3'), findsOneWidget);
      expect(store.logs, isEmpty);
      final t = store.tasks.first;
      expect(t.predMastery, 3);
      expect(t.predPleasure, 3);
      expect(t.status, TaskStatus.todo);
    });

    testWidgets('预期滑块能拖动', (tester) async {
      final store = storeWithGoal();
      await pumpApp(tester, store);

      await tester.tap(find.text('开始做'));
      await tester.pumpAndSettle();
      // 第一个滑块（掌控）往左拖一格：3 → 2
      await tester.drag(find.byType(Slider).first, const Offset(-80, 0));
      await tester.pumpAndSettle();
      await tester.tap(find.text('开始做').last);
      await tester.pumpAndSettle();

      expect(find.text('进行中 · 预期 掌控 2 / 愉悦 3'), findsOneWidget);
      expect(store.tasks.first.predMastery, 2);
    });

    testWidgets('「做完了」只问实际（两个滑块），不出现「预期」', (tester) async {
      final store = storeWithGoal();
      await pumpApp(tester, store);

      await tester.tap(find.text('做完了'));
      await tester.pumpAndSettle();

      expect(find.text('做完了，感觉怎么样？'), findsOneWidget);
      expect(find.text('掌控感（做这件事让我有能掌控的感觉）'), findsOneWidget);
      expect(find.text('愉悦感（这件事本身让我愉快）'), findsOneWidget);
      expect(find.byType(Slider), findsNWidgets(2));
      expect(find.text('预期掌控感'), findsNothing);
      expect(find.text('预期愉悦感'), findsNothing);
      // 没记预期 → 明说看不到偏差
      expect(find.textContaining('这次没记预期，看不到偏差'), findsOneWidget);
    });

    testWidgets('耗时和心情折在「可选」里，默认不占地方', (tester) async {
      await pumpApp(tester, storeWithGoal());

      await tester.tap(find.text('做完了'));
      await tester.pumpAndSettle();

      expect(find.text('实际用了多久 / 前后心情（可选）'), findsOneWidget);
      expect(find.text('事前心情'), findsNothing);
      expect(find.text('事后心情'), findsNothing);

      await tester.tap(find.text('实际用了多久 / 前后心情（可选）'));
      await tester.pumpAndSettle();
      expect(find.text('事前心情'), findsOneWidget);
      expect(find.text('事后心情'), findsOneWidget);
    });
  });

  group('偏差 = 证据', () {
    testWidgets('记了预期再做完 → 同屏立刻显示差值', (tester) async {
      final store = storeWithGoal();
      final t = store.tasks.first;
      store.recordPrediction(t, mastery: 2, pleasure: 1);
      await pumpApp(tester, store);

      await tester.tap(find.text('做完了'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('记下来'));
      await tester.pumpAndSettle();

      // 默认实际 3 / 3
      expect(find.text('刚才：掌控比你想的高 1 分 · 愉悦比你想的高 2 分'),
          findsOneWidget);
      // 「你的证据」那一行也跟着更新
      expect(find.text('这周 1 次里，1 次比你想的更好。'), findsOneWidget);
      // 日志里存的是快照
      expect(store.logs.length, 1);
      expect(store.logs.first.predMastery, 2);
      expect(store.logs.first.actMastery, 3);
    });

    testWidgets('实际和预期一样 → 「和想的一样」', (tester) async {
      final store = storeWithGoal();
      store.recordPrediction(store.tasks.first, mastery: 3, pleasure: 3);
      await pumpApp(tester, store);

      await tester.tap(find.text('做完了'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('记下来'));
      await tester.pumpAndSettle();

      expect(find.text('刚才：掌控和想的一样 · 愉悦和想的一样'), findsOneWidget);
      expect(find.text('这周 1 次里，0 次比你想的更好。'), findsOneWidget);
    });

    testWidgets('实际比预期低 → 「比你想的低 N 分」，不粉饰', (tester) async {
      final store = storeWithGoal();
      store.recordPrediction(store.tasks.first, mastery: 5, pleasure: 4);
      await pumpApp(tester, store);

      await tester.tap(find.text('做完了'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('记下来'));
      await tester.pumpAndSettle();

      expect(find.text('刚才：掌控比你想的低 2 分 · 愉悦比你想的低 1 分'),
          findsOneWidget);
    });

    testWidgets('没记预期 → 「这次没记预期，看不到偏差」', (tester) async {
      final store = storeWithGoal();
      await pumpApp(tester, store);

      await tester.tap(find.text('做完了'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('记下来'));
      await tester.pumpAndSettle();

      expect(find.text('刚才：这次没记预期，看不到偏差'), findsOneWidget);
      expect(find.textContaining('还没有「预期 vs 实际」的记录'), findsOneWidget);
    });

    testWidgets('做完之后卡片换成下一件事，偏差留在「你的证据」里', (tester) async {
      final store = storeWithGoal();
      await pumpApp(tester, store);

      await tester.tap(find.text('做完了'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('记下来'));
      await tester.pumpAndSettle();

      expect(find.text('写三行自我介绍'), findsOneWidget);
      expect(find.text('打开简历文档'), findsNothing);
      expect(find.textContaining('刚才：'), findsOneWidget);
    });
  });

  group('换一个（无惩罚，不是跳过）', () {
    testWidgets('同目标的下一步 → 换到没得换了变成「自己写一个」→ 能换回去',
        (tester) async {
      final store = storeWithGoal();
      await pumpApp(tester, store);

      await tester.tap(find.text('换一个'));
      await tester.pumpAndSettle();
      expect(find.text('写三行自我介绍'), findsOneWidget);

      await tester.tap(find.text('换一个'));
      await tester.pumpAndSettle();
      expect(find.text('今天想做的一件小事'), findsOneWidget);
      expect(find.text('换回推荐的那件'), findsOneWidget);

      await tester.tap(find.text('换回推荐的那件'));
      await tester.pumpAndSettle();
      expect(find.text('打开简历文档'), findsOneWidget);
    });

    testWidgets('换一个不产生「跳过」记录，不扣分', (tester) async {
      final store = storeWithGoal();
      await pumpApp(tester, store);

      await tester.tap(find.text('换一个'));
      await tester.pumpAndSettle();

      expect(store.logs, isEmpty);
      expect(store.tasks.every((t) => t.status == TaskStatus.todo), isTrue);
    });

    testWidgets('「跳过今天」记一笔回避信号，不评分、不扣分', (tester) async {
      final store = storeWithGoal();
      await pumpApp(tester, store);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('跳过今天（不记分）'));
      await tester.pumpAndSettle();

      expect(store.tasks.first.status, TaskStatus.skipped);
      expect(store.logs.length, 1);
      expect(store.logs.first.skipped, isTrue);
      expect(store.logs.first.actMastery, 0);
      expect(find.text('已记为「跳过」，不扣分。'), findsOneWidget);
      // 卡片换成了下一件事
      expect(find.text('写三行自我介绍'), findsOneWidget);
    });

    testWidgets('可以改预期、改名', (tester) async {
      final store = storeWithGoal();
      store.recordPrediction(store.tasks.first, mastery: 2, pleasure: 2);
      await pumpApp(tester, store);

      await tester.tap(find.byIcon(Icons.more_vert));
      await tester.pumpAndSettle();
      await tester.tap(find.text('改名'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, '打开简历');
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      expect(find.text('打开简历'), findsOneWidget);
      expect(store.tasks.first.title, '打开简历');
    });
  });

  group('一屏 3 个元素', () {
    testWidgets('睡眠入口：没记 →「记一下」；记过 → 显示效率 +「改一下」',
        (tester) async {
      final store = storeWithGoal();
      await pumpApp(tester, store);

      expect(find.text('昨晚睡得怎么样？'), findsOneWidget);
      expect(find.text('记一下'), findsOneWidget);

      await tester.tap(find.text('记一下'));
      await tester.pumpAndSettle();
      // 进的是精简版录入页
      expect(find.text('睡眠效率'), findsOneWidget);
      await tester.tap(find.text('记下来'));
      await tester.pumpAndSettle();

      expect(find.text('改一下'), findsOneWidget);
      expect(find.text('已记 · 睡眠效率 96%'), findsOneWidget);
    });

    testWidgets('你的证据：一行话', (tester) async {
      final store = AppStore.inMemory();
      final t1 = store.addTask(title: 'a');
      final t2 = store.addTask(title: 'b');
      store.recordPrediction(t1, mastery: 2, pleasure: 2);
      store.completeTask(t1, actMastery: 4, actPleasure: 4);
      store.recordPrediction(t2, mastery: 4, pleasure: 4);
      store.completeTask(t2, actMastery: 3, actPleasure: 3);
      await pumpApp(tester, store);

      expect(find.text('你的证据'), findsOneWidget);
      expect(find.text('这周 2 次里，1 次比你想的更好。'), findsOneWidget);
    });

    testWidgets('愧疚源真的删掉了：未排期列表 / 进度环 / 「今天要做 N」',
        (tester) async {
      final store = AppStore.inMemory();
      // 一条未排期的步骤：以前会出现在「还没排期」列表里
      store.addTask(title: '未排期的事');
      await pumpApp(tester, store);

      expect(find.text('还没排期'), findsNothing);
      expect(find.text('未排期的事'), findsNothing);
      expect(find.text('今天要做'), findsNothing);
      expect(find.byType(ProgressRing), findsNothing);
    });

    testWidgets('右上角是设置；聊天默认不出现，开关打开才出现', (tester) async {
      final store = storeWithGoal();
      await pumpApp(tester, store);

      // 限定在 AppBar 里找：底栏（改成 3 个 Tab 之前）也有同名的图标
      final inAppBar = find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.settings_outlined),
      );
      final chatInAppBar = find.descendant(
        of: find.byType(AppBar),
        matching: find.byIcon(Icons.forum_outlined),
      );
      expect(inAppBar, findsOneWidget);
      expect(chatInAppBar, findsNothing);

      await tester.tap(inAppBar);
      await tester.pumpAndSettle();
      expect(find.text('设置'), findsWidgets);
      await tester.pageBack();
      await tester.pumpAndSettle();

      store.setFeature(AppFeature.chat, true);
      await tester.pumpAndSettle();
      expect(chatInAppBar, findsOneWidget);
    });

    testWidgets('小屏（320×568）不溢出', (tester) async {
      await pumpApp(tester, storeWithGoal(), size: const Size(320, 568));
      expect(tester.takeException(), isNull);

      // 「做完了」弹窗也不溢出
      await tester.tap(find.text('做完了'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
