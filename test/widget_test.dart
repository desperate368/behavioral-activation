// BA App 的 Widget 测试：覆盖「完成 → 记掌控感/愉悦感 → 计入目标进度」这条主链路，
// 以及回顾页的散点图数据。

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ba_app/main.dart';
import 'package:ba_app/models.dart';
import 'package:ba_app/store.dart';

/// 构造一个带数据的 store（纯内存，不落盘）。
///
/// 注意：必须用 AppStore.inMemory()，不能用 load()——
/// path_provider 在 flutter_tester 下没有平台实现，平台通道永远不会回复。
Future<AppStore> buildStore() async {
  final store = AppStore.inMemory();
  final goal = store.addGoal('投简历', why: '想换工作');
  final t1 = store.addTask(
    goalId: goal.id,
    title: '打开简历文档',
    estMinutes: 5,
    scheduledAt: DateTime.now(),
  );
  store.addTask(
    goalId: goal.id,
    title: '写三行自我介绍',
    estMinutes: 15,
    scheduledAt: DateTime.now(),
  );
  store.setTaskStatus(t1, TaskStatus.done);
  store.addLog(ActivityLog(
    id: 'l1',
    taskId: t1.id,
    goalId: goal.id,
    title: t1.title,
    actMastery: 4,
    actPleasure: 2,
    predMastery: 2,
    predPleasure: 1,
    minutes: 5,
  ));
  return store;
}

/// 用手机尺寸的测试表面渲染（默认 800x600 放不下 ListView 的下半部分）。
Future<void> pumpApp(WidgetTester tester, AppStore store) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(store.dispose);
  await tester.pumpWidget(BaApp(store: store));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('底栏只有 3 个 Tab：今天 / 方向 / 回顾', (WidgetTester tester) async {
    final store = await buildStore();
    await pumpApp(tester, store);

    final nav = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(nav.destinations.length, 3);
    final labels = nav.destinations
        .map((d) => (d as NavigationDestination).label)
        .toList();
    expect(labels, ['今天', '方向', '回顾']);

    // 设置不在底栏，在「今天」右上角
    expect(find.byIcon(Icons.settings_outlined), findsOneWidget);
    // 睡眠、聊天从 Tab 降级成入口 / 高级功能
    expect(find.text('睡眠'), findsNothing);
    expect(find.text('聊天'), findsNothing);

    // 三个 Tab 都能来回切
    await tester.tap(find.text('方向'));
    await tester.pumpAndSettle();
    expect(find.text('投简历'), findsOneWidget);

    await tester.tap(find.text('回顾'));
    await tester.pumpAndSettle();
    expect(find.text('掌控感 × 愉悦感'), findsOneWidget);

    await tester.tap(find.text('今天'));
    await tester.pumpAndSettle();
    expect(find.text('今天做一件事'), findsOneWidget);
  });

  testWidgets('目标进度按已完成子任务计算', (WidgetTester tester) async {
    final store = await buildStore();
    await pumpApp(tester, store);

    await tester.tap(find.text('方向'));
    await tester.pumpAndSettle();

    expect(find.text('投简历'), findsOneWidget);
    expect(find.textContaining('1 / 2 个小步骤完成'), findsOneWidget);
    expect(store.goalProgress(store.goals.first.id), 0.5);
  });

  test('日志的预期偏差计算正确', () {
    final log = ActivityLog(
      id: 'x',
      title: 't',
      predPleasure: 1,
      actPleasure: 3,
      predMastery: 2,
      actMastery: 4,
    );
    expect(log.pleasureGap, 2);
    expect(log.masteryGap, 2);
  });

  test('导出 JSON 可以再导入回来（合并模式不丢数据）', () async {
    final store = AppStore.inMemory();
    store.addGoal('目标A', why: '理由');
    final t = store.addTask(goalId: store.goals.first.id, title: '步骤1');
    store.setTaskStatus(t, TaskStatus.done);
    store.addLog(ActivityLog(id: 'l1', title: '做了件事', actMastery: 4));

    final json = store.exportJson();
    expect(json.contains('目标A'), isTrue);

    // 新 store，模拟「换了设备 / 重装后恢复」
    final fresh = AppStore.inMemory();
    final ok = await fresh.importJson(json, merge: true);
    expect(ok, isTrue);
    expect(fresh.goals.length, 1);
    expect(fresh.goals.first.title, '目标A');
    expect(fresh.tasks.length, 1);
    expect(fresh.logs.length, 1);
    expect(fresh.logs.first.title, '做了件事');
  });

  test('替换模式会清空原有数据', () async {
    final store = AppStore.inMemory();
    store.addGoal('旧目标');
    final backup = AppStore.inMemory();
    backup.addGoal('备份里的目标');

    final ok = await store.importJson(backup.exportJson(), merge: false);
    expect(ok, isTrue);
    expect(store.goals.length, 1);
    expect(store.goals.first.title, '备份里的目标');
  });

  test('导入非法内容会失败而不是损坏数据', () async {
    final store = AppStore.inMemory();
    store.addGoal('原目标');
    final ok = await store.importJson('这不是 JSON', merge: true);
    expect(ok, isFalse);
    expect(store.goals.length, 1);
    expect(store.goals.first.title, '原目标');
  });

  test('profile 序列化后可还原', () {
    final p = LlmProfile(
      id: 'minimax',
      name: 'MiniMax',
      baseUrl: 'https://api.minimax.chat/v1',
      model: 'MiniMax-M3.1-Flash',
      apiKey: 'sk-test',
      groupId: 'g1',
      isDefault: true,
    );
    final back = LlmProfile.fromJson(p.toJson());
    expect(back.baseUrl, p.baseUrl);
    expect(back.model, p.model);
    expect(back.apiKey, p.apiKey);
    expect(back.groupId, p.groupId);
    expect(back.isDefault, isTrue);
  });

  test('内置厂商预设包含 MiniMax 且默认选中', () {
    final profiles = defaultProfiles();
    expect(profiles.first.name, 'MiniMax');
    expect(profiles.first.isDefault, isTrue);
    expect(profiles.map((p) => p.name), contains('DeepSeek'));
  });
}
