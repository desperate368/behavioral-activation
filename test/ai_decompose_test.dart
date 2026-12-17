// AI 拆解的 widget 测试：用 mock HTTP 假装 LLM，不打真接口。
//
// 重点回归两个曾经踩过的坑：
//   1. AI 拆出来的步骤**默认应该全选**——用户点一下「加入」就能用，
//      而不是要手动勾 7 个复选框（按钮还会显示「加入 0 个步骤」并且禁用）。
//   2. 取消勾选某一步后，「加入 N 个步骤」里的 N 要跟着变。

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ba_app/models.dart';
import 'package:ba_app/pages/goals_page.dart';
import 'package:ba_app/store.dart';

/// 返回 3 个合规步骤的假 LLM。
MockClient mockLlm({int steps = 3}) {
  return MockClient((req) async {
    final payload = {
      'thinking': '先做最小的一步，再一步步推进',
      'steps': [
        for (var i = 1; i <= steps; i++)
          {
            'title': '第 $i 步：做点具体的事',
            'minutes': 5,
            'note': '做完就算完成',
          },
      ],
    };
    return http.Response(
      jsonEncode({
        'choices': [
          {
            'finish_reason': 'stop',
            'message': {'content': jsonEncode(payload)},
          }
        ]
      }),
      200,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  });
}

/// 带一个目标和 API Key 的内存 store（没有 Key 的话 LlmClient 会直接报错）。
AppStore buildStore() {
  final store = AppStore.inMemory();
  store.addGoal('投简历', why: '想换工作');
  final p = store.defaultProfile;
  store.saveProfile(LlmProfile(
    id: p.id,
    name: p.name,
    baseUrl: p.baseUrl,
    model: p.model,
    apiKey: 'test-key',
    reasoningEffort: p.reasoningEffort,
    isDefault: true,
  ));
  return store;
}

Future<void> pumpGoalDetail(
  WidgetTester tester,
  AppStore store,
  http.Client client,
) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(store.dispose);

  final goal = store.goals.first;
  await tester.pumpWidget(
    StoreScope(
      store: store,
      child: MaterialApp(home: GoalDetailPage(goalId: goal.id, httpClient: client)),
    ),
  );
  await tester.pumpAndSettle();
}

/// AI 拆解折在「▸ 让 AI 拆一下」里：先点开折叠，才看得到按钮。
Future<void> openAiFold(WidgetTester tester) async {
  await tester.tap(find.text('让 AI 拆一下'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('AI 拆解出来的步骤默认全选，「加入 N 个步骤」直接可点', (WidgetTester tester) async {
    final store = buildStore();
    await pumpGoalDetail(tester, store, mockLlm());

    // 用 textContaining：按钮文案会随「有没有拆过」变（「AI 拆解成小步骤（可选）」/「让 AI 再拆一次」），
    // 这个测试关心的是「默认全选」，不是文案本身。
    await openAiFold(tester);
    await tester.tap(find.textContaining('AI 拆解成小步骤'));
    await tester.pumpAndSettle();

    // 底部确认面板出现了
    expect(find.text('AI 的拆解思路'), findsOneWidget);

    // 三个步骤都在
    expect(find.text('第 1 步：做点具体的事'), findsOneWidget);
    expect(find.text('第 3 步：做点具体的事'), findsOneWidget);

    // 关键：默认全选 → 按钮显示 3 且可点（不是「加入 0 个步骤」）
    expect(find.text('加入 3 个步骤'), findsOneWidget);

    final btn = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('加入 3 个步骤'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(btn.onPressed, isNotNull, reason: '默认全选时按钮应该可点');

    // 三个复选框都是选中态
    final boxes = tester.widgetList<CheckboxListTile>(find.byType(CheckboxListTile));
    expect(boxes.length, 3);
    for (final b in boxes) {
      expect(b.value, isTrue, reason: 'AI 拆出来的步骤应该默认勾上');
    }
  });

  testWidgets('取消勾选某一步后，计数和实际加入的步骤都跟着变', (WidgetTester tester) async {
    final store = buildStore();
    await pumpGoalDetail(tester, store, mockLlm());

    await openAiFold(tester);
    await tester.tap(find.textContaining('AI 拆解成小步骤'));
    await tester.pumpAndSettle();

    // 取消勾选第 2 步
    await tester.tap(find.text('第 2 步：做点具体的事'));
    await tester.pumpAndSettle();

    expect(find.text('加入 2 个步骤'), findsOneWidget);

    await tester.tap(find.text('加入 2 个步骤'));
    await tester.pumpAndSettle();

    // 只加入了 2 条小步骤
    expect(store.tasks.length, 2);
    expect(store.tasks.map((t) => t.title).toList(), isNot(contains('第 2 步：做点具体的事')));
  });

  testWidgets('取消勾选全部步骤时按钮禁用', (WidgetTester tester) async {
    final store = buildStore();
    await pumpGoalDetail(tester, store, mockLlm());

    await openAiFold(tester);
    await tester.tap(find.textContaining('AI 拆解成小步骤'));
    await tester.pumpAndSettle();

    for (var i = 1; i <= 3; i++) {
      await tester.tap(find.text('第 $i 步：做点具体的事'));
      await tester.pumpAndSettle();
    }

    expect(find.text('加入 0 个步骤'), findsOneWidget);
    final btn = tester.widget<FilledButton>(
      find.ancestor(
        of: find.text('加入 0 个步骤'),
        matching: find.byType(FilledButton),
      ),
    );
    expect(btn.onPressed, isNull);
  });
}
