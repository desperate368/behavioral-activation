// 记忆检索的单元测试：相关的不相关的要能分开。
//
// 检索用字符 bigram 重合度，不依赖分词器也不依赖 embedding API，
// 所以这里测的就是这个打分到底靠不靠谱。

import 'package:flutter_test/flutter_test.dart';

import 'package:ba_app/memory.dart';
import 'package:ba_app/models.dart';

MemoryEntry mem(String id, String content, {String category = '', int uses = 0}) {
  return MemoryEntry(
    id: id,
    content: content,
    category: category,
    useCount: uses,
  );
}

void main() {
  test('跟问题相关记忆排在前面', () {
    final all = [
      mem('1', '在准备换工作，已经投了十几份简历'),
      mem('2', '通常凌晨一点半才睡得着'),
      mem('3', '喜欢喝美式，不加糖'),
      mem('4', '周末会跟朋友去爬山'),
    ];

    final hit = retrieveMemories(all, '我最近总是很晚才睡着，怎么办');
    expect(hit, isNotEmpty);
    expect(hit.first.id, '2');
  });

  test('查询没有共同字时，靠最近用过的兜底', () {
    final all = [
      mem('1', '在准备换工作'),
      mem('2', '喜欢喝美式'),
    ];
    final hit = retrieveMemories(all, 'zzz');
    expect(hit.length, 2, reason: '不能因为不相关就一条都不给');
  });

  test('limit 生效', () {
    final all = [for (var i = 0; i < 20; i++) mem('$i', '记忆 $i')];
    expect(retrieveMemories(all, '记忆', limit: 5).length, 5);
  });

  test('空记忆库返回空', () {
    expect(retrieveMemories([], '随便问'), isEmpty);
  });

  test('用过的记忆会稍微加权，但不会盖过内容相关性', () {
    final all = [
      mem('1', '通常凌晨一点半才睡得着', uses: 0),
      mem('2', '喜欢喝美式，不加糖', uses: 50),
    ];
    final hit = retrieveMemories(all, '睡觉');
    expect(hit.first.id, '1',
        reason: '用得多只是加分项，内容相关才是主项');
  });

  test('英文也能检索（按单词 + bigram）', () {
    final all = [
      mem('1', 'works night shift at the factory'),
      mem('2', 'prefers green tea in the morning'),
    ];
    final hit = retrieveMemories(all, 'night shift factory');
    expect(hit.first.id, '1');
  });
}
