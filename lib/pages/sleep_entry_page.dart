// 单晚睡眠日记的编辑页（新建 / 编辑共用一个页面）。
//
// ## 为什么只有 4 个字段
//
// 睡眠效率是 CBT-I 调窗口的唯一依据，而它只由这 4 个数决定：
//   TIB = 醒来 − 上床    TST = TIB − 入睡潜伏期 − 夜醒    SE = TST / TIB
// 其余 8 个字段（屏幕 / 咖啡因 / 酒精 / 午睡 / 困倦 / 焦虑 / 备注…）
// 对算 SE **没有任何贡献** —— 它们是「研究用」的（找相关性），不是「干预用」的。
// 用户之前就是被 12 个字段的表单劝退的（只记了 2 晚就停了），所以那些字段
// 一个都没删，只是折进「详细」里。
//
// ## 为什么不用 TimePicker
//
// Flutter 的 showTimePicker 是 12 小时制，输 23:00 要先点 11 再点 PM，
// 而睡眠日记三个时间点全在午夜前后（见 docs/HANDOVER.md §3.26）。
// 而且 CBT-I 的窗口调整粒度本来就是 15 分钟，不需要精确到分钟。
// 所以用 ± 步进按钮：单手可操作，一屏放得下。
//
// ## 关键点
//
// 睡眠效率是「算出来」的，不是用户填的。每次改时间都当场把效率摆出来，
// 用户不用记公式，只看数字对不对。

import 'dart:typed_data';

import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../sleep.dart';
import '../store.dart';
import '../vision.dart';
import '../widgets.dart';

/// 睡眠日记编辑页。[entry] 为 null 表示新建，非 null 表示编辑已有的一条。
class SleepEntryPage extends StatefulWidget {
  const SleepEntryPage({super.key, this.entry});

  final SleepEntry? entry;

  @override
  State<SleepEntryPage> createState() => _SleepEntryPageState();
}

class _SleepEntryPageState extends State<SleepEntryPage> {
  /// 这一晚归属的日期（按起床那天算）。
  late DateTime _date;

  /// 上床时间（必填）。
  late DateTime _bedTime;

  /// 关灯时间（可空）。没填就按上床时间算（`effectiveLightsOut` 兜住）。
  DateTime? _lightsOut;

  /// 真正睡着的时间（可空）。老记录可能没记。
  DateTime? _sleepOnset;

  /// 最终醒来时间（必填）。
  late DateTime _finalWake;

  int _awakenings = 0;
  int _wasoMinutes = 0;
  int _screenMinutes = 0;
  int _napMinutes = 0;
  int _sleepiness = 0;
  int _preSleepAnxiety = 0;
  bool _caffeine = false;
  bool _alcohol = false;

  /// 正在让模型读图。
  bool _importing = false;

  late final TextEditingController _noteCtrl;

  bool get _isNew => widget.entry == null;

  @override
  void initState() {
    super.initState();
    final e = widget.entry;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);

