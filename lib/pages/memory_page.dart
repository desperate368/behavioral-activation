// 记忆管理页：看 AI 记住了什么，改、删、手动加。
//
// 这页的存在很重要：记忆是 AI 自己抽的，如果用户看不到、不能删，
// 那「AI 偷偷记了我什么」就是件让人不安的事。所以原则是——
// **你随时能看到它记了什么，也能随时让它忘掉。**

import 'package:material_ui/material_ui.dart';

import '../models.dart';
import '../store.dart';

class MemoryPage extends StatefulWidget {
  const MemoryPage({super.key});

  @override
  State<MemoryPage> createState() => _MemoryPageState();
}

class _MemoryPageState extends State<MemoryPage> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final store = StoreScope.of(context);
    final scheme = Theme.of(context).colorScheme;
    final all = store.memories;
    final list = _filter.isEmpty
        ? all
        : all
            .where((m) =>
                m.content.contains(_filter) || m.category.contains(_filter))
            .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('记忆'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: '手动添加',
            onPressed: () => _addManually(store),
          ),
        ],
      ),
      body: Column(
        children: [
          if (all.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
              child: TextField(
                onChanged: (v) => setState(() => _filter = v),
                decoration: InputDecoration(
                  hintText: '搜索记忆…',
                  isDense: true,
                  prefixIcon: const Icon(Icons.search, size: 18),
                  filled: true,
                  fillColor: scheme.surfaceContainerHighest,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Text(
              all.isEmpty
                  ? 'AI 会在聊天里自动挑出值得长期记住的事，存到这里。'
                  : '一共 ${all.length} 条。聊天时会把相关的几条带上。',
              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant),
            ),
          ),
          Expanded(
            child: all.isEmpty
                ? _empty(scheme)
                : list.isEmpty
                    ? Center(
                        child: Text('没有匹配的记忆',
                            style: TextStyle(
                                fontSize: 13, color: scheme.onSurfaceVariant)),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: list.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (ctx, i) =>
                            _MemoryTile(memory: list[i], store: store),
                      ),
          ),
        ],
      ),
    );
  }

  Widget _empty(ColorScheme scheme) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.psychology_outlined, size: 56, color: scheme.primary),
              const SizedBox(height: 16),
              Text('还没有记忆',
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                      color: scheme.onSurface)),
              const SizedBox(height: 8),
              Text(
                '跟 AI 多聊几轮，它会自动挑出\n值得长期记住的事（作息、偏好、在纠结的事）。\n\n'
                '也可以点右上角 + 手动加一条。',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      );

  Future<void> _addManually(AppStore store) async {
    final ctrl = TextEditingController();
    final catCtrl = TextEditingController();
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('手动添加一条记忆'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: '内容',
                hintText: '例如：通常凌晨一点半才睡得着',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: catCtrl,
              decoration: const InputDecoration(
                labelText: '分类（可选）',
                hintText: '作息 / 工作 / 偏好 / 困扰',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (text != null && text.isNotEmpty && mounted) {
      store.addMemory(text, source: 'manual', category: catCtrl.text.trim());
    }
  }
}

class _MemoryTile extends StatelessWidget {
  const _MemoryTile({required this.memory, required this.store});

  final MemoryEntry memory;
  final AppStore store;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final isAuto = memory.source == 'auto';

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(memory.content,
                      style: const TextStyle(fontSize: 14, height: 1.35)),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      _Tag(
                        label: isAuto ? 'AI 记的' : '手动',
                        color: isAuto ? scheme.primary : scheme.tertiary,
                      ),
                      if (memory.category.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        _Tag(label: memory.category, color: scheme.secondary),
                      ],
                      if (memory.useCount > 0) ...[
                        const SizedBox(width: 8),
                        Text('用过 ${memory.useCount} 次',
                            style: TextStyle(
                                fontSize: 11, color: scheme.onSurfaceVariant)),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 20),
              tooltip: '编辑',
              onPressed: () => _edit(context),
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 20),
              tooltip: '让 AI 忘掉',
              onPressed: () => _confirmDelete(context),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _edit(BuildContext context) async {
    final ctrl = TextEditingController(text: memory.content);
    final catCtrl = TextEditingController(text: memory.category);
    final text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('改这条记忆'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              autofocus: true,
              maxLines: 3,
              decoration: const InputDecoration(labelText: '内容'),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: catCtrl,
              decoration: const InputDecoration(labelText: '分类（可选）'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    if (text != null && text.isNotEmpty) {
      memory.content = text;
      memory.category = catCtrl.text.trim();
      store.updateMemory(memory);
    }
  }

  Future<void> _confirmDelete(BuildContext context) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('让 AI 忘掉这条？'),
        content: Text('「${memory.content}」\n\n删掉之后 AI 就不会再提这件事了。'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('忘掉'),
          ),
        ],
      ),
    );
    if (ok == true) {
      store.removeMemory(memory.id);
    }
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(label,
          style: TextStyle(fontSize: 10, color: color, height: 1.6)),
    );
  }
}
