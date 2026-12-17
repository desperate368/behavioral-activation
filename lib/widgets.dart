// 共用小组件：进度环、掌控×愉悦散点图、带标签的滑块。

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'models.dart';

/// 圆环进度。today 用来显示「今日完成 / 今日计划」。
class ProgressRing extends StatelessWidget {
  const ProgressRing({
    super.key,
    required this.value,
    required this.size,
    this.strokeWidth = 8,
    this.center,
    this.subtitle,
    this.color,
  });

  final double value;
  final double size;
  final double strokeWidth;
  final Widget? center;
  final String? subtitle;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.primary;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _RingPainter(
          value: value.clamp(0.0, 1.0),
          strokeWidth: strokeWidth,
          color: c,
          track: scheme.surfaceContainerHighest,
        ),
        child: Center(
          child: center ??
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '${(value * 100).round()}%',
                    style: TextStyle(
                      fontSize: size * 0.22,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface,
                    ),
                  ),
                  if (subtitle != null)
                    Text(
                      subtitle!,
                      style: TextStyle(
                        fontSize: size * 0.11,
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({
    required this.value,
    required this.strokeWidth,
    required this.color,
    required this.track,
  });

  final double value;
  final double strokeWidth;
  final Color color;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = (size.shortestSide - strokeWidth) / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);

    final trackPaint = Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawCircle(center, radius, trackPaint);

    if (value <= 0) return;
    final progressPaint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(rect, -math.pi / 2, 2 * math.pi * value, false, progressPaint);
  }

  @override
  bool shouldRepaint(_RingPainter old) =>
      old.value != value || old.color != color || old.track != track;
}

/// 「▸ 标题」折叠区：默认收起，但标题写清楚里面有什么。
///
/// 精简页面的原则是「功能一个都不删，只折叠」。折叠默认收起，
/// 而标题必须让人**预判点开会看到什么** —— `▸ 行为配比检查` ✅，
/// `▸ 更多` ❌。
///
/// 收起时 children **根本不 build**：一是省掉不必要的布局，
/// 二是测试能用 `find.text(...)` findsNothing 断言「默认看不到」。
class FoldSection extends StatefulWidget {
  const FoldSection({
    super.key,
    required this.title,
    required this.children,
    this.initiallyOpen = false,
    this.trailing,
  });

  final String title;
  final List<Widget> children;
  final bool initiallyOpen;

  /// 标题行右侧的小控件（比如「3/4」这样的计数）。
  final Widget? trailing;

  @override
  State<FoldSection> createState() => _FoldSectionState();
}

class _FoldSectionState extends State<FoldSection> {
  late bool _open = widget.initiallyOpen;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: () => setState(() => _open = !_open),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Row(
              children: [
                Icon(
                  _open ? Icons.expand_more : Icons.chevron_right,
                  size: 18,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    widget.title,
                    style: TextStyle(
                      fontSize: 13,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (widget.trailing != null) widget.trailing!,
              ],
            ),
          ),
        ),
        if (_open) ...widget.children,
      ],
    );
  }
}

/// 掌控感（横轴）× 愉悦感（纵轴）散点图。
///
/// 这是回顾页的核心：一眼看出
///   - 右上（掌控高+愉悦高）= 你擅长且愿意做的事
///   - 左下（掌控低+愉悦低）= 纯消耗型行为，回避区
///   - 对角线偏离 = 预期与实际的系统性偏差
class ScatterChart extends StatelessWidget {
  const ScatterChart({
    super.key,
    required this.logs,
    this.height = 220,
  });

  final List<ActivityLog> logs;
  final double height;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox(
      height: height,
      child: CustomPaint(
        size: Size.infinite,
        painter: _ScatterPainter(
          logs: logs,
          axisColor: scheme.outlineVariant,
          gridColor: scheme.outlineVariant.withValues(alpha: 0.4),
          pointColor: scheme.primary,
          labelColor: scheme.onSurfaceVariant,
          highlightColor: scheme.tertiary,
        ),
      ),
    );
  }
}

class _ScatterPainter extends CustomPainter {
  _ScatterPainter({
    required this.logs,
    required this.axisColor,
    required this.gridColor,
    required this.pointColor,
    required this.labelColor,
    required this.highlightColor,
  });

  final List<ActivityLog> logs;
  final Color axisColor;
  final Color gridColor;
  final Color pointColor;
  final Color labelColor;
  final Color highlightColor;