    if (e != null) {
      _date = DateTime(e.date.year, e.date.month, e.date.day);
      // 只取「几点几分」，日期统一搬到 _date 这天：跨零点由 minutesApart 处理。
      _bedTime = _at(_date, e.bedTime);
      _lightsOut = e.lightsOut == null ? null : _at(_date, e.lightsOut!);
      _sleepOnset = e.sleepOnset == null ? null : _at(_date, e.sleepOnset!);
      _finalWake = _at(_date, e.finalWake);
      _awakenings = e.awakenings;
      _wasoMinutes = e.wasoMinutes;
      _screenMinutes = e.screenMinutes;
      _napMinutes = e.napMinutes;
      _sleepiness = e.sleepiness;
      _preSleepAnxiety = e.preSleepAnxiety;
      _caffeine = e.caffeine;
      _alcohol = e.alcohol;
      _noteCtrl = TextEditingController(text: e.note);
    } else {
      _date = today;
      // 默认值就是「昨晚大概的样子」：23:00 上床、23:20 睡着、07:00 醒。
      // 用户按几下步进按钮就能改成真实值，不用从空的开始填。
      _bedTime = DateTime(today.year, today.month, today.day, 23, 0);
      _lightsOut = null;
      _sleepOnset = DateTime(today.year, today.month, today.day, 23, 20);
      _finalWake = DateTime(today.year, today.month, today.day, 7, 0);
      _noteCtrl = TextEditingController();
    }
  }

  @override
  void dispose() {
    _noteCtrl.dispose();
    super.dispose();
  }

  /// 把某个时刻的「几点几分」搬到 [day] 这天。
  DateTime _at(DateTime day, DateTime t) =>
      DateTime(day.year, day.month, day.day, t.hour, t.minute);

  // ---------- 步进 ----------

  /// 上床时间 ±15 分钟。
  ///
  /// 关灯和睡着**跟着一起挪**（差值不变），醒来不动 ——
  /// 「今天晚睡了 15 分钟」在用户脑子里是整晚往后挪，不是只有上床那一刻挪。
  /// 这样改完不会出现「睡着比上床还早」这种要用户自己收拾的脏数据。
  void _stepBed(int deltaMinutes) {
    final d = Duration(minutes: deltaMinutes);
    setState(() {
      _bedTime = _bedTime.add(d);
      _lightsOut = _lightsOut?.add(d);
      _sleepOnset = _sleepOnset?.add(d);
      _normalizeTimes();
    });
  }

  void _stepLightsOut(int deltaMinutes) {
    final base = _lightsOut ?? _bedTime;
    setState(() {
      _lightsOut = base.add(Duration(minutes: deltaMinutes));
      _normalizeTimes();
    });
  }

  void _stepOnset(int deltaMinutes) {
    // 没记过入睡时间时，从「关灯 / 上床」起步，而不是从 00:00 起步。
    final base = _sleepOnset ?? _lightsOut ?? _bedTime;
    setState(() {
      _sleepOnset = base.add(Duration(minutes: deltaMinutes));
      _normalizeTimes();
    });
  }

  void _stepWake(int deltaMinutes) {
    setState(() {
      _finalWake = _finalWake.add(Duration(minutes: deltaMinutes));
      _normalizeTimes();
    });
  }

  void _stepWaso(int deltaMinutes) {
    setState(() {
      _wasoMinutes = (_wasoMinutes + deltaMinutes).clamp(0, 600);
    });
  }

  /// 兜住「时间顺序不合法」的情况，免得算出荒唐的数。
  ///
  /// 所有时刻都锚在同一天上，跨零点靠 minutesApart 处理，所以「在不在这一晚
  /// 的范围内」要用 minutesApart(上床, t) ≤ 卧床时长 来判断，而不是直接比大小
  /// （07:00 在钟面上比 23:00 小，但它确实在这一晚里）。
  void _normalizeTimes() {
    final tib = minutesApart(_bedTime, _finalWake);
    final lo = _lightsOut;
    if (lo != null && (lo.isBefore(_bedTime) || minutesApart(_bedTime, lo) > tib)) {
      _lightsOut = _bedTime;
    }
    final on = _sleepOnset;
    if (on != null && minutesApart(_bedTime, on) > tib) {
      _sleepOnset = _bedTime;
    }
  }

  // ---------- 从手表截图导入 ----------

  /// 从相册选一张睡眠报告截图。
  Future<void> _pickImage() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (file == null) return;
    final bytes = await file.readAsBytes();
    if (!mounted) return;
    await _runImport(bytes);
  }

  /// 让模型读图，把结果填进表单。
  Future<void> _runImport(Uint8List bytes) async {
    final store = StoreScope.of(context);
    final profile = store.defaultProfile;
    if (profile.apiKey.trim().isEmpty) {
      _toast('还没配置 API Key——去「设置」里填一个。');
      return;
    }

    setState(() => _importing = true);
    SleepDraft draft;
    ImportedSleep imported;
    try {
      draft = await extractSleepFromImage(
        profile: profile,
        imageBytes: bytes,
        now: _date,
      );
      imported = resolveImportedSleep(draft, _date);
    } catch (e) {
      if (!mounted) return;
      setState(() => _importing = false);
      _toast('读图失败：$e');
      return;
    }
    if (!mounted) return;

    setState(() {
      if (imported.date != null) _date = imported.date!;
      if (imported.bedTime != null) {
        // 关灯时间如果还跟着**旧的上床时间**（说明用户没手动改过），
        // 就跟着新值一起更新——否则会出现「关灯时间比上床时间还早」，
        // 潜伏期和睡眠效率都会算歪。
        final oldBed = _bedTime;
        _bedTime = imported.bedTime!;
        if (_lightsOut != null && _lightsOut == oldBed) {
          _lightsOut = imported.bedTime;
        }
      }
      if (imported.sleepOnset != null) _sleepOnset = imported.sleepOnset;
      if (imported.finalWake != null) _finalWake = imported.finalWake!;
      if (imported.awakenings > 0) _awakenings = imported.awakenings;
      if (imported.wasoMinutes > 0) _wasoMinutes = imported.wasoMinutes;
      if (imported.screenMinutes > 0) _screenMinutes = imported.screenMinutes;
      if (imported.caffeine) _caffeine = true;
      if (imported.alcohol) _alcohol = true;
      _normalizeTimes();
      _importing = false;
    });

    if (!imported.hasAnything) {
      _toast('没从图里读出睡眠时间，换一张清楚点的截图试试。');
      return;
    }
    _showImportResult(draft, imported);
  }

  /// 导入完成后弹个窗：读到了什么 + 有哪些地方是我替你猜的。
  Future<void> _showImportResult(SleepDraft draft, ImportedSleep imported) async {
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('已从截图导入'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(draft.summaryParts,
                style: const TextStyle(fontSize: 14, height: 1.5)),
            if (imported.notes.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final n in imported.notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.info_outline, size: 15),
                      const SizedBox(width: 6),
                      Expanded(
                          child: Text(n,
                              style: const TextStyle(fontSize: 12, height: 1.4))),
                    ],
                  ),
                ),
            ],
            const SizedBox(height: 12),
            const Text('下面是模型看图填的，核对一下再保存。',
                style: TextStyle(fontSize: 12)),
          ],
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('去核对'),
          ),
        ],
      ),
    );
  }

  /// 当前表单对应的临时条目——所有指标都直接用模型的 getter 算。
  SleepEntry get _draft => SleepEntry(
        id: 'draft',
        date: _date,
        bedTime: _bedTime,
        lightsOut: _lightsOut,
        sleepOnset: _sleepOnset,
        finalWake: _finalWake,
        awakenings: _awakenings,
        wasoMinutes: _wasoMinutes,
        screenMinutes: _screenMinutes,
        caffeine: _caffeine,
        alcohol: _alcohol,
        napMinutes: _napMinutes,
        sleepiness: _sleepiness,
        preSleepAnxiety: _preSleepAnxiety,
        note: _noteCtrl.text,
      );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final draft = _draft;
    final eff = draft.sleepEfficiency;

    return Scaffold(
      appBar: AppBar(
        title: Text(_isNew ? '记一晚睡眠' : '编辑睡眠日记'),
        actions: [
          if (!_isNew)
            IconButton(
              tooltip: '删除这条日记',
              icon: const Icon(Icons.delete_outline),
              onPressed: _confirmDelete,
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          // 标题 + 归属日期（日期不是「字段」，是这一晚的标签；默认今天）
          Row(
            children: [
              Expanded(
                child: Text(
                  _isNew ? '昨晚睡得怎么样？' : '这一晚睡得怎么样？',
                  style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: _pickDate,
                icon: const Icon(Icons.edit_calendar_outlined, size: 16),
                label: Text('${_date.month}月${_date.day}日'),
              ),
            ],
          ),
          const SizedBox(height: 6),

          // 从手表截图导入（新建时放最上面，这是最快的路）
          if (_isNew) ...[
            _ImportCard(
              busy: _importing,
              onTap: _importing ? null : _pickImage,
            ),
            const SizedBox(height: 10),
          ],

          // 4 个字段：算睡眠效率只需要这 4 个
          Card(
            elevation: 0,
            color: scheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
              child: Column(
                children: [
                  _TimeStepperRow(
                    key: const Key('sleep_row_上床'),
                    label: '上床',
                    value: hhmm(_bedTime),
                    step: 15,
                    onMinus: () => _stepBed(-15),
                    onPlus: () => _stepBed(15),
                  ),
                  _TimeStepperRow(
                    key: const Key('sleep_row_睡着'),
                    label: '睡着',
                    value: _sleepOnset == null ? '没记' : hhmm(_sleepOnset!),
                    step: 5,
                    onMinus: () => _stepOnset(-5),
                    onPlus: () => _stepOnset(5),
                  ),
                  _TimeStepperRow(
                    key: const Key('sleep_row_醒来'),
                    label: '醒来',
                    value: hhmm(_finalWake),
                    step: 5,
                    onMinus: () => _stepWake(-5),
                    onPlus: () => _stepWake(5),
                  ),
                  _TimeStepperRow(
                    key: const Key('sleep_row_夜醒'),
                    label: '夜醒',
                    value: '$_wasoMinutes 分钟',
                    step: 5,
                    onMinus: _wasoMinutes > 0 ? () => _stepWaso(-5) : null,
                    onPlus: () => _stepWaso(5),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),

          // 录入时就当场把效率算出来 —— 现在录完什么反馈都没有，是停掉的原因之一
          _EfficiencyLine(
            efficiency: eff,
            timeInBed: draft.timeInBedMinutes,
            totalSleep: draft.totalSleepMinutes,
          ),
          const SizedBox(height: 14),

          FilledButton(
            onPressed: _save,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: Text(_isNew ? '记下来' : '保存修改'),
          ),
          const SizedBox(height: 6),

          // 其余 8 个字段一个都没删，折在这里
          FoldSection(
            title: '详细（关灯 / 醒来次数 / 屏幕 / 咖啡因 / 酒精 / 午睡 / 困倦 / 焦虑 / 备注）',
            children: [
              _TimeStepperRow(
                label: '关灯',
                hint: '不填就按上床时间算',
                value: _lightsOut == null ? '没记' : hhmm(_lightsOut!),
                step: 5,
                onMinus: () => _stepLightsOut(-5),
                onPlus: () => _stepLightsOut(5),
                onClear: _lightsOut == null
                    ? null
                    : () => setState(() => _lightsOut = null),
              ),
              _StepperRow(
                label: '醒来次数',
                hint: '夜里醒了又睡回去的次数',
                value: _awakenings,
                step: 1,
                unit: ' 次',
                max: 20,
                onChanged: (v) => setState(() => _awakenings = v),
              ),
              _StepperRow(
                label: '睡前看屏幕',
                hint: '躺下之前刷手机 / 看电脑',
                value: _screenMinutes,
                step: 5,
                unit: ' 分钟',
                max: 600,
                onChanged: (v) => setState(() => _screenMinutes = v),
              ),
              SwitchListTile(
                value: _caffeine,
                onChanged: (v) => setState(() => _caffeine = v),
                title: const Text('喝了咖啡因', style: TextStyle(fontSize: 13)),
                subtitle: Text(
                  '咖啡、奶茶、浓茶都算',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
              SwitchListTile(
                value: _alcohol,
                onChanged: (v) => setState(() => _alcohol = v),
                title: const Text('喝了酒', style: TextStyle(fontSize: 13)),
                subtitle: Text(
                  '酒精会让后半夜更容易醒',
                  style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                ),
                dense: true,
                contentPadding: EdgeInsets.zero,
              ),
              _StepperRow(
                label: '白天午睡',
                hint: '下午补的那一觉',
                value: _napMinutes,
                step: 5,
                unit: ' 分钟',
                max: 300,
                onChanged: (v) => setState(() => _napMinutes = v),
              ),
              const SizedBox(height: 8),
              LabeledSlider(
                label: '白天困倦程度',
                value: _sleepiness,
                min: 0,
                max: 5,
                onChanged: (v) => setState(() => _sleepiness = v),
                hint: '0 = 一点都不困　5 = 困得睁不开眼',
              ),
              const SizedBox(height: 6),
              LabeledSlider(
                label: '入睡前焦虑程度',
                value: _preSleepAnxiety,
                min: 0,
                max: 5,
                onChanged: (v) => setState(() => _preSleepAnxiety = v),
                hint: '0 = 心里很平静　5 = 翻来覆去睡不着',
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _noteCtrl,
                maxLines: 3,
                minLines: 2,
                decoration: const InputDecoration(
                  hintText: '比如：半夜一直在想工作的事',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ------------------------------------------------------------------
  // 日期
  // ------------------------------------------------------------------

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(now.year - 2),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked == null || !mounted) return;
    final delta = DateTime(_date.year, _date.month, _date.day)
        .difference(DateTime(picked.year, picked.month, picked.day))
        .inDays;
    if (delta == 0) return;
    // 换日期时，所有时刻一起挪，保证还在同一晚。
    setState(() {
      _date = _date.add(Duration(days: delta));
      _bedTime = _bedTime.add(Duration(days: delta));
      _finalWake = _finalWake.add(Duration(days: delta));
      _lightsOut = _lightsOut?.add(Duration(days: delta));
      _sleepOnset = _sleepOnset?.add(Duration(days: delta));
    });
  }

  // ------------------------------------------------------------------
  // 保存 / 删除
  // ------------------------------------------------------------------

  void _save() {
    // 醒来必须在上床之后；跨过午夜也算在后面（23:00 上床、07:00 起床是合法的）。
    if (minutesApart(_bedTime, _finalWake) == 0) {
      _toast('醒来时间要晚于上床时间（跨夜也算）');
      return;
    }

    final store = StoreScope.of(context);
    final entry = widget.entry;
    if (entry == null) {
      store.addSleepEntry(
        SleepEntry(
          id: AppStore.newId('sl'),
          date: _date,
          bedTime: _bedTime,
          lightsOut: _lightsOut,
          sleepOnset: _sleepOnset,
          finalWake: _finalWake,
          awakenings: _awakenings,
          wasoMinutes: _wasoMinutes,
          screenMinutes: _screenMinutes,
          caffeine: _caffeine,
          alcohol: _alcohol,
          napMinutes: _napMinutes,
          sleepiness: _sleepiness,
          preSleepAnxiety: _preSleepAnxiety,
          note: _noteCtrl.text.trim(),
        ),
      );
    } else {
      entry.date = _date;
      entry.bedTime = _bedTime;
      entry.lightsOut = _lightsOut;
      entry.sleepOnset = _sleepOnset;
      entry.finalWake = _finalWake;
      entry.awakenings = _awakenings;
      entry.wasoMinutes = _wasoMinutes;
      entry.screenMinutes = _screenMinutes;
      entry.caffeine = _caffeine;
      entry.alcohol = _alcohol;
      entry.napMinutes = _napMinutes;
      entry.sleepiness = _sleepiness;
      entry.preSleepAnxiety = _preSleepAnxiety;
      entry.note = _noteCtrl.text.trim();
      store.updateSleepEntry(entry);
    }
    Navigator.of(context).pop();
  }

  Future<void> _confirmDelete() async {
    final entry = widget.entry;
    if (entry == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除这条日记？'),
        content: const Text('删了就找不回来了。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    StoreScope.of(context).removeSleepEntry(entry.id);
    Navigator.of(context).pop();
  }

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }
}

/// 睡眠效率配色：≥85% 好、80~85% 一般、<80% 偏低。
Color _effColor(BuildContext context, double eff) {
  final scheme = Theme.of(context).colorScheme;
  if (eff >= 85) return scheme.primary;
  if (eff >= 80) return scheme.tertiary;
  return scheme.error;
}

// ---------------------------------------------------------------------------
// 小组件
// ---------------------------------------------------------------------------

/// 当场算出来的睡眠效率 + 一行拆解（卧床多久 / 真正睡着多久）。
class _EfficiencyLine extends StatelessWidget {
  const _EfficiencyLine({
    required this.efficiency,
    required this.timeInBed,
    required this.totalSleep,
  });

  final double efficiency;
  final int timeInBed;
  final int totalSleep;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('睡眠效率', style: TextStyle(fontSize: 14)),
              const SizedBox(width: 10),
              Text(
                '${efficiency.round()}%',
                style: TextStyle(
                  fontSize: 24,
                  fontWeight: FontWeight.w700,
                  color: _effColor(context, efficiency),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '卧床 ${durationText(timeInBed)} · 睡着 ${durationText(totalSleep)}',
            style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
          ),
        ],
      ),
    );
  }
}

/// 「标签 + 数值 + [−step] [+step]」的一行。
///
/// 步进按钮上直接写出步长（−15 / +5），用户不用猜按一下会变多少。
class _TimeStepperRow extends StatelessWidget {
  const _TimeStepperRow({
    super.key,
    required this.label,
    required this.value,
    required this.step,
    required this.onMinus,
    required this.onPlus,
    this.onClear,
    this.hint,
  });

  final String label;
  final String value;
  final int step;
  final VoidCallback? onMinus;
  final VoidCallback? onPlus;
  final VoidCallback? onClear;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 14)),
                if (hint != null)
                  Text(
                    hint!,
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          if (onClear != null)
            TextButton(
              onPressed: onClear,
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.only(right: 8),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                '清除',
                style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
              ),
            ),
          Text(
            value,
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w600,
              color: scheme.onSurface,
            ),
          ),
          const SizedBox(width: 8),
          _StepButton(text: '−$step', onTap: onMinus),
          const SizedBox(width: 6),
          _StepButton(text: '+$step', onTap: onPlus),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({required this.text, required this.onTap});

  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    return OutlinedButton(
      onPressed: onTap,
      style: OutlinedButton.styleFrom(
        visualDensity: VisualDensity.compact,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        minimumSize: const Size(0, 36),
      ),
      child: Text(text, style: const TextStyle(fontSize: 13)),
    );
  }
}

/// 加减号控件（次数、分钟数）——「详细」里的那些字段用。
class _StepperRow extends StatelessWidget {
  const _StepperRow({
    required this.label,
    required this.value,
    required this.onChanged,
    this.hint,
    this.step = 5,
    this.max = 600,
    this.unit = ' 分钟',
  });

  final String label;
  final String? hint;
  final int value;
  final ValueChanged<int> onChanged;
  final int step;
  final int max;
  final String unit;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(label, style: const TextStyle(fontSize: 13)),
                if (hint != null)
                  Text(
                    hint!,
                    style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
                  ),
              ],
            ),
          ),
          Text(
            '$value$unit',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: scheme.primary,
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: value > 0 ? () => onChanged(value - step) : null,
            icon: const Icon(Icons.remove_circle_outline, size: 20),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: value < max ? () => onChanged(value + step) : null,
            icon: const Icon(Icons.add_circle_outline, size: 20),
          ),
        ],
      ),
    );
  }
}

/// 「从手表截图导入」入口卡片。
class _ImportCard extends StatelessWidget {
  const _ImportCard({required this.busy, required this.onTap});

  final bool busy;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Card(
      elevation: 0,
      color: scheme.primaryContainer.withValues(alpha: 0.4),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              if (busy)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                )
              else
                Icon(Icons.photo_camera_outlined,
                    size: 20, color: scheme.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  busy ? '正在看图…' : '从手表截图导入',
                  style: const TextStyle(
                      fontSize: 13, fontWeight: FontWeight.w600),
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: scheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
