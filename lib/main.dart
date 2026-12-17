// 行为激活（BA）自用 App。
//
// 结构：
//   models.dart   数据模型（Goal / Task / ActivityLog / LlmProfile）
//   store.dart    本地 JSON 存储 + 全局状态
//   llm.dart      OpenAI 兼容 LLM 客户端 + BA 拆解 / 回顾 prompt
//   widgets.dart  进度环、掌控×愉悦散点图、带标签滑块、折叠区
//   log_sheet.dart 做之前记预期 / 做完了记实际 两个弹窗
//   sleep_trend.dart 最近 7 晚的睡眠趋势（睡眠页和回顾页共用）
//   feedback.dart 预期 vs 实际的差值文案
//   pages/        today / goals / review / sleep / settings / chat
//
// 导航：底栏只有 3 个 Tab（今天 / 方向 / 回顾）。
//   · 设置在「今天」右上角的图标里
//   · 睡眠是「今天」页上的一行入口，也是「回顾」页那张睡眠卡片
//   · 聊天是高级功能，默认关；打开后「今天」右上角出现聊天图标

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

import 'pages/goals_page.dart';
import 'pages/review_page.dart';
import 'pages/today_page.dart';
import 'store.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final store = await AppStore.load();
  runApp(BaApp(store: store));
}

/// 把 AppStore 注入 widget 树，页面用 StoreScope.of(context) 拿到。
/// （StoreScope 定义在 store.dart，避免页面与 main 互相 import）

class BaApp extends StatefulWidget {
  const BaApp({super.key, required this.store, this.httpClient});
  final AppStore store;

  /// 测试用：注入假的 HTTP 客户端（聊天页用）。
  final http.Client? httpClient;

  @override
  State<BaApp> createState() => _BaAppState();
}

class _BaAppState extends State<BaApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 退到后台 / 即将被系统回收时，立刻把待写入的数据落盘。
    // 否则 300ms 防抖窗口里做的修改会丢。
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.detached ||
        state == AppLifecycleState.hidden) {
      widget.store.flush();
    }
  }

  @override
  Widget build(BuildContext context) {
    return StoreScope(
      store: widget.store,
      child: MaterialApp(
        title: '行为激活',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF4F46E5)),
          useMaterial3: true,
        ),
        home: HomeShell(httpClient: widget.httpClient),
      ),
    );
  }
}

/// 首页底部导航的壳：3 个 Tab（今天 / 方向 / 回顾）。
///
/// 原来是 6 个。设置移到「今天」右上角；睡眠、聊天从 Tab 降级成入口
/// （聊天还是高级功能，默认关 —— 见 FeatureFlags）。
class HomeShell extends StatefulWidget {
  const HomeShell({super.key, this.httpClient});

  /// 测试用：注入假的 HTTP 客户端（聊天页用）。
  final http.Client? httpClient;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: IndexedStack(
        index: _index,
        children: [
          TodayPage(httpClient: widget.httpClient),
          const GoalsPage(),
          const ReviewPage(),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: '今天',
          ),
          NavigationDestination(
            icon: Icon(Icons.explore_outlined),
            selectedIcon: Icon(Icons.explore),
            label: '方向',
          ),
          NavigationDestination(
            icon: Icon(Icons.insights_outlined),
            selectedIcon: Icon(Icons.insights),
            label: '回顾',
          ),
        ],
      ),
    );
  }
}
