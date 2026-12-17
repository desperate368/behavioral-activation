// 把「预期 vs 实际」的差值变成一句人话。
//
// 偏差是这个 App 唯一能反映「认知在改变」的信号（BA 核心逻辑第 3 条：
// 偏差 = 证据，做完要立刻看到差值），所以文案必须准确：
// 高了就是高了，低了就是低了，没记预期就明说没记 —— 不能含糊，
// 也不能为了「鼓励」把「比想的差」说成「和想的一样」。
//
// 全部是纯函数：UI 怎么摆是页面的事，这里只管说什么。

import 'models.dart';

/// 一个维度的偏差文案。
///
/// [pred] <= 0 表示这个维度没记预期。
String gapSentence(String name, int pred, int act) {
  if (pred <= 0) return '$name没记预期';
  final d = act - pred;
  if (d > 0) return '$name比你想的高 $d 分';
  if (d < 0) return '$name比你想的低 ${-d} 分';
  return '$name和想的一样';
}

/// 一次记录的完整偏差文案（掌控 + 愉悦两个维度分开说，不合成一个分数）。
///
/// 两个维度都没记预期 → 「这次没记预期，看不到偏差」。
String deviationText({
  required int predMastery,
  required int actMastery,
  required int predPleasure,
  required int actPleasure,
}) {
  if (predMastery <= 0 && predPleasure <= 0) {
    return '这次没记预期，看不到偏差';
  }
  final parts = <String>[];
  if (predMastery > 0) parts.add(gapSentence('掌控', predMastery, actMastery));
  if (predPleasure > 0) parts.add(gapSentence('愉悦', predPleasure, actPleasure));
  return parts.join(' · ');
}

/// [log] 的偏差文案。
String deviationTextOf(ActivityLog log) => deviationText(
      predMastery: log.predMastery,
      actMastery: log.actMastery,
      predPleasure: log.predPleasure,
      actPleasure: log.actPleasure,
    );

/// 今日页「你的证据」那一行。
///
/// [withPrediction] = 这段时间里记了预期的次数，[better] = 其中实际比预期好的次数。
/// 一次都没有时不留白：告诉用户怎么才能让这里长出证据。
String evidenceLine(int withPrediction, int better) {
  if (withPrediction == 0) {
    return '还没有「预期 vs 实际」的记录。'
        '做一件事前点「开始做」记下预期，这里就会告诉你：实际是不是比你想的更好。';
  }
  return '这周 $withPrediction 次里，$better 次比你想的更好。';
}