  @override
  void paint(Canvas canvas, Size size) {
    const padLeft = 30.0;
    const padBottom = 26.0;
    const padTop = 10.0;
    const padRight = 10.0;

    final w = size.width - padLeft - padRight;
    final h = size.height - padTop - padBottom;
    if (w <= 0 || h <= 0) return;

    double x(int v) => padLeft + (v.clamp(1, 5) - 1) / 4 * w;
    double y(int v) => padTop + h - (v.clamp(1, 5) - 1) / 4 * h;

    // 网格 + 刻度
    final gridPaint = Paint()
      ..color = gridColor
      ..strokeWidth = 1;
    for (var i = 1; i <= 5; i++) {
      canvas.drawLine(Offset(x(i), padTop), Offset(x(i), padTop + h), gridPaint);
      canvas.drawLine(Offset(padLeft, y(i)), Offset(padLeft + w, y(i)), gridPaint);
    }

    // 对角线（预期=实际 的参考线）
    final diag = Paint()
      ..color = axisColor.withValues(alpha: 0.7)
      ..strokeWidth = 1.2;
    canvas.drawLine(Offset(x(1), y(1)), Offset(x(5), y(5)), diag);

    // 轴线
    final axisPaint = Paint()
      ..color = axisColor
      ..strokeWidth = 1.4;
    canvas.drawLine(Offset(padLeft, padTop), Offset(padLeft, padTop + h), axisPaint);
    canvas.drawLine(Offset(padLeft, padTop + h), Offset(padLeft + w, padTop + h), axisPaint);

    // 刻度文字
    for (var i = 1; i <= 5; i++) {
      _text(canvas, '$i', Offset(x(i), padTop + h + 5), align: TextAlign.center);
      _text(canvas, '$i', Offset(padLeft - 6, y(i) - 6), align: TextAlign.right);
    }
    _text(canvas, '掌控感 →', Offset(padLeft + w / 2 - 24, padTop + h + 14),
        align: TextAlign.left, bold: true);
    _text(canvas, '愉悦感 ↑', Offset(2, padTop - 2), align: TextAlign.left, bold: true);

    // 数据点
    final shown = logs.where((l) => !l.skipped && l.actMastery > 0 && l.actPleasure > 0).toList();
    for (final l in shown) {
      final pos = Offset(x(l.actMastery), y(l.actPleasure));
      // 点大小编码耗时，最大 14
      final r = (6 + math.min(l.minutes, 40) / 40 * 8).clamp(6.0, 14.0);
      // 预期偏差用颜色强调：实际比预期好 = 高亮色
      final good = (l.pleasureGap + l.masteryGap) > 0;
      final paint = Paint()
        ..color = (good ? highlightColor : pointColor).withValues(alpha: 0.78);
      canvas.drawCircle(pos, r, paint);
      canvas.drawCircle(
        pos,
        r,
        Paint()
          ..color = Colors.white.withValues(alpha: 0.85)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.2,
      );
    }
  }

  void _text(
    Canvas canvas,
    String s,
    Offset at, {
    TextAlign align = TextAlign.left,
    bool bold = false,
  }) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(
          fontSize: 10,
          color: labelColor,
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
  bool shouldRepaint(_ScatterPainter old) => old.logs != logs;
}

/// 带标题和当前值的滑块（1-5）。
class LabeledSlider extends StatelessWidget {
  const LabeledSlider({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 1,
    this.max = 5,
    this.hint,
  });

  final String label;
  final int value;
  final ValueChanged<int> onChanged;
  final int min;
  final int max;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Text(label, style: const TextStyle(fontSize: 13)),
            const Spacer(),
            Text(
              '$value',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: scheme.primary,
              ),
            ),
          ],
        ),
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
          ),
          child: Slider(
            value: value.toDouble().clamp(min.toDouble(), max.toDouble()),
            min: min.toDouble(),
            max: max.toDouble(),
            divisions: max - min,
            label: '$value',
            onChanged: (v) => onChanged(v.round()),
          ),
        ),
        if (hint != null)
          Text(
            hint!,
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
      ],
    );
  }
}

/// 小圆点标签：显示某个评分。
class ScoreDot extends StatelessWidget {
  const ScoreDot({super.key, required this.score, this.color, this.size = 22});

  final int score;
  final Color? color;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final c = color ?? scheme.primary;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: c.withValues(alpha: 0.14),
        shape: BoxShape.circle,
      ),
      child: Text(
        '$score',
        style: TextStyle(
          fontSize: size * 0.55,
          fontWeight: FontWeight.w700,
          color: c,
        ),
      ),
    );
  }
}

/// 掌控感 / 愉悦感 的双标签。
class ScorePair extends StatelessWidget {
  const ScorePair({
    super.key,
    required this.mastery,
    required this.pleasure,
    this.compact = true,
  });

  final int mastery;
  final int pleasure;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.lock_outline, size: compact ? 12 : 14, color: scheme.primary),
        const SizedBox(width: 2),
        Text(
          '$mastery',
          style: TextStyle(
            fontSize: compact ? 12 : 13,
            fontWeight: FontWeight.w700,
            color: scheme.primary,
          ),
        ),
        const SizedBox(width: 8),
        Icon(Icons.sentiment_satisfied_alt, size: compact ? 12 : 14, color: scheme.tertiary),
        const SizedBox(width: 2),
        Text(
          '$pleasure',
          style: TextStyle(
            fontSize: compact ? 12 : 13,
            fontWeight: FontWeight.w700,
            color: scheme.tertiary,
          ),
        ),
      ],
    );
  }
}
