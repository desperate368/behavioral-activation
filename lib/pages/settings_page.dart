// 设置页：一屏之内只看得到「厂商：MiniMax ▾」。
//
// 厂商配置放在 App 里而不是写死在代码里，是因为：
//   - MiniMax / DeepSeek / OpenAI 的 BaseUrl 与模型名会变
//   - 想换成任何 OpenAI 兼容服务（包括本地代理）只要改一行 BaseUrl
//   - Key 只存在本机，不进版本库
//
// 精简之后：
//   AI    厂商（只有 MiniMax 一项）+ 高级（BaseUrl / 模型 / Key / 推理强度）+ 其他厂商…
//   数据  备份与恢复
//   高级功能（默认全关）：AI 聊天 / 长期记忆 / AI 洞察

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../llm.dart';
import '../models.dart';
import '../store.dart';
import '../widgets.dart';

class SettingsPage extends StatelessWidget {
  const SettingsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final scheme = Theme.of(context).colorScheme;

    final miniMax = store.miniMaxProfile;
    final current = store.defaultProfile;
    // 其余 6 个厂商折起来。MiniMax 的三条（三个域名）算同一个厂商，不在这里出现。
    final others = store.profiles.where((p) => !isMiniMaxProfile(p)).toList();

    return Scaffold(
      appBar: AppBar(title: const Text('设置')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 40),
        children: [
          // ---------- AI ----------
          const _Header('AI'),
          // 厂商只显示一项：MiniMax（三个域名对用户来说是同一个厂商，
          // App 内部按 cn → minimaxi → chat 自动重试）
          _ProviderRow(
            current: current,
            onPick: () => _pickProvider(context, store),
          ),
          FoldSection(
            title: '高级（BaseUrl / 模型 / Key / 推理强度）',
            children: [_ProfileCard(profile: miniMax)],
          ),
          FoldSection(
            title: others.isEmpty ? '其他厂商…' : '其他厂商…（${others.length} 个）',
            children: [
              Text(
                '任何 OpenAI 兼容服务都能用 —— 换个 BaseUrl 和模型名就行。',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              const SizedBox(height: 10),
              ...others.map((p) => _ProfileCard(profile: p)),
              OutlinedButton.icon(
                onPressed: () => _editProfile(context, store, null),
                icon: const Icon(Icons.add),
                label: const Text('添加厂商配置'),
              ),
              const SizedBox(height: 12),
            ],
          ),
          const SizedBox(height: 20),

          // ---------- 数据 ----------
          const _Header('数据'),
          FoldSection(
            title: '备份与恢复',
            children: [
              // 本地存储
              Card(
                elevation: 0,
                color: scheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        '本地存储',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '所有数据只保存在这台设备上，没有账号也没有云同步。\n'
                        '文件位置：${store.dataFilePath ?? '（不可用）'}',
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.6,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _copyPath(context, store),
                              icon: const Icon(Icons.copy, size: 18),
                              label: const Text('复制路径'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () => _export(context, store),
                              icon: const Icon(Icons.save_alt, size: 18),
                              label: const Text('导出 JSON'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '导出只把文件留在本机。卸载 App 或换签名重装会丢数据——'
                        '想跨设备保存，用下面的「复制备份」。',
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.6,
                          color: scheme.outline,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 10),

              // 备份与恢复
              Card(
                elevation: 0,
                color: scheme.surfaceContainerLow,
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12)),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.backup_outlined,
                              size: 16, color: scheme.primary),
                          const SizedBox(width: 6),
                          const Text(
                            '复制备份 / 从剪贴板恢复',
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '「复制备份」把全部数据变成一段文本放进剪贴板——'
                        '粘到微信收藏/备忘录/邮件里就等于存到云端了，卸载也不怕。\n'
                        '「从剪贴板恢复」再把那段文本粘回来。',
                        style: TextStyle(
                          fontSize: 11,
                          height: 1.6,
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton.icon(
                              onPressed: () => _copyBackup(context, store),
                              icon: const Icon(Icons.copy_all, size: 18),
                              label: const Text('复制备份'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: FilledButton.tonalIcon(
                              onPressed: () => _restoreBackup(context, store),
                              icon: const Icon(Icons.restore, size: 18),
                              label: const Text('从剪贴板恢复'),
                            ),
                          ),
                        ],
                      ),
                      if (store.backupFilePath != null) ...[
                        const SizedBox(height: 10),
                        Text(
                          '恢复前的自动备份：${store.backupFilePath}',
                          style: TextStyle(
                            fontSize: 10,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
          const SizedBox(height: 20),

          // ---------- 高级功能 ----------
          FoldSection(
            title: '高级功能（默认全关）',
            children: [
              Text(
                '关掉只是把入口藏起来，数据和代码都留着；打开才出现。',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
              for (final f in AppFeature.values)
                CheckboxListTile(
                  key: Key('feature_${f.key}'),
                  value: store.features.isOn(f),
                  onChanged: (v) => store.setFeature(f, v ?? false),
                  title: Text(f.label, style: const TextStyle(fontSize: 13)),
                  subtitle: Text(
                    f.hint,
                    style: TextStyle(
                      fontSize: 11,
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                ),
              const SizedBox(height: 12),
            ],
          ),

          FoldSection(
            title: '关于',
            children: [
              Text(
                '行为激活（BA）自用工具。\n'
                '记录每次行为后的掌控感与愉悦感，用真实数据看见自己：\n'
                '哪些事让你有掌控感、哪些事在偷偷消耗你、你的预期有多不靠谱。',
                style: TextStyle(
                  fontSize: 11,
                  height: 1.7,
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
            ],
          ),
        ],
      ),
    );
  }

  /// 厂商选择：下拉里只有一项 MiniMax。
  ///
  /// 以前这里有 9 个预设，其中 3 个其实都是 MiniMax（三个域名），
  /// 用户得自己挑一个、挑错了还不知道。现在合并成一项，
  /// 连不上时 App 内部按 cn → minimaxi → chat 自动重试。
  Future<void> _pickProvider(BuildContext context, AppStore store) async {
    final current = store.defaultProfile;
    final onMiniMax = isMiniMaxProfile(current);
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                '选择厂商',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
            ),
            ListTile(
              leading: Icon(
                onMiniMax ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                size: 20,
              ),
              title: const Text('MiniMax'),
              subtitle: const Text(
                '三个域名自动重试（cn → minimaxi → chat）',
                style: TextStyle(fontSize: 11),
              ),
              selected: onMiniMax,
              onTap: () {
                store.useMiniMax();
                Navigator.of(ctx).pop();
              },
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Future<void> _copyPath(BuildContext context, AppStore store) async {
    final path = store.dataFilePath;
    if (path == null) return;
    await Clipboard.setData(ClipboardData(text: path));
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('已复制文件路径')),
    );
  }

  Future<void> _export(BuildContext context, AppStore store) async {
    await store.save();
    final path = store.dataFilePath;
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('已保存到：${path ?? '未知位置'}')),
    );
  }

  /// 把全部数据复制到剪贴板（存到微信收藏/备忘录等地方）。
  Future<void> _copyBackup(BuildContext context, AppStore store) async {
    await store.flush();
    final json = store.exportJson();
    await Clipboard.setData(ClipboardData(text: json));
    if (!context.mounted) return;
    _toast(
      context,
      '已复制 ${json.length} 个字符到剪贴板。粘到微信收藏或备忘录里保存，卸载也不怕。',
    );
  }

  /// 从剪贴板恢复。
  Future<void> _restoreBackup(BuildContext context, AppStore store) async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final raw = data?.text?.trim() ?? '';
    if (raw.isEmpty) {
      if (!context.mounted) return;
      _toast(context, '剪贴板是空的');
      return;
    }
    if (!raw.startsWith('{')) {
      if (!context.mounted) return;
      _toast(context, '剪贴板里的内容不像备份数据（不是 JSON）');
      return;
    }
    if (!context.mounted) return;

    // 先让用户选合并还是替换
    final mode = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('怎么恢复？'),
        content: Text(
          '剪贴板里有一份备份（${raw.length} 个字符）。\n\n'
          '「合并」= 保留现有数据，把备份里没有的补进来。\n'
          '「替换」= 清空现有数据，完全用备份覆盖。\n\n'
          '两种方式都会先把当前数据自动备份一份。',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.of(ctx).pop('replace'),
            child: const Text('替换'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop('merge'),
            child: const Text('合并'),
          ),
        ],
      ),
    );
    if (mode == null) return;

    final ok = await store.importJson(raw, merge: mode == 'merge');
    if (!context.mounted) return;
    _toast(
      context,
      ok
          ? (mode == 'merge' ? '已合并恢复' : '已覆盖恢复')
          : '恢复失败：内容不是有效的备份',
    );
  }
}

/// 「厂商  MiniMax ▾」这一行 —— 设置页 AI 区唯一默认可见的东西。
class _ProviderRow extends StatelessWidget {
  const _ProviderRow({required this.current, required this.onPick});

  final LlmProfile current;
  final VoidCallback onPick;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    // 三个域名都是 MiniMax，所以默认厂商是其中任何一个时都显示「MiniMax」
    final name = isMiniMaxProfile(current) ? 'MiniMax' : current.name;
    return InkWell(
      key: const Key('provider_row'),
      borderRadius: BorderRadius.circular(8),
      onTap: onPick,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(
          children: [
            const Text('厂商', style: TextStyle(fontSize: 13)),
            const Spacer(),
            Text(
              name,
              style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
            ),
            Icon(Icons.arrow_drop_down, size: 20, color: scheme.onSurfaceVariant),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(
        text,
        style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
      ),
    );
  }
}

class _ProfileCard extends StatefulWidget {
  const _ProfileCard({required this.profile});
  final LlmProfile profile;

  @override
  State<_ProfileCard> createState() => _ProfileCardState();
}

class _ProfileCardState extends State<_ProfileCard> {
  bool _testing = false;
  bool _loadingModels = false;
  String? _result;
  bool _ok = false;

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final p = widget.profile;

    return Card(
      elevation: 0,
      margin: const EdgeInsets.only(bottom: 10),
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: p.isDefault ? BorderSide(color: scheme.primary, width: 1.4) : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                // 名字要能缩：备用域名的预设名很长（「MiniMax（备用域名 minimaxi.com）」），
                // 不加 Expanded 在 360dp 宽的手机上整行会溢出。
                Expanded(
                  child: Text(
                    p.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontSize: 14, fontWeight: FontWeight.w600),
                  ),
                ),
                if (p.isDefault) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    decoration: BoxDecoration(
                      color: scheme.primaryContainer,
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: Text(
                      '默认',
                      style: TextStyle(
                        fontSize: 10,
                        color: scheme.onPrimaryContainer,
                      ),
                    ),
                  ),
                ],
                if (!p.isDefault)
                  TextButton(
                    onPressed: () => store.setDefaultProfile(p.id),
                    child: const Text('设为默认'),
                  ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_outlined, size: 18),
                  onPressed: () => _editProfile(context, store, p),
                ),
              ],
            ),
            const SizedBox(height: 4),
            _kv('BaseUrl', p.baseUrl),
            _kv('模型', p.model),
            _kv(
              'Key',
              p.apiKey.isEmpty ? '（未填写）' : '••••••••${p.apiKey.length > 6 ? p.apiKey.substring(p.apiKey.length - 4) : ''}',
              trailing: p.apiKey.isEmpty
                  ? null
                  : IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: '复制 API Key',
                      icon: const Icon(Icons.copy, size: 16),
                      onPressed: () => _copyText(context, p.apiKey, 'API Key 已复制'),
                    ),
            ),
            if (p.groupId.isNotEmpty) _kv('GroupId', p.groupId),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _testing ? null : () => _test(p),
                    icon: _testing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.wifi_tethering, size: 18),
                    label: Text(_testing ? '测试中…' : '测试连接'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _loadingModels ? null : () => _loadModels(p),
                    icon: _loadingModels
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.list_alt, size: 18),
                    label: Text(_loadingModels ? '拉取中…' : '可用模型'),
                  ),
                ),
                if (!p.isDefault && store.profiles.length > 1) ...[
                  const SizedBox(width: 4),
                  IconButton(
                    onPressed: () => store.removeProfile(p.id),
                    icon: Icon(Icons.delete_outline, color: scheme.outline),
                  ),
                ],
              ],
            ),
            if (_result != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Icon(
                    _ok ? Icons.check_circle : Icons.error_outline,
                    size: 15,
                    color: _ok ? scheme.primary : scheme.error,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _result!,
                      style: TextStyle(
                        fontSize: 11,
                        color: _ok ? scheme.primary : scheme.error,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _kv(String k, String v, {Widget? trailing}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 62,
            child: Text(
              k,
              style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: Text(
              v,
              style: const TextStyle(fontSize: 11),
            ),
          ),
          ?trailing,        ],
      ),
    );
  }
  Future<void> _loadModels(LlmProfile p) async {
    setState(() {
      _loadingModels = true;
      _result = null;
    });
    try {
      final models = await LlmClient.listModels(p);
      if (!mounted) return;
      setState(() {
        _loadingModels = false;
        if (models.isEmpty) {
          _result = '这个厂商没返回模型列表，手填模型名吧';
          _ok = false;
          return;
        }
        _result = '可用模型（${models.length} 个）：${models.take(6).join(", ")}'
            '${models.length > 6 ? " …" : ""}';
        _ok = true;
      });
      if (!mounted) return;
      // 让用户从列表里挑一个
      final picked = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        builder: (ctx) => SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: Text('选择模型',
                    style: TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w600)),
              ),
              ...models.map((m) => ListTile(
                    dense: true,
                    title: Text(m, style: const TextStyle(fontSize: 13)),
                    trailing: m == p.model
                        ? Icon(Icons.check,
                            size: 16, color: Theme.of(ctx).colorScheme.primary)
                        : null,
                    onTap: () => Navigator.of(ctx).pop(m),
                  )),
            ],
          ),
        ),
      );
      if (picked != null && picked.isNotEmpty) {
        p.model = picked;
        if (!mounted) return;
        StoreScope.of(context).saveProfile(p);
        setState(() => _result = '模型已切换为 $picked');
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingModels = false;
        _result = e.toString();
        _ok = false;
      });
    }
  }

  Future<void> _test(LlmProfile p) async {
    setState(() {
      _testing = true;
      _result = null;
    });
    try {
      final out = await LlmClient().testConnection(p);
      if (!mounted) return;
      setState(() {
        _testing = false;
        _ok = true;
        _result = '连接正常：$out';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _testing = false;
        _ok = false;
        _result = e.toString();
      });
    }
  }
}

