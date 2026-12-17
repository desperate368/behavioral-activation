// AI 聊天页。
//
// 三个关键点：
//   1. **流式输出** —— MiniMax-M4 非流式要 10~60 秒，等待框是空的会以为卡死。
//      流式第一个字通常 1 秒内到。
//   2. **顶栏能切模型** —— 像 DSH 那样点一下模型名就展开模型列表，
//      每个会话记住自己用的模型。
//   3. **带记忆** —— 自动从对话里抽取值得长期记住的事（作息、偏好、困扰），
//      下次聊天时自动带上；用户可以在「记忆」页里看、改、删。

import 'dart:async';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import '../chat.dart';
import '../llm.dart';
import '../memory.dart';
import '../models.dart';
import '../store.dart';
import 'memory_page.dart';

class ChatPage extends StatefulWidget {
  const ChatPage({super.key, this.httpClient});

  /// 测试用：注入假的 HTTP 客户端。
  final http.Client? httpClient;

  @override
  State<ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<ChatPage> {
  final _input = TextEditingController();
  final _scroll = ScrollController();

  String? _sessionId;
  bool _streaming = false;
  String? _error;
  StreamSubscription<String>? _sub;

  /// 已经拿到的模型列表（切模型时用）。
  List<String> _models = const [];
  bool _loadingModels = false;

  /// 上次刷新的时刻（给流式节流用）。
  DateTime _lastPaint = DateTime.now();

  @override
  void dispose() {
    _sub?.cancel();
    _input.dispose();
    _scroll.dispose();
    super.dispose();
  }

  AppStore get _store => StoreScope.of(context);

  // ---------- 会话 ----------

  ChatSession _ensureSession() {
    final store = _store;
    if (_sessionId != null) {
      for (final s in store.chatSessions) {
        if (s.id == _sessionId) return s;
      }
    }
    // 没有指定会话时**接着上一次聊**，而不是开一个空白的新对话——
    // 每次打开 App 都看到空白的聊天框是很别扭的。
    final sessions = store.chatSessions;
    if (sessions.isNotEmpty) {
      final s = sessions.first; // 已按 updatedAt 倒序
      _sessionId = s.id;
      return s;
    }
    final profile = store.defaultProfile;
    final s = store.newChatSession(model: profile.model);
    _sessionId = s.id;
    return s;
  }

  /// 当前显示的会话（没指定就取最近的那个）。
  ChatSession? get _currentSession {
    final store = _store;
    if (_sessionId != null) {
      for (final s in store.chatSessions) {
        if (s.id == _sessionId) return s;
      }
    }
    return store.chatSessions.isEmpty ? null : store.chatSessions.first;
  }

  void _startNewSession() {
    _sub?.cancel();
    final s = _store.newChatSession(model: _store.defaultProfile.model);
    setState(() {
      _sessionId = s.id;
      _streaming = false;
      _error = null;
      _input.clear();
    });
  }

  Future<void> _pickSession() async {
    final store = _store;
    final sessions = store.chatSessions;
    if (sessions.isEmpty) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('历史对话',
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            for (final s in sessions)
              ListTile(
                title: Text(s.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  '${s.model.isEmpty ? '默认模型' : s.model} · '
                  '${_relativeTime(s.updatedAt)}',
                ),
                selected: s.id == _sessionId,
                onTap: () => Navigator.of(ctx).pop(s.id),
                trailing: IconButton(
                  icon: const Icon(Icons.delete_outline),
                  tooltip: '删除对话',
                  onPressed: () {
                    store.removeChatSession(s.id);
                    Navigator.of(ctx).pop();
                    if (_sessionId == s.id) {
                      setState(() => _sessionId = null);
                    }
                  },
                ),
              ),
          ],
        ),
      ),
    );
    if (picked != null && mounted) {
      setState(() {
        _sessionId = picked;
        _error = null;
      });
    }
  }

  // ---------- 模型切换 ----------

  Future<void> _pickModel() async {
    final store = _store;
    final profile = store.defaultProfile;
    final session = _ensureSession();

    setState(() => _loadingModels = true);
    List<String> models = _models;
    if (models.isEmpty) {
      try {
        models = await LlmClient.listModels(profile);
        if (mounted) setState(() => _models = models);
      } catch (e) {
        if (mounted) {
          setState(() => _loadingModels = false);
          _showError('拉不到模型列表：$e');
        }
        return;
      }
    }
    if (!mounted) return;
    setState(() => _loadingModels = false);

    // 一次面板里同时选「思考等级」和「模型」—— 像 DSH 那样，
    // 两个都是「这一轮用什么脑子思考」的一部分。
    final picked = await showModalBottomSheet<_ModelPick>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => _ModelLevelSheet(
        models: models,
        currentModel: session.model.isEmpty ? profile.model : session.model,
        currentLevel: session.thinkingLevel.isEmpty
            ? profile.reasoningEffort
            : session.thinkingLevel,
        defaultLevel: profile.reasoningEffort,
      ),
    );
    if (picked == null || !mounted) return;

    if (picked.model != session.model) {
      session.model = picked.model;
    }
    if (picked.level != session.thinkingLevel) {
      session.thinkingLevel = picked.level;
    }
    store.updateChatSession(session);
    setState(() {});
  }

  // ---------- 发消息 ----------

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _streaming) return;

    final store = _store;
    final profile = store.defaultProfile;
    if (profile.apiKey.trim().isEmpty) {
      _showError('还没配置 API Key——去「设置 → AI 厂商」里填一个，或点「粘贴」从剪贴板贴入。');
      return;
    }

    final session = _ensureSession();
    _input.clear();
    setState(() => _error = null);

    store.addChatMessage(
      sessionId: session.id,
      role: 'user',
      content: text,
    );
    // 标题用第一条用户消息
    final msgs = store.messagesOf(session.id);
    if (msgs.length == 1 && session.title == '新对话') {
      session.title = text.length > 20 ? '${text.substring(0, 20)}…' : text;
      store.updateChatSession(session);
    }

    final assistant = store.addChatMessage(
      sessionId: session.id,
      role: 'assistant',
      content: '',
      model: session.model.isEmpty ? profile.model : session.model,
    );

    setState(() => _streaming = true);
    _scrollToBottom();

    // 组装上下文：系统提示 + 相关记忆 + 睡眠/行为数据 + 历史
    final history = store.messagesOf(session.id)
        .where((m) => m.id != assistant.id && m.content.trim().isNotEmpty)
        .toList();

    // 长期记忆是高级功能：开关关着就不带记忆，也不抽记忆（入口在「设置 → 高级功能」）
    final memories = store.features.memory
        ? retrieveMemories(store.memories, text, limit: 8)
        : <MemoryEntry>[];
    for (final m in memories) {
      store.markMemoryUsed(m);
    }

    final context = buildUserContext(
      memories: memories,
      sleepEntries: store.recentSleepEntries(nights: 3),
      logs: store.logs.reversed.take(5).toList().reversed.toList(),
    );

    final messages = <Map<String, String>>[
      {
        'role': 'system',
        'content': context.isEmpty
            ? kChatSystemBase
            : '$kChatSystemBase\n$context',
      },
      for (final m in history)
        {'role': m.role, 'content': m.content},
    ];

    final client = ChatClient(client: widget.httpClient);
    final buf = StringBuffer();
    try {
      final stream = client.streamChat(
        profile: profile,
        model: session.model.isEmpty ? null : session.model,
        reasoningEffort:
            session.thinkingLevel.isEmpty ? null : session.thinkingLevel,
        messages: messages,
      );
      await for (final delta in stream) {
        buf.write(delta);
        assistant.content = buf.toString();
        if (mounted) {
          // 节流：M4 流式一秒能吐十几个 chunk，每个都 setState 会掉帧。
          // 60ms 刷一次就够顺滑了。
          final now = DateTime.now();
          if (now.difference(_lastPaint).inMilliseconds >= 60) {
            _lastPaint = now;
            setState(() {});
            _scrollToBottom();
          }
        }
      }
      if (assistant.content.trim().isEmpty) {
        assistant.content = '（模型没有返回内容）';
        assistant.failed = true;
      }
      store.updateChatMessage(assistant);
    } catch (e) {
      final partial = buf.toString();
      assistant.content = partial.isEmpty ? '出错了：$e' : '$partial\n\n（中断：$e）';
      assistant.failed = true;
      store.updateChatMessage(assistant);
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) {
        setState(() => _streaming = false);
        _scrollToBottom();
      }
    }

    // 说完之后，顺手看看这轮有没有值得记住的事（后台做，不挡界面）
    unawaited(_maybeExtractMemories(session.id));
  }

  /// 隔几轮抽一次记忆：太频繁会浪费调用，也不该每句都记。
  Future<void> _maybeExtractMemories(String sessionId) async {
    final store = _store;
    if (!store.features.memory) return;
    final msgs = store.messagesOf(sessionId);
    final exchanges = msgs.where((m) => m.role == 'user').length;
    if (exchanges < 2 || exchanges % 2 != 0) return;

    final profile = store.defaultProfile;
    if (profile.apiKey.trim().isEmpty) return;

    try {
      final fresh = await extractMemories(
        profile: profile,
        conversation: msgs,
        existing: store.memories,
      );
      for (final m in fresh) {
        store.addMemory(m.content, source: 'auto', category: m.category);
      }
    } catch (_) {
      // 抽取失败不影响聊天，静默忽略
    }
  }

  // ---------- UI ----------

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.animateTo(
          _scroll.position.maxScrollExtent,
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  @override
  Widget build(BuildContext context) {
    final store = _store;
    final scheme = Theme.of(context).colorScheme;
    final session = _currentSession;
    final messages = session == null ? <ChatMessage>[] : store.messagesOf(session.id);
    final model = (session?.model.isNotEmpty ?? false)
        ? session!.model
        : store.defaultProfile.model;

    // 思考等级：会话自己的优先，否则跟随默认厂商配置。
    final levelWire = (session?.thinkingLevel.isNotEmpty ?? false)
        ? session!.thinkingLevel
        : store.defaultProfile.reasoningEffort;
    final levelLabel = levelWire.isEmpty
        ? null
        : ThinkingLevel.fromWire(levelWire).label;

    return Scaffold(
      appBar: AppBar(
        title: GestureDetector(
          onTap: _pickSession,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(session?.title ?? '新对话',
                  maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(
                _streaming ? '正在回复…' : '点标题切换对话',
                style: TextStyle(fontSize: 11, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
        actions: [
          // 模型切换（像 DSH 那样，点模型名展开列表）
          Padding(
            padding: const EdgeInsets.only(right: 4),
            child: ActionChip(
              avatar: _loadingModels
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : Icon(Icons.smart_toy_outlined,
                      size: 16, color: scheme.primary),
              label: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 150),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Flexible(
                      child: Text(
                        model,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                    if (levelLabel != null) ...[
                      const Text(' · ',
                          style: TextStyle(fontSize: 11)),
                      Text(
                        levelLabel,
                        style: TextStyle(
                            fontSize: 11, color: scheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
              onPressed: _pickModel,
            ),
          ),
          // 长期记忆是高级功能：开关打开才有这个入口（默认关）
          if (StoreScope.of(context).features.memory)
            IconButton(
              icon: const Icon(Icons.psychology_outlined),
              tooltip: '记忆',
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => const MemoryPage()),
              ),
            ),
          IconButton(
            icon: const Icon(Icons.add_comment_outlined),
            tooltip: '新对话',
            onPressed: _startNewSession,
          ),
        ],
      ),
      body: Column(
        children: [
          Expanded(
            child: messages.isEmpty
                ? _emptyState(context)
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
                    itemCount: messages.length,
                    itemBuilder: (ctx, i) =>
                        _MessageBubble(message: messages[i]),
                  ),
          ),
          if (_error != null)
            Container(
              width: double.infinity,
              color: scheme.errorContainer,
              padding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text(_error!,
                  style: TextStyle(fontSize: 12, color: scheme.onErrorContainer)),
            ),
          _inputBar(context),
        ],
      ),
    );
  }

  Widget _emptyState(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.forum_outlined, size: 56, color: scheme.primary),
            const SizedBox(height: 16),
            Text('问我点什么',
                style: TextStyle(
                    fontSize: 18, fontWeight: FontWeight.w600, color: scheme.onSurface)),
            const SizedBox(height: 8),
            Text(
              '我知道你的睡眠日记和行为记录，\n也记得你之前说过的事。',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
    );
  }

  Widget _inputBar(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                controller: _input,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => _send(),
                decoration: InputDecoration(
                  hintText: '说点什么…',
                  isDense: true,
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: BorderSide.none,
                  ),
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 16, vertical: 12),
                ),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              onPressed: _streaming ? null : _send,
              icon: _streaming
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.arrow_upward),
            ),
          ],
        ),
      ),
    );
  }

  String _relativeTime(DateTime t) {
    final d = DateTime.now().difference(t);
    if (d.inMinutes < 1) return '刚刚';
    if (d.inMinutes < 60) return '${d.inMinutes} 分钟前';
    if (d.inHours < 24) return '${d.inHours} 小时前';
    return '${t.month}/${t.day}';
  }
}

