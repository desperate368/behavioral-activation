// 睡眠录入页的 widget 测试。
//
// 用户就是在这个页面上停掉的：12 个字段的表单，只记了 2 晚。
// 所以这里重点锁：
//   1. 默认只看得到 4 个字段 + 1 个效率数字（其余 8 个折在「详细」里，一个没删）
//   2. 步进按钮真的能改时间，效率当场重算（不是录完才有反馈）
//   3. 时间顺序不合法时兜住，不会算出荒唐的数
//   4. 小屏不溢出（溢出在 widget 测试里是抛异常的）

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ba_app/models.dart';
import 'package:ba_app/pages/sleep_entry_page.dart';
import 'package:ba_app/store.dart';

Future<void> pumpEntry(
  WidgetTester tester,
  AppStore store, {
  SleepEntry? entry,
  Size size = const Size(360, 640),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  addTearDown(store.dispose);
  await tester.pumpWidget(
    StoreScope(
      store: store,
      child: MaterialApp(home: SleepEntryPage(entry: entry)),
    ),
  );
  await tester.pumpAndSettle();
}

/// 点某一行里的某个步进按钮。
Future<void> tapStep(WidgetTester tester, String row, String text) async {
  await tester.tap(
    find.descendant(of: find.byKey(Key('sleep_row_$row')), matching: find.text(text)),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('默认只看得到 4 个字段 + 1 个效率数字', (tester) async {
    await pumpEntry(tester, AppStore.inMemory());

    expect(find.text('上床'), findsOneWidget);
    expect(find.text('睡着'), findsOneWidget);
    expect(find.text('醒来'), findsOneWidget);
    expect(find.text('夜醒'), findsOneWidget);
    expect(find.text('睡眠效率'), findsOneWidget);

    // 默认 23:00 上床、23:20 睡着、07:00 醒 → (480 − 20) / 480 = 95.8%
    expect(find.text('96%'), findsOneWidget);
    expect(find.text('23:00'), findsOneWidget);
    expect(find.text('23:20'), findsOneWidget);
    expect(find.text('07:00'), findsOneWidget);
    expect(find.text('0 分钟'), findsOneWidget);

    // 步长写在按钮上：上床 ±15，其余 ±5
    expect(find.text('−15'), findsOneWidget);
    expect(find.text('+15'), findsOneWidget);
    expect(find.text('−5'), findsNWidgets(3));
    expect(find.text('+5'), findsNWidgets(3));

    // 其余 8 个字段默认看不见（折在「详细」里）
    expect(find.text('关灯'), findsNothing);
    expect(find.text('醒来次数'), findsNothing);
    expect(find.text('睡前看屏幕'), findsNothing);
    expect(find.text('喝了咖啡因'), findsNothing);
    expect(find.text('喝了酒'), findsNothing);
    expect(find.text('白天午睡'), findsNothing);
    expect(find.text('白天困倦程度'), findsNothing);
    expect(find.text('入睡前焦虑程度'), findsNothing);
    // 折叠标题写清楚了里面有什么
    expect(find.textContaining('详细（关灯 / 醒来次数'), findsOneWidget);
  });

  testWidgets('「详细」点开才出现，功能一个都没删', (tester) async {
    await pumpEntry(tester, AppStore.inMemory());

    await tester.tap(find.textContaining('详细（关灯 / 醒来次数'));
    await tester.pumpAndSettle();

    expect(find.text('关灯'), findsOneWidget);
    expect(find.text('醒来次数'), findsOneWidget);
    expect(find.text('睡前看屏幕'), findsOneWidget);
    expect(find.text('喝了咖啡因'), findsOneWidget);
    expect(find.text('喝了酒'), findsOneWidget);
    expect(find.text('白天午睡'), findsOneWidget);
    expect(find.text('白天困倦程度'), findsOneWidget);
    expect(find.text('入睡前焦虑程度'), findsOneWidget);
    expect(find.text('备注'), findsNothing, reason: '备注是输入框，没有标签');
    expect(find.byType(TextField), findsOneWidget, reason: '备注输入框');
  });

  testWidgets('步进按钮改时间，效率当场重算', (tester) async {
    await pumpEntry(tester, AppStore.inMemory());

    // 夜醒 +5 五次 → 25 分钟：(480 − 20 − 25) / 480 = 90.6%
    for (var i = 0; i < 5; i++) {
      await tapStep(tester, '夜醒', '+5');
    }
    expect(find.text('25 分钟'), findsOneWidget);
    expect(find.text('91%'), findsOneWidget);

    // 醒来 +5 → 07:05，卧床 485：(485 − 20 − 25) / 485 = 90.7%
    await tapStep(tester, '醒来', '+5');
    expect(find.text('07:05'), findsOneWidget);
    expect(find.text('91%'), findsOneWidget);
    expect(find.textContaining('卧床 8 小时 5 分'), findsOneWidget);
  });

  testWidgets('改上床时间，睡着跟着挪（差值不变），醒来不动', (tester) async {
    await pumpEntry(tester, AppStore.inMemory());

    await tapStep(tester, '上床', '+15');

    expect(find.text('23:15'), findsOneWidget);
    expect(find.text('23:35'), findsOneWidget, reason: '睡着跟着上床一起挪');
    expect(find.text('07:00'), findsOneWidget, reason: '醒来不动');
    // 潜伏期还是 20 分钟，效率不变
    expect(find.text('96%'), findsOneWidget);
  });

  testWidgets('睡着被调到比上床还早时兜住，不会算出荒唐的数', (tester) async {
    await pumpEntry(tester, AppStore.inMemory());

    // 23:20 睡着，往回按 8 次 → 22:40，比上床 23:00 早 → 夹回 23:00
    for (var i = 0; i < 8; i++) {
      await tapStep(tester, '睡着', '−5');
    }

    // 上床 23:00 和睡着 23:00 各显示一次
    expect(find.text('23:00'), findsNWidgets(2));
    // 潜伏期按 0 算：(480 − 0 − 0) / 480 = 100%
    expect(find.text('100%'), findsOneWidget);
  });

  testWidgets('上床时间跨过午夜后不会把睡着甩到前一天', (tester) async {
    await pumpEntry(tester, AppStore.inMemory());

    // 23:00 → 00:00（4 次 +15）
    for (var i = 0; i < 4; i++) {
      await tapStep(tester, '上床', '+15');
    }

    expect(find.text('00:00'), findsOneWidget);
    expect(find.text('00:20'), findsOneWidget);
    // 卧床 420，潜伏期 20 → 400 / 420 = 95.2%
    expect(find.text('95%'), findsOneWidget);
  });

  testWidgets('夜醒不会减成负数', (tester) async {
    await pumpEntry(tester, AppStore.inMemory());
    // 0 分钟时「−5」是禁用的
    final minus = tester.widget<OutlinedButton>(
      find.descendant(
        of: find.byKey(const Key('sleep_row_夜醒')),
        matching: find.byType(OutlinedButton),
      ).first,
    );
    expect(minus.onPressed, isNull);
  });

  testWidgets('记下来：只存这 4 个字段算出来的东西，关灯没填就是 null',
      (tester) async {
    final store = AppStore.inMemory();
    await pumpEntry(tester, store);

    for (var i = 0; i < 5; i++) {
      await tapStep(tester, '夜醒', '+5');
    }
    await tester.tap(find.text('记下来'));
    await tester.pumpAndSettle();

    expect(store.sleepEntries.length, 1);
    final e = store.sleepEntries.first;
    expect(e.bedTime.hour, 23);
    expect(e.bedTime.minute, 0);
    expect(e.sleepOnset?.hour, 23);
    expect(e.sleepOnset?.minute, 20);
    expect(e.finalWake.hour, 7);
    expect(e.wasoMinutes, 25);
    expect(e.lightsOut, isNull, reason: '没填关灯就是 null，effectiveLightsOut 会兜住');
    expect(e.sleepEfficiency, closeTo(90.6, 0.1));
  });

  testWidgets('上床和醒来相同不能保存', (tester) async {
    final store = AppStore.inMemory();
    await pumpEntry(tester, store);

    // 23:00 → 07:00（32 次 +15），卧床 0
    for (var i = 0; i < 32; i++) {
      await tapStep(tester, '上床', '+15');
    }
    await tester.tap(find.text('记下来'));
    await tester.pumpAndSettle();

    expect(find.text('醒来时间要晚于上床时间（跨夜也算）'), findsOneWidget);
    expect(store.sleepEntries, isEmpty);
  });

  testWidgets('编辑老记录：没记过入睡时间就显示「没记」，不保存就原样不动',
      (tester) async {
    final store = AppStore.inMemory();
    final entry = SleepEntry(
      id: 'old',
      date: DateTime(2026, 12, 5),
      bedTime: DateTime(2026, 12, 4, 23, 30),
      finalWake: DateTime(2026, 12, 5, 7, 10),
      wasoMinutes: 20,
      screenMinutes: 45,
      caffeine: true,
      note: '半夜醒了',
    );
    store.addSleepEntry(entry);
    await pumpEntry(tester, store, entry: entry);

    expect(find.text('23:30'), findsOneWidget);
    expect(find.text('没记'), findsOneWidget);
    expect(find.text('20 分钟'), findsOneWidget);
    // 没记入睡时间 → 潜伏期按 0 算：(460 − 20) / 460 = 95.7%
    expect(find.text('96%'), findsOneWidget);

    // 什么都不改直接保存：入睡时间仍然是 null（不替用户编一个）
    await tester.tap(find.text('保存修改'));
    await tester.pumpAndSettle();
    expect(store.sleepEntries.first.sleepOnset, isNull);
    expect(store.sleepEntries.first.screenMinutes, 45);
    expect(store.sleepEntries.first.caffeine, isTrue);
    expect(store.sleepEntries.first.note, '半夜醒了');
  });

  testWidgets('小屏（320×568）不溢出', (tester) async {
    await pumpEntry(tester, AppStore.inMemory(), size: const Size(320, 568));
    expect(tester.takeException(), isNull);

    // 「详细」展开后也不溢出（小屏上折叠条在屏幕外，先滚进来再点）
    final fold = find.textContaining('详细（关灯 / 醒来次数');
    await tester.ensureVisible(fold);
    await tester.pumpAndSettle();
    await tester.tap(fold);
    await tester.pumpAndSettle();
    expect(find.text('喝了咖啡因'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
