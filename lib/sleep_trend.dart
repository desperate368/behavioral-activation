// 最近 7 晚的睡眠趋势图（睡眠页和回顾页共用）。
//
// 趋势图把 85% / 80% 两条参考线画出来当锚点，让用户一眼看出自己是
// 「睡不实」（效率低）还是「睡得少」（时长短）—— 这正是 CBT-I 要区分的两件事。
//
// 放在这里而不是睡眠页里，是因为回顾页也要用它：那两个图是这个 App 最有价值的东西。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'sleep.dart';
import 'store.dart';

/// 回顾页睡眠卡片下面那一行：效率 + 还差几晚 / 现在该怎么调。
///
/// 措辞跟着 CBT-I 的规则走，但**不重复算**：数都来自 `analyzeSleep`。
/// 少于 3 晚只说「还差几晚」，不给调整建议（CBT-I 核心逻辑 2）。
String sleepCaption(CbtiAdvice a) {
  if (a.nightsCount == 0) return '还没有睡眠记录';
  final eff = '${a.avgEfficiency.round()}%';
  if (!a.hasEnoughData) {
    return '效率 $eff · 还差 ${kCbtiMinNights - a.nightsCount} 晚才给建议';
  }
  if (a.canExpand) return '效率 $eff · 可以提前 $kCbtiStepMinutes 分钟上床';
  if (a.shouldShrink) return '效率 $eff · 推迟 $kCbtiStepMinutes 分钟上床';
  return '效率 $eff · 维持现在的上床时间';
}

/// 睡眠页用的整张卡片：标题 + 说明 + 图例 + 图。
class SleepTrendCard extends StatelessWidget {
  const SleepTrendCard({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 14, 10, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: Text(
                '最近 7 晚趋势',
                style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
              ),
            ),
            const SizedBox(height: 2),
            Padding(
              padding: const EdgeInsets.only(left: 8),
              child: Text(
                '左边是睡眠效率，右边是睡着时长。虚线是 85% / 80% 参考线。',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _LegendDot(color: scheme.primary, text: '睡眠效率 %'),
                const SizedBox(width: 14),
                _LegendDot(color: scheme.tertiary, text: '睡着时长（小时）'),
              ],
            ),
            const SizedBox(height: 6),
            const SleepTrendChart(),
          ],
        ),
      ),
    );
  }
}

/// 只有图本身（回顾页把它放进自己的卡片里）。
class SleepTrendChart extends StatelessWidget {
  const SleepTrendChart({super.key, this.height = 190});

  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final store = StoreScope.of(context);

    // 取最近 7 个自然日（从 6 天前到今天），没记录的那天留空，
    // 这样缺记的晚上会显示成断点，而不是悄悄挪到别的位置。
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final days = <DateTime>[];
    for (var i = 6; i >= 0; i--) {
      days.add(today.subtract(Duration(days: i)));
    }

    final labels = <String>[];
    final eff = <double?>[];
    final hours = <double>[];
    var nights = 0;
    for (final d in days) {
      final e = store.sleepEntryOn(d);
      labels.add('${d.month}/${d.day}');
      if (e == null) {
        eff.add(null);
        hours.add(0);
      } else {
        nights++;
        eff.add(e.sleepEfficiency);
        hours.add(e.totalSleepMinutes / 60);
      }
    }

    if (nights < 2) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 34),
        child: Center(
          child: Text(
            '记满 2 晚就能看到趋势',
            style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
          ),
        ),
      );
    }

    return SizedBox(
      height: height,
      child: CustomPaint(
        size: Size.infinite,
        painter: _SleepTrendPainter(
          labels: labels,
          efficiency: eff,
          hours: hours,
          axisColor: scheme.outline,
          gridColor: scheme.outlineVariant.withValues(alpha: 0.4),
          effColor: scheme.primary,
          hourColor: scheme.tertiary,
          refColor: scheme.error,
          labelColor: scheme.onSurfaceVariant,
          pointRing: scheme.surfaceContainerLow,
        ),
      ),
    );
  }
}

/// 图例小圆点。
class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 5),
        Text(
          text,
          style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
        ),
      ],
    );
  }
}

/// 趋势图的自绘 painter：两条线 + 85% / 80% 两条参考虚线。
class _SleepTrendPainter extends CustomPainter {
  _SleepTrendPainter({
    required this.labels,
    required this.efficiency,
    required this.hours,
    required this.axisColor,
    required this.gridColor,
    required this.effColor,
    required this.hourColor,
    required this.refColor,
    required this.labelColor,
    required this.pointRing,
  });

  /// 每格的日期标签（M/D）。
  final List<String> labels;

  /// 每格的睡眠效率（null = 这晚没记录）。
  final List<double?> efficiency;

  /// 每格的总睡眠时长（小时）。
  final List<double> hours;

  final Color axisColor;
  final Color gridColor;
  final Color effColor;
  final Color hourColor;
  final Color refColor;
  final Color labelColor;
  final Color pointRing;