/// 一次选择的结果：模型 + 思考等级。
class _ModelPick {
  const _ModelPick({required this.model, required this.level});
  final String model;
  final String level;
}

/// 「思考等级 + 模型」选择面板。
///
/// 参照 DSH 的交互：模型和思考强度放在一起，因为它们是同一件事的两面
/// —— 用哪个模型、让它想多久。
class _ModelLevelSheet extends StatefulWidget {
  const _ModelLevelSheet({
    required this.models,
    required this.currentModel,
    required this.currentLevel,
    required this.defaultLevel,
  });

  final List<String> models;
  final String currentModel;
  final String currentLevel;
  final String defaultLevel;

  @override
  State<_ModelLevelSheet> createState() => _ModelLevelSheetState();
}

class _ModelLevelSheetState extends State<_ModelLevelSheet> {
  late String _model = widget.currentModel;
  late String _level = widget.currentLevel;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isDefaultLevel = _level == widget.defaultLevel;
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
            maxHeight: MediaQuery.of(context).size.height * 0.8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text('思考等级与模型',
                  style:
                      TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  isDefaultLevel
                      ? '跟随默认厂商设置'
                      : ThinkingLevel.fromWire(_level).hint,
                  style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
                ),
              ),
            ),
            // 思考等级：横向 chips
            SizedBox(
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final lv in ThinkingLevel.values)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(lv.label),
                        selected: _level == lv.wireValue,
                        onSelected: (_) => setState(() => _level = lv.wireValue),
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 20),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  const Padding(
                    padding: EdgeInsets.fromLTRB(20, 0, 20, 4),
                    child: Text('模型',
                        style:
                            TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
                  ),
                  for (final m in widget.models)
                    ListTile(
                      title: Text(m),
                      trailing:
                          m == _model ? const Icon(Icons.check) : null,
                      selected: m == _model,
                      onTap: () => setState(() => _model = m),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: Row(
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
                        _ModelPick(model: _model, level: _level),
                      ),
                      child: const Text('用这个'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// 一条消息的气泡。
class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message});

  final ChatMessage message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isUser = message.isUser;
    final bg = isUser ? scheme.primary : scheme.surfaceContainerHighest;
    final fg = isUser ? scheme.onPrimary : scheme.onSurface;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment:
            isUser ? MainAxisAlignment.end : MainAxisAlignment.start,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (!isUser) ...[
            CircleAvatar(
              radius: 12,
              backgroundColor: scheme.secondaryContainer,
              child: Icon(Icons.smart_toy_outlined,
                  size: 14, color: scheme.onSecondaryContainer),
            ),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.only(
                  topLeft: const Radius.circular(18),
                  topRight: const Radius.circular(18),
                  bottomLeft: Radius.circular(isUser ? 18 : 4),
                  bottomRight: Radius.circular(isUser ? 4 : 18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (message.model.isNotEmpty && !isUser)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Text(message.model,
                          style: TextStyle(
                              fontSize: 10, color: fg.withValues(alpha: 0.6))),
                    ),
                  Text(message.content.isEmpty ? '…' : message.content,
                      style: TextStyle(fontSize: 15, height: 1.4, color: fg)),
                  if (message.failed)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text('（这条没说完）',
                          style: TextStyle(
                              fontSize: 10, color: fg.withValues(alpha: 0.7))),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