/// API Key 输入框。
///
/// 为什么要有「粘贴 / 复制」按钮：
/// 1. API Key 很长，手打不现实；
/// 2. 某些手机（小米等）的「安全键盘」禁止在输入框里选中/复制文本，
///    长按选择根本没法用——所以必须能完全绕开键盘，走系统剪贴板。
/// 3. 眼睛按钮可以临时显示明文，方便核对填对没有。
class _ApiKeyField extends StatefulWidget {
  const _ApiKeyField({required this.controller, this.helperText});

  final TextEditingController controller;
  final String? helperText;

  @override
  State<_ApiKeyField> createState() => _ApiKeyFieldState();
}

class _ApiKeyFieldState extends State<_ApiKeyField> {
  bool _obscure = true;

  Future<void> _copy() async {
    final text = widget.controller.text.trim();
    if (text.isEmpty) {
      _toast(context, 'Key 是空的，没什么可复制');
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _toast(context, 'API Key 已复制到剪贴板');
  }

  Future<void> _paste() async {
    final data = await Clipboard.getData(Clipboard.kTextPlain);
    final text = data?.text?.trim() ?? '';
    if (text.isEmpty) {
      if (!mounted) return;
      _toast(
        context,
        '读不到剪贴板。可能内容为空，或系统限制了后台读取——'
        '请先把 Key 复制一次（在别的 App 里复制完立刻回到这里），再点「粘贴」。',
      );
      return;
    }
    widget.controller.text = text;
    widget.controller.selection =
        TextSelection.collapsed(offset: text.length);
    setState(() {});
    if (mounted) _toast(context, '已从剪贴板填入 ${text.length} 个字符');
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: widget.controller,
                obscureText: _obscure,
                maxLines: 1,
                autocorrect: false,
                enableSuggestions: false,
                style: const TextStyle(fontSize: 13),
                decoration: InputDecoration(
                  labelText: 'API Key',
                  isDense: true,
                  suffixIcon: IconButton(
                    visualDensity: VisualDensity.compact,
                    tooltip: _obscure ? '显示明文' : '隐藏',
                    icon: Icon(
                      _obscure ? Icons.visibility_off_outlined : Icons.visibility_outlined,
                      size: 18,
                    ),
                    onPressed: () => setState(() => _obscure = !_obscure),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              onPressed: _paste,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                minimumSize: const Size(0, 0),
              ),
              child: const Text('粘贴', style: TextStyle(fontSize: 12)),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              onPressed: _copy,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 16),
                minimumSize: const Size(0, 0),
              ),
              child: const Text('复制', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
        if (widget.helperText != null)
          Padding(
            padding: const EdgeInsets.only(top: 4, left: 4),
            child: Text(
              widget.helperText!,
              style: TextStyle(fontSize: 10, color: scheme.onSurfaceVariant),
            ),
          ),
      ],
    );
  }
}

