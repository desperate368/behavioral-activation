// 行为的两个评分弹窗：**做之前**记预期、**做完了**记实际。
//
// BA 核心逻辑 1：预期在前，实际在后 —— 时序不能反。
// 所以这里是两个弹窗、两个时刻：
//   · 「开始做」→ 只问预期（掌控感 / 愉悦感两个滑块）
//   · 「做完了」→ 只问实际（同样两个滑块）
//
// 完成弹窗里**不再有「补填预期」的折叠区**：做完再填的是「我记得我以为怎样」，
// 那是重构记忆，不是预期。预期只存在 Task 上（见 models.dart 的 Task.predMastery）。
//
// 「做完了」不强制先「开始做」：没记预期直接做完是允许的，
// 只是明确告诉用户「这次没记预期，看不到偏差」—— 极简的全部意义就是去摩擦，
// 强制填预期只会变成新的摩擦点。

import 'package:material_ui/material_ui.dart';

import 'widgets.dart';

/// 「开始做」的结果：做之前的预期。
class PredictionResult {
  const PredictionResult({required this.mastery, required this.pleasure});

  final int mastery;
  final int pleasure;
}

/// 「做完了」的结果：实际感受。**没有预期字段** —— 预期来自 Task。
class LogResult {
  LogResult({
    required this.actMastery,
    required this.actPleasure,
    this.moodBefore = 0,
    this.moodAfter = 0,
    this.minutes = 0,
  });

  final int actMastery;
  final int actPleasure;
  final int moodBefore;
  final int moodAfter;
  final int minutes;
}

/// 弹出「开始做」弹窗（只问预期）。返回 null 表示用户取消。
Future<PredictionResult?> showPredictionSheet(
  BuildContext context, {
  required String title,
}) {
  return showModalBottomSheet<PredictionResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _PredictionSheet(title: title),
  );
}

/// 弹出「做完了」弹窗（只问实际）。返回 null 表示用户取消。
///
/// [hasPrediction] = 这件事做之前记过预期。false 时弹窗里明说「看不到偏差」。
Future<LogResult?> showLogSheet(
  BuildContext context, {
  required String title,
  int estMinutes = 15,
  bool hasPrediction = false,
}) {
  return showModalBottomSheet<LogResult>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (ctx) => _LogSheet(
      title: title,
      estMinutes: estMinutes,
      hasPrediction: hasPrediction,
    ),
  );
}

class _PredictionSheet extends StatefulWidget {
  const _PredictionSheet({required this.title});

  final String title;

  @override
  State<_PredictionSheet> createState() => _PredictionSheetState();
}

class _PredictionSheetState extends State<_PredictionSheet> {
  int _mastery = 3;
  int _pleasure = 3;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '开始做之前，你觉得会怎样？',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                widget.title,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              LabeledSlider(
                label: '预期掌控感',
                value: _mastery,
                onChanged: (v) => setState(() => _mastery = v),
                hint: '1 = 毫无掌控感　5 = 很有掌控感',
              ),
              const SizedBox(height: 6),
              LabeledSlider(
                label: '预期愉悦感',
                value: _pleasure,
                onChanged: (v) => setState(() => _pleasure = v),
                hint: '1 = 很不愉快　5 = 很愉快',
              ),
              const SizedBox(height: 8),
              Text(
                '做完之后会问你「实际」是多少 —— 两者之差就是这个 App 唯一能看出'
                '「认知在改变」的地方。',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.5,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: () => Navigator.of(context).pop(
                        PredictionResult(mastery: _mastery, pleasure: _pleasure),
                      ),
                      child: const Text('开始做'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LogSheet extends StatefulWidget {
  const _LogSheet({
    required this.title,
    required this.estMinutes,
    required this.hasPrediction,
  });

  final String title;
  final int estMinutes;
  final bool hasPrediction;

  @override
  State<_LogSheet> createState() => _LogSheetState();
}

class _LogSheetState extends State<_LogSheet> {
  int _actMastery = 3;
  int _actPleasure = 3;
  int _moodBefore = 0;
  int _moodAfter = 0;
  late int _minutes = widget.estMinutes;

  void _submit() {
    Navigator.of(context).pop(
      LogResult(
        actMastery: _actMastery,
        actPleasure: _actPleasure,
        moodBefore: _moodBefore,
        moodAfter: _moodAfter,
        minutes: _minutes,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          bottom: MediaQuery.of(context).viewInsets.bottom + 16,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '做完了，感觉怎么样？',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                widget.title,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 14),
              LabeledSlider(
                label: '掌控感（做这件事让我有能掌控的感觉）',
                value: _actMastery,
                onChanged: (v) => setState(() => _actMastery = v),
                hint: '1 = 毫无掌控感　5 = 很有掌控感',
              ),
              const SizedBox(height: 6),
              LabeledSlider(
                label: '愉悦感（这件事本身让我愉快）',
                value: _actPleasure,
                onChanged: (v) => setState(() => _actPleasure = v),
                hint: '1 = 很不愉快　5 = 很愉快',
              ),
              const SizedBox(height: 8),

              // 没记预期就直接做完：允许，但要说清楚这次看不到偏差
              if (!widget.hasPrediction)
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: scheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.info_outline,
                          size: 16, color: scheme.onSurfaceVariant),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '这次没记预期，看不到偏差。\n'
                          '下次先点「开始做」，做完就能看到实际和预期的差值。',
                          style: TextStyle(
                            fontSize: 11,
                            height: 1.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // 耗时和心情是可选的，默认折起来 —— 弹窗只问两个滑块
              FoldSection(
                title: '实际用了多久 / 前后心情（可选）',
                children: [
                  Row(
                    children: [
                      const Text('实际耗时（分钟）',
                          style: TextStyle(fontSize: 13)),
                      const Spacer(),
                      Text(
                        '$_minutes',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: scheme.primary,
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: _minutes <= 1
                            ? null
                            : () => setState(
                                () => _minutes = (_minutes - 5).clamp(1, 999)),
                        icon: const Icon(Icons.remove_circle_outline, size: 20),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: () => setState(
                            () => _minutes = (_minutes + 5).clamp(1, 999)),
                        icon: const Icon(Icons.add_circle_outline, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  LabeledSlider(
                    label: '事前心情',
                    value: _moodBefore == 0 ? 3 : _moodBefore,
                    onChanged: (v) => setState(() => _moodBefore = v),
                  ),
                  const SizedBox(height: 4),
                  LabeledSlider(
                    label: '事后心情',
                    value: _moodAfter == 0 ? 3 : _moodAfter,
                    onChanged: (v) => setState(() => _moodAfter = v),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('取消'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _submit,
                      child: const Text('记下来'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
