// 真实 API 连通性测试（需要网络）。
//
// 默认跳过（skip: true），因为 CI/离线环境没有 Key 也没有网。
// 本地跑真实测试时，通过 --dart-define 传入你自己的 Key：
//
//   flutter test --no-pub --dart-define="MM_KEY=<key>" test/live_api_test.dart

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ba_app/llm.dart';
import 'package:ba_app/models.dart';

const _key = String.fromEnvironment('MM_KEY');
const _base = String.fromEnvironment('MM_BASE', defaultValue: 'https://api.minimax.cn/v1');
const _model = String.fromEnvironment('MM_MODEL', defaultValue: 'MiniMax-M3.1-Flash');

void main() {
  // 没给 Key 就跳过，别让 `flutter test` 在没网/没 Key 的机器上红一片。
  final skip = _key.isEmpty ? '需要 --dart-define="MM_KEY=<key>"' : null;

  test('MiniMax 真实调用：目标拆解能返回可解析的步骤', () async {
    final profile = LlmProfile(
      id: 'minimax',
      name: 'MiniMax',
      baseUrl: _base,
      model: _model,
      apiKey: _key,
    );

    final result = await LlmClient().decomposeGoal(
      profile: profile,
      goalTitle: '把书桌收拾干净：把书放回书架，把杯子洗掉',
      why: '想有一个能安心坐下来看书的地方',
    );

    debugPrint('thinking: ${result.thinking}');
    debugPrint('步骤数: ${result.steps.length}');
    for (final s in result.steps) {
      debugPrint('  - ${s.title} (${s.minutes}分钟) ${s.note}');
    }

    expect(result.steps, isNotEmpty);
    // BA 契约：第一步必须小、步数 3~7
    expect(result.steps.length, inInclusiveRange(3, 7));
    expect(result.steps.first.minutes, lessThanOrEqualTo(15));
  }, timeout: const Timeout(Duration(minutes: 3)), skip: skip);

  test('MiniMax 真实调用：模型列表能拉到', () async {
    final profile = LlmProfile(
      id: 'minimax',
      name: 'MiniMax',
      baseUrl: _base,
      model: _model,
      apiKey: _key,
    );
    final models = await LlmClient.listModels(profile);
    debugPrint('模型: $models');
    expect(models, contains('MiniMax-M3.1-Flash'));
  }, skip: skip);
}
