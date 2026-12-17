// 回顾页的 widget 测试。
//
// 这一页原来最重（8 个区块）。现在锁：
//   1. 只剩 2 张图 + 3 个折叠，折叠默认收起、标题写清楚里面有什么
//   2. 删掉的真的删了（3 个统计框、「预期 vs 实际」卡片），内容并进了图下面那句话
//   3. 睡眠卡片是睡眠页的入口，结论跟着 CBT-I 的规则走（少于 3 晚不给建议）
//   4. AI 洞察是高级功能，默认不出现

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ba_app/main.dart';
import 'package:ba_app/models.dart';
import 'package:ba_app/pages/review_page.dart';
import 'package:ba_app/pages/sleep_page.dart';
import 'package:ba_app/store.dart';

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
  await tester.tap(find.text('回顾'));
  await tester.pumpAndSettle();
}

/// 只在回顾页里找（底栏的 Tab 名字可能和页面里的词撞，改成 3 个 Tab 之前尤其容易）。
Finder onReview(Finder f) =>
    find.descendant(of: find.byType(ReviewPage), matching: f);

/// 回顾页的 ListView 是懒构建的：两张图占了大半屏，折叠条在屏幕外时根本没 build。
/// 所以断言折叠之前先滚过去（真实用户也是滚下去才看到）。
Future<void> scrollTo(WidgetTester tester, Finder finder) async {
  await tester.scrollUntilVisible(
    finder,
    120,
    scrollable: onReview(find.byType(Scrollable)).first,
  );
  await tester.pumpAndSettle();
}

/// 一条记了预期、实际比预期好的记录。
AppStore storeWithOneLog() {
  final store = AppStore.inMemory();
  final g = store.addGoal('投简历');
  final t = store.addTask(goalId: g.id, title: '打开简历文档');
  store.recordPrediction(t, mastery: 2, pleasure: 1);
  store.completeTask(t, actMastery: 4, actPleasure: 2, minutes: 5);
  return store;
}

SleepEntry night({required int daysAgo, int onsetMinute = 20, int waso = 20}) {
  final wakeDay = DateTime.now().subtract(Duration(days: daysAgo));
  final day = DateTime(wakeDay.year, wakeDay.month, wakeDay.day);
  return SleepEntry(
    id: 's$daysAgo',
    date: day,
    bedTime: DateTime(day.year, day.month, day.day, 23, 0),
    sleepOnset: DateTime(day.year, day.month, day.day, 23, onsetMinute),
    finalWake: DateTime(day.year, day.month, day.day, 7, 0),
    wasoMinutes: waso,
  );
}

