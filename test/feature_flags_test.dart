// 高级功能开关 + 存档兼容的测试。
//
// 决策：高级功能（聊天 / 记忆 / AI 洞察）保留全部代码，**默认全关**，
// 在「设置 → 高级功能」里逐个打开。开关要真的生效，而「关掉」只是藏入口：
// 数据不能丢，老存档（v19，没有 features 这个键）读出来必须全是关。

import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';

import 'package:ba_app/models.dart';
import 'package:ba_app/store.dart';

void main() {
  group('默认值', () {
    test('默认全关', () {
      const f = FeatureFlags();
      for (final feature in AppFeature.values) {
        expect(f.isOn(feature), isFalse, reason: '${feature.label} 默认必须是关的');
      }
    });

    test('新 store 的开关也是全关', () {
      final store = AppStore.inMemory();
      for (final feature in AppFeature.values) {
        expect(store.features.isOn(feature), isFalse);
      }
    });
  });

  group('开关', () {
    test('每个开关都能单独打开和关掉，互不影响', () {
      final store = AppStore.inMemory();
      for (final f in AppFeature.values) {
        store.setFeature(f, true);
        for (final other in AppFeature.values) {
          expect(store.features.isOn(other), other == f,
              reason: '打开 ${f.label} 不该影响 ${other.label}');
        }
        store.setFeature(f, false);
        expect(store.features.isOn(f), isFalse);
      }
    });

    test('能存能读（跟着导出的 JSON 走）', () {
      final store = AppStore.inMemory();
      store.setFeature(AppFeature.chat, true);
      store.setFeature(AppFeature.insights, true);

      final back = AppData.fromJson(
        jsonDecode(store.exportJson()) as Map<String, dynamic>,
      );
      expect(back.features.chat, isTrue);
      expect(back.features.memory, isFalse);
      expect(back.features.insights, isTrue);
    });

    test('开关关掉只是藏入口：聊天 / 记忆数据都还在', () {
      final store = AppStore.inMemory();
      final s = store.newChatSession(title: '之前的对话');
      store.addChatMessage(sessionId: s.id, role: 'user', content: '你好');
      store.addMemory('通常凌晨一点才睡得着');

      store.setFeature(AppFeature.chat, false);
      store.setFeature(AppFeature.memory, false);

      expect(store.chatSessions.length, 1);
      expect(store.chatMessages.length, 1);
      expect(store.memories.length, 1);
    });
  });

  group('老存档兼容', () {
    test('没有 features 这个键 → 全关，不是报错', () {
      final data = AppData.fromJson({
        'version': 1,
        'goals': [
          {'id': 'g1', 'title': '投简历'},
        ],
        'tasks': [
          {'id': 't1', 'goalId': 'g1', 'title': '打开简历文档', 'status': 'todo'},
        ],
      });
      for (final f in AppFeature.values) {
        expect(data.features.isOn(f), isFalse);
      }
      expect(data.goals.length, 1);
      expect(data.tasks.length, 1);
    });

    test('features 是脏值（null / 字符串 / 数字）→ 全关', () {
      for (final raw in <Object?>[
        null,
        'chat',
        1,
        {'chat': 'true'},
        {'chat': 1},
        {'chat': null},
      ]) {
        final f = FeatureFlags.fromJson(raw);
        expect(f.chat, isFalse, reason: '脏值 $raw 不该把功能悄悄打开');
      }
    });

    test('只有 true 才算开', () {
      final f = FeatureFlags.fromJson({'chat': true, 'memory': false});
      expect(f.chat, isTrue);
      expect(f.memory, isFalse);
    });
  });

  group('恢复备份时', () {
    test('合并：不动现在的开关（恢复旧备份不该把你打开的功能关掉）', () async {
      final store = AppStore.inMemory();
      store.setFeature(AppFeature.chat, true);
      final backup = AppStore.inMemory();
      backup.addGoal('备份里的目标');

      final ok = await store.importJson(backup.exportJson(), merge: true);

      expect(ok, isTrue);
      expect(store.features.chat, isTrue);
    });

    test('替换：开关跟着备份走', () async {
      final store = AppStore.inMemory();
      store.setFeature(AppFeature.chat, true);
      final backup = AppStore.inMemory();
      backup.setFeature(AppFeature.insights, true);

      final ok = await store.importJson(backup.exportJson(), merge: false);

      expect(ok, isTrue);
      expect(store.features.chat, isFalse);
      expect(store.features.insights, isTrue);
    });
  });

  group('读档时的默认值补齐不能丢数据', () {
    // 以前 load() 里是 `data = AppData(goals:…, tasks:…, logs:…)`
    // —— 只抄三个列表，睡眠 / 聊天 / 记忆 / 开关全被丢掉。
    test('厂商预设为空时补默认值，其余数据一条不少', () {
      final data = AppData(
        goals: [Goal(id: 'g1', title: '投简历')],
        tasks: [Task(id: 't1', goalId: 'g1', title: '打开简历文档')],
        logs: [ActivityLog(id: 'l1', title: '做了一件事', actMastery: 4)],
        sleepEntries: [
          SleepEntry(
            id: 's1',
            date: DateTime(2026, 12, 9),
            bedTime: DateTime(2026, 12, 8, 23),
            finalWake: DateTime(2026, 12, 9, 7),
          ),
        ],
        chatSessions: [ChatSession(id: 'c1', title: '聊过')],
        chatMessages: [
          ChatMessage(id: 'm1', sessionId: 'c1', role: 'user', content: '你好'),
        ],
        memories: [MemoryEntry(id: 'mem1', content: '一点半才睡得着')],
        features: const FeatureFlags(chat: true),
      );
      expect(data.profiles, isEmpty);

      AppStore.migrateDefaults(data);

      expect(data.profiles, isNotEmpty, reason: '厂商预设要补上');
      expect(data.goals.length, 1);
      expect(data.tasks.length, 1);
      expect(data.logs.length, 1);
      expect(data.sleepEntries.length, 1, reason: '睡眠日记不能丢');
      expect(data.chatSessions.length, 1);
      expect(data.chatMessages.length, 1);
      expect(data.memories.length, 1);
      expect(data.features.chat, isTrue, reason: '开关不能被默认值重置');
    });
  });
}