  /// 右轴（小时）的满量程。
  static const double _maxHours = 12;

  @override
  void paint(Canvas canvas, Size size) {
    const padLeft = 30.0;
    const padRight = 34.0;
    const padTop = 10.0;
    const padBottom = 22.0;

    final w = size.width - padLeft - padRight;
    final h = size.height - padTop - padBottom;
    final n = labels.length;
    if (w <= 0 || h <= 0 || n == 0) return;

    double x(int i) => padLeft + (i + 0.5) * w / n;
    double yEff(double v) => padTop + h - (v.clamp(0, 100) / 100) * h;
    double yHour(double v) =>
        padTop + h - (v.clamp(0, _maxHours) / _maxHours) * h;

    // 网格线
    final grid = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final y = padTop + h - i / 4 * h;
      canvas.drawLine(Offset(padLeft, y), Offset(padLeft + w, y), grid);
    }

    // 轴线
    final axis = Paint()
      ..color = axisColor
      ..strokeWidth = 1.4;
    canvas.drawLine(Offset(padLeft, padTop), Offset(padLeft, padTop + h), axis);
    canvas.drawLine(
      Offset(padLeft, padTop + h),
      Offset(padLeft + w, padTop + h),
      axis,
    );

    // 刻度：左边百分比，右边小时
    for (var i = 0; i <= 4; i++) {
      final y = padTop + h - i / 4 * h;
      if (i.isEven) {
        _text(
          canvas,
          '${i * 25}',
          Offset(padLeft - 5, y - 6),
          align: TextAlign.right,
        );
      }
      _text(
        canvas,
        '${(i * _maxHours / 4).round()}h',
        Offset(padLeft + w + 5, y - 6),
        align: TextAlign.left,
      );
    }

    // 85% / 80% 两条参考虚线（CBT-I 的两个阈值）
    final ref = Paint()
      ..color = refColor.withValues(alpha: 0.55)
      ..strokeWidth = 1.2;
    _dashed(canvas, Offset(padLeft, yEff(85)), Offset(padLeft + w, yEff(85)), ref);
    _dashed(canvas, Offset(padLeft, yEff(80)), Offset(padLeft + w, yEff(80)), ref);
    _text(
      canvas,
      '85%',
      Offset(padLeft + 3, yEff(85) - 6),
      color: refColor,
      bold: true,
    );
    _text(
      canvas,
      '80%',
      Offset(padLeft + 3, yEff(80) - 6),
      color: refColor,
      bold: true,
    );

    // 日期标签
    for (var i = 0; i < n; i++) {
      _text(
        canvas,
        labels[i],
        Offset(x(i), padTop + h + 5),
        align: TextAlign.center,
      );
    }

    // 两条数据线
    _series(canvas, x, yEff, efficiency, effColor);
    _series(canvas, x, yHour, hours, hourColor);
  }

  /// 画一条折线（缺数据的地方断开）。
  void _series(
    Canvas canvas,
    double Function(int) x,
    double Function(double) y,
    List<double?> values,
    Color color,
  ) {
    final line = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final dot = Paint()..color = color;
    final ring = Paint()
      ..color = pointRing
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;

    Offset? prev;
    for (var i = 0; i < values.length; i++) {
      final v = values[i];
      if (v == null) {
        prev = null;
        continue;
      }
      final p = Offset(x(i), y(v));
      if (prev != null) canvas.drawLine(prev, p, line);
      prev = p;
      canvas.drawCircle(p, 3.2, dot);
      canvas.drawCircle(p, 3.2, ring);
    }
  }

  /// 虚线（参考线用）。
  void _dashed(Canvas canvas, Offset a, Offset b, Paint paint) {
    const dash = 4.0;
    const gap = 4.0;
    final total = (b - a).distance;
    if (total <= 0) return;
    final dir = (b - a) / total;
    var d = 0.0;
    while (d < total) {
      final end = math.min(d + dash, total);
      canvas.drawLine(a + dir * d, a + dir * end, paint);
      d = end + gap;
    }
  }

  void _text(
    Canvas canvas,
    String s,
    Offset at, {
    TextAlign align = TextAlign.left,
    Color? color,
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontSize: 9,
          color: color ?? labelColor,
          fontWeight: bold ? FontWeight.w600 : FontWeight.normal,
        ),
      ),
      textDirection: TextDirection.ltr,
      textAlign: align,
    )..layout();
    final dx = switch (align) {
      TextAlign.center => at.dx - tp.width / 2,
      TextAlign.right => at.dx - tp.width,
      _ => at.dx,
    };
    tp.paint(canvas, Offset(dx, at.dy));
  }

  @override
  bool shouldRepaint(_SleepTrendPainter old) =>
      old.efficiency != efficiency ||
      old.hours != hours ||
      old.labels != labels ||
      old.effColor != effColor ||
      old.hourColor != hourColor;
}