void main() {
  group('2 张图 + 3 个折叠', () {
    testWidgets('默认只看得到两张图和三个折叠标题', (tester) async {
      await pumpApp(tester, storeWithOneLog());

      // 两张图
      expect(find.text('掌控感 × 愉悦感'), findsOneWidget);
      expect(onReview(find.text('睡眠')), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);

      // 三个折叠标题（写清楚里面有什么）
      await scrollTo(tester, find.text('行为配比检查'));
      expect(find.text('行为配比检查'), findsOneWidget);
      expect(find.text('目标：完成 0 · 放下 0'), findsOneWidget);
      expect(find.text('记录明细（1 条）'), findsOneWidget);

      // 折叠里的内容默认看不见
      expect(find.text('掌控感活动（掌控 ≥ 4）'), findsNothing);
      expect(find.text('纯愉悦活动（掌控 ≤ 2 且愉悦 ≥ 4）'), findsNothing);
      expect(find.text('打开简历文档'), findsNothing);
      expect(find.text('这段时间没有结束的目标。'), findsNothing);
    });

    testWidgets('删掉的真的删了：3 个统计框、「预期 vs 实际」卡片', (tester) async {
      await pumpApp(tester, storeWithOneLog());

      expect(find.text('预期 vs 实际'), findsNothing);
      expect(find.text('记录'), findsNothing);
      expect(find.text('/5'), findsNothing);
    });

    testWidgets('图下面那两行把数字和结论说完了', (tester) async {
      await pumpApp(tester, storeWithOneLog());

      expect(find.text('1 次 · 掌控 4.0 · 愉悦 2.0'), findsOneWidget);
      expect(find.text('其中 1 次比你想的更好'), findsOneWidget);
    });

    testWidgets('攒够 3 次「比你想的更好」会点出这是系统性偏差', (tester) async {
      final store = AppStore.inMemory();
      for (var i = 0; i < 3; i++) {
        final t = store.addTask(title: '第 $i 件');
        store.recordPrediction(t, mastery: 2, pleasure: 2);
        store.completeTask(t, actMastery: 4, actPleasure: 4);
      }
      await pumpApp(tester, store);

      expect(find.textContaining('其中 3 次比你想的更好。这不是巧合'), findsOneWidget);
    });

    testWidgets('只有一部分记了预期 → 说清楚是「记了预期的那几次里」', (tester) async {
      final store = AppStore.inMemory();
      final t1 = store.addTask(title: 'a');
      store.recordPrediction(t1, mastery: 2, pleasure: 2);
      store.completeTask(t1, actMastery: 4, actPleasure: 4);
      store.completeTask(store.addTask(title: 'b'), actMastery: 3, actPleasure: 3);
      await pumpApp(tester, store);

      expect(find.text('记了预期的 1 次里，1 次比你想的更好'), findsOneWidget);
    });

    testWidgets('一次预期都没记 → 给引导，不留白', (tester) async {
      final store = AppStore.inMemory();
      store.completeTask(store.addTask(title: 'a'), actMastery: 3, actPleasure: 3);
      await pumpApp(tester, store);

      expect(find.textContaining('还没有记过预期'), findsOneWidget);
    });

    testWidgets('完全没有记录 → 散点图位置给引导，两张图和折叠都还在', (tester) async {
      await pumpApp(tester, AppStore.inMemory());

      expect(find.textContaining('这里就会长出你的行为地图'), findsOneWidget);
      expect(onReview(find.text('睡眠')), findsOneWidget);
      await scrollTo(tester, find.text('记录明细（0 条）'));
      expect(find.text('记录明细（0 条）'), findsOneWidget);
      // 滚到「记录明细」时，「行为配比检查」就在它上面 —— 真的不存在，而不是没 build
      expect(find.text('行为配比检查'), findsNothing, reason: '没有记录时配比检查没意义');
    });
  });

  group('折叠点开才出现', () {
    testWidgets('行为配比检查', (tester) async {
      await pumpApp(tester, storeWithOneLog());

      await scrollTo(tester, find.text('行为配比检查'));
      await tester.tap(find.text('行为配比检查'));
      await tester.pumpAndSettle();

      expect(find.text('掌控感活动（掌控 ≥ 4）'), findsOneWidget);
      expect(find.text('纯愉悦活动（掌控 ≤ 2 且愉悦 ≥ 4）'), findsOneWidget);
      expect(find.text('1 / 1'), findsOneWidget);
    });

    testWidgets('记录明细', (tester) async {
      await pumpApp(tester, storeWithOneLog());

      await scrollTo(tester, find.text('记录明细（1 条）'));
      await tester.tap(find.text('记录明细（1 条）'));
      await tester.pumpAndSettle();

      expect(find.text('打开简历文档'), findsOneWidget);
      expect(find.textContaining('预期1/2→实际2/4'), findsOneWidget);
    });

    testWidgets('目标结局：完成 / 放下 / 原因分布', (tester) async {
      final store = storeWithOneLog();
      store.dropGoal(store.addGoal('学钢琴'), reason: '太难了');
      store.dropGoal(store.addGoal('学法语'), reason: '太难了');
      final b = store.addGoal('整理房间');
      store.finishGoal(b, mastery: 4, pleasure: 3);
      await pumpApp(tester, store);

      await scrollTo(tester, find.text('目标：完成 1 · 放下 2'));
      expect(find.text('目标：完成 1 · 放下 2'), findsOneWidget);

      await tester.tap(find.text('目标：完成 1 · 放下 2'));
      await tester.pumpAndSettle();

      expect(find.text('放下的原因'), findsOneWidget);
      expect(find.text('太难了'), findsOneWidget);
      // 同一个原因出现 2 次以上才会给针对性解读（「太难了」和「目标变了」完全不同）
      expect(find.textContaining('目标定得太大'), findsOneWidget);
      expect(find.text('整理房间'), findsOneWidget);
    });
  });

  group('睡眠卡片', () {
    testWidgets('没有记录 → 「还没有睡眠记录」，趋势图位置给引导', (tester) async {
      await pumpApp(tester, storeWithOneLog());

      expect(find.text('还没有睡眠记录'), findsOneWidget);
      expect(find.text('记满 2 晚就能看到趋势'), findsOneWidget);
    });

    testWidgets('2 晚 → 说效率 + 还差 1 晚，不给调整建议', (tester) async {
      final store = storeWithOneLog();
      store.addSleepEntry(night(daysAgo: 0));
      store.addSleepEntry(night(daysAgo: 1));
      await pumpApp(tester, store);

      // 卧床 480，入睡用时 20，夜醒 20 → (480−40)/480 = 91.7%
      expect(find.text('效率 92% · 还差 1 晚才给建议'), findsOneWidget);
      expect(find.text('记满 2 晚就能看到趋势'), findsNothing, reason: '2 晚已经能画趋势');
    });

    testWidgets('3 晚且效率 ≥ 85% → 可以提前 15 分钟上床', (tester) async {
      final store = storeWithOneLog();
      for (var i = 0; i < 3; i++) {
        store.addSleepEntry(night(daysAgo: i));
      }
      await pumpApp(tester, store);

      expect(find.text('效率 92% · 可以提前 15 分钟上床'), findsOneWidget);
    });

    testWidgets('3 晚且效率 < 80% → 推迟 15 分钟上床', (tester) async {
      final store = storeWithOneLog();
      for (var i = 0; i < 3; i++) {
        store.addSleepEntry(night(daysAgo: i, onsetMinute: 90, waso: 60));
      }
      await pumpApp(tester, store);

      // 卧床 480，入睡用时 90，夜醒 60 → 330/480 = 68.75%
      expect(find.text('效率 69% · 推迟 15 分钟上床'), findsOneWidget);
    });

    testWidgets('点卡片进睡眠页（睡眠从 Tab 降级成入口）', (tester) async {
      await pumpApp(tester, storeWithOneLog());

      await tester.tap(onReview(find.text('睡眠')));
      await tester.pumpAndSettle();

      expect(find.byType(SleepPage), findsOneWidget);
      expect(find.text('CBT-I：按睡眠效率调整作息'), findsOneWidget);
    });
  });

  group('时间筛选', () {
    testWidgets('7 天 / 30 天 / 全部', (tester) async {
      final store = AppStore.inMemory();
      store.addLog(ActivityLog(
        id: 'old',
        title: '十天前的',
        actMastery: 3,
        actPleasure: 3,
        doneAt: DateTime.now().subtract(const Duration(days: 10)),
      ));
      store.completeTask(store.addTask(title: '今天的'), actMastery: 5, actPleasure: 5);
      await pumpApp(tester, store);

      expect(find.text('2 次 · 掌控 3.0 · 愉悦 3.0'), findsNothing);
      expect(find.text('1 次 · 掌控 5.0 · 愉悦 5.0'), findsOneWidget);

      await tester.tap(find.text('30 天'));
      await tester.pumpAndSettle();

      expect(find.text('2 次 · 掌控 4.0 · 愉悦 4.0'), findsOneWidget);
    });
  });

  group('AI 洞察是高级功能', () {
    testWidgets('默认不出现；开关打开才出现', (tester) async {
      final store = storeWithOneLog();
      await pumpApp(tester, store);

      expect(find.text('让 AI 读一遍这段时间的记录'), findsNothing);

      store.setFeature(AppFeature.insights, true);
      await tester.pumpAndSettle();
      await scrollTo(tester, find.text('让 AI 读一遍这段时间的记录'));

      expect(find.text('让 AI 读一遍这段时间的记录'), findsOneWidget);
      expect(find.text('开始读'), findsNothing, reason: '折叠默认收起');

      await tester.tap(find.text('让 AI 读一遍这段时间的记录'));
      await tester.pumpAndSettle();
      expect(find.text('开始读'), findsOneWidget);
    });
  });

  testWidgets('小屏（320×568）不溢出', (tester) async {
    await pumpApp(tester, storeWithOneLog(), size: const Size(320, 568));
    expect(tester.takeException(), isNull);
  });
}
