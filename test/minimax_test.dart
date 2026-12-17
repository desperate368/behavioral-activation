// MiniMax 三个域名合并成一项的测试。
//
// 现状（v19）：设置页有 9 个预设，其中 3 个其实都是 MiniMax
// （api.minimax.cn / api.minimaxi.com / api.minimax.chat），用户得自己挑一个，
// 挑错了还不知道。改成：界面上只有一项「MiniMax」，
// App 内部按 cn → minimaxi → chat 的顺序自动重试。

import 'package:flutter_test/flutter_test.dart';

import 'package:ba_app/models.dart';
import 'package:ba_app/store.dart';

void main() {
  group('哪些算 MiniMax', () {
    test('三个域名都认', () {
      expect(isMiniMaxBaseUrl('https://api.minimax.cn/v1'), isTrue);
      expect(isMiniMaxBaseUrl('https://api.minimaxi.com/v1'), isTrue);
      expect(isMiniMaxBaseUrl('https://api.minimax.chat/v1'), isTrue);
      // 带尾斜杠也认
      expect(isMiniMaxBaseUrl('https://api.minimax.cn/v1/'), isTrue);
    });

    test('国际站和别的厂商不认', () {
      // 国际站不认中国区 Key（401），不能混进重试列表
      expect(isMiniMaxBaseUrl('https://api.minimax.io/v1'), isFalse);
      expect(isMiniMaxBaseUrl('https://api.deepseek.com/v1'), isFalse);
      expect(isMiniMaxBaseUrl('http://10.0.2.2:3400/v1'), isFalse);
      expect(isMiniMaxBaseUrl(''), isFalse);
    });

    test('内置的三个预设 id 都认', () {
      for (final p in defaultProfiles()) {
        if (kMiniMaxProfileIds.contains(p.id)) {
          expect(isMiniMaxProfile(p), isTrue, reason: p.id);
        } else {
          expect(isMiniMaxProfile(p), isFalse, reason: p.id);
        }
      }
    });
  });

  group('重试顺序', () {
    test('cn 开头：cn → minimaxi → chat', () {
      expect(miniMaxCandidates('https://api.minimax.cn/v1'), [
        'https://api.minimax.cn/v1',
        'https://api.minimaxi.com/v1',
        'https://api.minimax.chat/v1',
      ]);
    });

    test('用户之前选了备用域名：从它开始，剩下两个按固定顺序接上', () {
      expect(miniMaxCandidates('https://api.minimaxi.com/v1'), [
        'https://api.minimaxi.com/v1',
        'https://api.minimax.chat/v1',
        'https://api.minimax.cn/v1',
      ]);
    });

    test('非 MiniMax 厂商只有它自己一个（不替用户猜）', () {
      expect(miniMaxCandidates('https://api.deepseek.com/v1'),
          ['https://api.deepseek.com/v1']);
      expect(miniMaxCandidates('http://127.0.0.1:3400/v1'),
          ['http://127.0.0.1:3400/v1']);
    });
  });

  group('切到 MiniMax', () {
    test('默认指向 cn 那条', () {
      final store = AppStore.inMemory();
      store.setDefaultProfile('deepseek');
      expect(store.defaultProfile.id, 'deepseek');

      store.useMiniMax();

      expect(store.defaultProfile.id, 'minimax');
      expect(store.miniMaxProfile.id, 'minimax');
    });

    test('用户在备用域名上填过的 Key 自动带到 cn，不用重填', () {
      final store = AppStore.inMemory();
      final alt = store.profiles.firstWhere((p) => p.id == 'minimaxi');
      alt.apiKey = 'sk-from-alt';
      alt.groupId = 'g-123';
      store.setDefaultProfile('minimaxi');

      store.useMiniMax();

      final cn = store.profiles.firstWhere((p) => p.id == 'minimax');
      expect(cn.apiKey, 'sk-from-alt');
      expect(cn.groupId, 'g-123');
      expect(store.defaultProfile.id, 'minimax');
    });

    test('cn 上已经有 Key 时不会被覆盖', () {
      final store = AppStore.inMemory();
      store.profiles.firstWhere((p) => p.id == 'minimax').apiKey = 'sk-cn';
      store.profiles.firstWhere((p) => p.id == 'minimax-chat').apiKey = 'sk-chat';
      store.setDefaultProfile('minimax-chat');

      store.useMiniMax();

      expect(store.profiles.firstWhere((p) => p.id == 'minimax').apiKey, 'sk-cn');
    });

    test('从别的厂商切过来时，不会把别的厂商的 Key 带到 MiniMax', () {
      final store = AppStore.inMemory();
      final ds = store.profiles.firstWhere((p) => p.id == 'deepseek');
      ds.apiKey = 'sk-deepseek';
      store.setDefaultProfile('deepseek');

      store.useMiniMax();

      expect(store.profiles.firstWhere((p) => p.id == 'minimax').apiKey, '');
    });

    test('cn 那条被删掉了也能切回来（重新补一条）', () {
      final store = AppStore.inMemory();
      store.removeProfile('minimax');
      store.setDefaultProfile('deepseek');

      store.useMiniMax();

      expect(store.defaultProfile.id, 'minimax');
      expect(store.miniMaxProfile.id, 'minimax');
    });

    test('默认厂商不是 MiniMax 时，miniMaxProfile 仍指向 cn 那条', () {
      final store = AppStore.inMemory();
      store.setDefaultProfile('deepseek');
      expect(store.defaultProfile.id, 'deepseek');
      expect(store.miniMaxProfile.id, 'minimax');
    });
  });
}
