// 设置页的 widget 测试。
//
// 决策 6：MiniMax 的三个域名合并成 1 项 —— 用户得自己挑一个域名、挑错了还不知道，
//         改成下拉里只有一项，App 内部按 cn → minimaxi → chat 自动重试。
// 决策 4：高级功能保留代码、默认隐藏，在「设置 → 高级功能」里逐个开关，开关要真的生效。

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:ba_app/models.dart';
import 'package:ba_app/pages/settings_page.dart';
import 'package:ba_app/store.dart';

Future<void> pumpSettings(
  WidgetTester tester,
  AppStore store, {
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
      child: const MaterialApp(home: SettingsPage()),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  group('一屏之内只看得到「厂商：MiniMax」', () {
    testWidgets('AI 区只有厂商一行可见，其余都是折叠标题', (tester) async {
      final store = AppStore.inMemory();
      await pumpSettings(tester, store);

      expect(find.byKey(const Key('provider_row')), findsOneWidget);
      expect(find.text('厂商'), findsOneWidget);
      expect(find.text('MiniMax'), findsOneWidget, reason: '只有厂商那一行');

      expect(find.text('高级（BaseUrl / 模型 / Key / 推理强度）'), findsOneWidget);
      expect(find.text('其他厂商…（6 个）'), findsOneWidget);
      expect(find.text('备份与恢复'), findsOneWidget);
      expect(find.text('高级功能（默认全关）'), findsOneWidget);
      expect(find.text('关于'), findsOneWidget);

      // 折叠里的东西默认看不见
      expect(find.text('DeepSeek'), findsNothing);
      expect(find.text('添加厂商配置'), findsNothing);
      expect(find.text('本地存储'), findsNothing);
      expect(find.text('复制备份'), findsNothing);
      expect(find.text('AI 聊天'), findsNothing);
    });

    testWidgets('厂商下拉里只有 1 项：MiniMax', (tester) async {
      final store = AppStore.inMemory();
      await pumpSettings(tester, store);

      await tester.tap(find.byKey(const Key('provider_row')));
      await tester.pumpAndSettle();

      expect(find.text('选择厂商'), findsOneWidget);
      // 厂商那一行 + 下拉里那一项 = 2 处；下拉里只有这一项
      expect(find.text('MiniMax'), findsNWidgets(2));
      expect(find.byType(ListTile), findsOneWidget);
      expect(find.text('DeepSeek'), findsNothing);
      expect(find.text('OpenAI'), findsNothing);
      expect(find.text('智谱'), findsNothing);
      expect(find.text('三个域名自动重试（cn → minimaxi → chat）'), findsOneWidget);
    });

    testWidgets('选 MiniMax → 默认厂商指向 cn 域名那条', (tester) async {
      final store = AppStore.inMemory();
      store.setDefaultProfile('deepseek');
      await pumpSettings(tester, store);
      expect(find.text('DeepSeek'), findsOneWidget, reason: '厂商行显示当前厂商');

      await tester.tap(find.byKey(const Key('provider_row')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MiniMax').last);
      await tester.pumpAndSettle();

      expect(store.defaultProfile.id, 'minimax');
      expect(store.defaultProfile.baseUrl, 'https://api.minimax.cn/v1');
      expect(find.text('MiniMax'), findsOneWidget);
    });

    testWidgets('MiniMax 的三条（三个域名）不出现在「其他厂商…」里', (tester) async {
      final store = AppStore.inMemory();
      await pumpSettings(tester, store);

      await tester.tap(find.text('其他厂商…（6 个）'));
      await tester.pumpAndSettle();

      // 6 个别的厂商都在
      for (final name in [
        'DeepSeek',
        'OpenAI',
        '智谱 GLM',
        '阿里百炼（通义千问）',
        '硅基流动',
        '自定义 / 本地代理',
      ]) {
        expect(find.text(name), findsOneWidget, reason: name);
      }
      // MiniMax 的备用域名预设不在这儿（它们和 cn 那条是同一个厂商）
      expect(find.textContaining('备用域名'), findsNothing);
      expect(find.text('添加厂商配置'), findsOneWidget);
    });

    testWidgets('从别的厂商切回 MiniMax：Key 自动带过来，不用重填', (tester) async {
      final store = AppStore.inMemory();
      final alt = store.profiles.firstWhere((p) => p.id == 'minimaxi');
      alt.apiKey = 'sk-from-alt';
      store.setDefaultProfile('minimaxi');
      await pumpSettings(tester, store);

      await tester.tap(find.byKey(const Key('provider_row')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('MiniMax').last);
      await tester.pumpAndSettle();

      expect(store.defaultProfile.id, 'minimax');
      expect(store.defaultProfile.apiKey, 'sk-from-alt');
    });

    testWidgets('小屏不溢出', (tester) async {
      await pumpSettings(tester, AppStore.inMemory(), size: const Size(320, 568));
      expect(tester.takeException(), isNull);
    });
  });

  group('折叠点开才出现，功能一个都没删', () {
    testWidgets('高级：BaseUrl / 模型 / Key / 推理强度 + 测试连接 + 可用模型',
        (tester) async {
      await pumpSettings(tester, AppStore.inMemory());

      await tester.tap(find.text('高级（BaseUrl / 模型 / Key / 推理强度）'));
      await tester.pumpAndSettle();

      expect(find.text('测试连接'), findsOneWidget);
      expect(find.text('可用模型'), findsOneWidget);
      // 厂商那一行 + 折叠里的配置卡片
      expect(find.text('MiniMax'), findsNWidgets(2));
      expect(find.textContaining('https://api.minimax.cn/v1'), findsOneWidget);
    });

    testWidgets('API Key 输入框有粘贴 / 复制按钮', (tester) async {
      await pumpSettings(tester, AppStore.inMemory());

      await tester.tap(find.text('高级（BaseUrl / 模型 / Key / 推理强度）'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();

      // 关键：必须提供「粘贴」「复制」按钮，用户才不用在安全键盘里选中文本
      expect(find.text('粘贴'), findsOneWidget);
      expect(find.text('复制'), findsOneWidget);
      expect(find.text('API Key'), findsOneWidget);
    });

    testWidgets('API Key 可以通过粘贴按钮从剪贴板填入', (tester) async {
      final store = AppStore.inMemory();
      await pumpSettings(tester, store);

      await tester.tap(find.text('高级（BaseUrl / 模型 / Key / 推理强度）'));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();

      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.getData') {
            return <String, dynamic>{'text': 'sk-test-1234567890'};
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));

      await tester.tap(find.text('粘贴'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('保存'));
      await tester.pumpAndSettle();

      // 保存后卡片上应显示掩码，且长度信息正确
      expect(find.textContaining('••••••••'), findsWidgets);
      expect(store.defaultProfile.apiKey, 'sk-test-1234567890');
    });

    testWidgets('备份与恢复：本地存储 + 复制备份 / 从剪贴板恢复 / 导出 JSON',
        (tester) async {
      await pumpSettings(tester, AppStore.inMemory());

      await tester.tap(find.text('备份与恢复'));
      await tester.pumpAndSettle();

      expect(find.text('本地存储'), findsOneWidget);
      expect(find.text('复制路径'), findsOneWidget);
      expect(find.text('导出 JSON'), findsOneWidget);
      expect(find.text('复制备份'), findsOneWidget);
      expect(find.text('从剪贴板恢复'), findsOneWidget);
    });

    testWidgets('关于', (tester) async {
      await pumpSettings(tester, AppStore.inMemory());
      await tester.tap(find.text('关于'));
      await tester.pumpAndSettle();
      expect(find.textContaining('行为激活（BA）自用工具'), findsOneWidget);
    });
  });

  group('高级功能开关真的生效', () {
    testWidgets('三个开关默认全关', (tester) async {
      await pumpSettings(tester, AppStore.inMemory());

      await tester.tap(find.text('高级功能（默认全关）'));
      await tester.pumpAndSettle();

      final boxes = tester.widgetList<CheckboxListTile>(
        find.byType(CheckboxListTile),
      );
      expect(boxes.length, 3);
      for (final b in boxes) {
        expect(b.value, isFalse);
      }
      for (final f in AppFeature.values) {
        expect(find.text(f.label), findsOneWidget);
        expect(find.text(f.hint), findsOneWidget);
      }
    });

    testWidgets('每个开关只影响自己', (tester) async {
      final store = AppStore.inMemory();
      await pumpSettings(tester, store);

      await tester.tap(find.text('高级功能（默认全关）'));
      await tester.pumpAndSettle();
      final box = find.byKey(const Key('feature_chat'));
      await tester.ensureVisible(box);
      await tester.pumpAndSettle();
      await tester.tap(box);
      await tester.pumpAndSettle();

      expect(store.features.chat, isTrue);
      expect(store.features.memory, isFalse);
      expect(store.features.insights, isFalse);
    });
  });
}