/// 统一的轻提示。
void _toast(BuildContext context, String message) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(message)));
}

/// 复制任意文本到剪贴板。
Future<void> _copyText(BuildContext context, String text, String message) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (context.mounted) _toast(context, message);
}

Future<void> _editProfile(
    BuildContext context, AppStore store, LlmProfile? existing) async {
  final nameCtrl = TextEditingController(text: existing?.name ?? '新厂商');
  final urlCtrl = TextEditingController(text: existing?.baseUrl ?? '');
  final modelCtrl = TextEditingController(text: existing?.model ?? '');
  final keyCtrl = TextEditingController(text: existing?.apiKey ?? '');
  final gidCtrl = TextEditingController(text: existing?.groupId ?? '');
  var effort = existing?.reasoningEffort ?? '';

  await showDialog<void>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDlg) => AlertDialog(
        title: Text(existing == null ? '添加厂商配置' : '编辑厂商配置'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                decoration: const InputDecoration(labelText: '名称'),
              ),
              TextField(
                controller: urlCtrl,
                decoration: const InputDecoration(
                  labelText: 'BaseUrl',
                  hintText: 'https://api.minimax.cn/v1',
                ),
              ),
              TextField(
                controller: modelCtrl,
                decoration: const InputDecoration(
                  labelText: '模型',
                  hintText: 'MiniMax-M3.1-Flash',
                ),
              ),
              _ApiKeyField(
                controller: keyCtrl,
                helperText: '点「粘贴」从剪贴板直接填入，不用手打（避开安全键盘）',
              ),
              TextField(
                controller: gidCtrl,
                decoration: const InputDecoration(
                  labelText: 'GroupId（可选）',
                  helperText: 'MiniMax 部分接口需要，会作为 query 参数附加',
                ),
              ),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerLeft,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('推理强度',
                        style: TextStyle(fontSize: 13)),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        for (final lv in ThinkingLevel.values)
                          ChoiceChip(
                            label: Text(lv.label,
                                style: const TextStyle(fontSize: 12)),
                            selected: effort == lv.wireValue,
                            onSelected: (_) => setDlg(() => effort = lv.wireValue),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '只对认这个参数的厂商（MiniMax M 系列）有效。\n'
                      '「默认」= 不发送这个参数，由模型自己决定。\n'
                      '实测 M4：不带 low 要 65 秒，带 low 只要 14 秒，'
                      '而且不容易被截断。',
                      style: TextStyle(
                        fontSize: 10,
                        height: 1.5,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final p = LlmProfile(
                id: existing?.id ??
                    AppStore.newId('p'),
                name: nameCtrl.text.trim().isEmpty
                    ? '未命名'
                    : nameCtrl.text.trim(),
                baseUrl: urlCtrl.text.trim(),
                model: modelCtrl.text.trim(),
                apiKey: keyCtrl.text.trim(),
                groupId: gidCtrl.text.trim(),
                isDefault: existing?.isDefault ?? false,
                reasoningEffort: effort,
              );
              store.saveProfile(p);
              if (existing == null) {
                store.setDefaultProfile(p.id);
              }
              Navigator.of(ctx).pop();
            },
            child: const Text('保存'),
          ),
        ],
      ),
    ),
  );
}
