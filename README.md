# 行为激活（BA）

一个用 Flutter 写的**行为激活（Behavioral Activation）**自用工具：记录每次行为后的
**掌控感**与**愉悦感**，用真实数据看见自己 —— 哪些事让你有掌控感、哪些事在偷偷消耗你、
你的预期有多不靠谱。

配合 AI 做两件事：**把大目标拆成小到不可能失败的第一步**、**读懂一段时间的行为记录**。

---

## 为什么这么设计

行为激活疗法（BA）的最小数据单元**不是「待办」，是「活动 + 预期心情 + 实际心情」**。
少了「预期」这一层，它就退化成普通 todo，AI 也没什么可加的。所以每条记录同时存：

| | 预期愉悦 | 实际愉悦 | 预期掌控 | 实际掌控 |
|---|---|---|---|---|
| 倒垃圾 | 1 | 3 | 2 | 4 |

差值是整个系统唯一能反映「**认知在改变**」的信号：

- 回顾页会告诉你「你连续 N 次预计做完会变差，实际都变好了」
- 它是**预期校准**的依据，也是最有说服力的自我证据

另外两条硬规则，代码里都守着：

1. **掌控感与愉悦感分开存**，绝不合成一个「满意度」——BA 要求每天至少一个掌控感活动 +
   一个愉悦感活动，合并会丢掉配比信号。回顾页的「行为配比检查」会显式提示是否在用
   低阻力的愉快活动回避真正想做的事。
2. **进度条挂在目标上**。目标层进度 = 已完成子任务 / 全部子任务，而每个子任务完成时
   都记了掌控感，所以这条进度条累计的是**掌控感证据**，不只是打过多少勾。

---

## 功能

底栏三个 Tab：

- **今天** —— 一屏三件事：今天做一件事 / 昨晚睡得怎么样 / 你的证据（预期偏差）。
  「开始做」只问预期，「做完了」只问实际，做完立刻看到差值。不想做可以「换一个」，
  也可以「跳过今天」——不扣分，只记一笔回避信号。
- **方向** —— 目标 → 子任务。可以手写，也可以让 AI 把目标拆成 3~7 步、第一步小到不可能失败。
  目标有「完成 / 不想做了（放弃原因也是数据）/ 搁置」三种归宿。
- **回顾** —— 掌控 × 愉悦散点图、最近 7 晚睡眠趋势，下面折着预期偏差、行为配比检查、
  目标结局、记录明细、AI 洞察。

其他：

- **睡眠日记**（CBT-I）：卧床时间、入睡潜伏期、夜醒、睡眠效率（85% / 80% 两条参考线），
  也可以从手表睡眠报告截图里让 AI 读图填表。
- **AI 聊天 / 长期记忆 / AI 洞察**：默认关闭，可在「设置 → 高级功能」里逐个打开。
- **数据全部在本机**：`ba_data.json` + 剪贴板备份 / 恢复 + 导出 JSON。

---

## 数据与隐私

- **没有账号、没有后端、没有云同步**，这个公开版本也没有应用内更新。
- 数据只保存在这台设备上（应用文档目录的 `ba_data.json`）。
- 仓库里**不含任何 API Key**。AI 的 Key 填在「设置」里，只存在本机。
- 只有 AI 功能会联网，而且只请求你在设置里配置的那个模型服务地址。
- 卸载 / 换签名重装会丢数据 —— 先在「设置 → 备份与恢复」里复制备份（一段 JSON 文本）。
- 覆盖安装（同一签名的更高版本）不会丢数据。

---

## 目录

```
lib/
  models.dart      Goal / Task / ActivityLog / LlmProfile / SleepEntry … + JSON 序列化
  store.dart       本地 JSON 存储 + 全局状态（ChangeNotifier）
  llm.dart         OpenAI 兼容 LLM 客户端 + BA 拆解 / 回顾 prompt
  chat.dart        AI 聊天 + 记忆 / 行为数据上下文
  memory.dart      长期记忆的规则检索 + LLM 抽取
  sleep.dart       CBT-I 睡眠效率计算与建议
  vision.dart      读手表睡眠报告截图
  widgets.dart     进度环、掌控×愉悦散点图、带标签滑块、折叠区
  log_sheet.dart   做之前记预期 / 做完了记实际 两个弹窗
  pages/           today / goals / review / sleep / settings / chat / memory
```

---

## 跑起来

需要 Flutter（Dart SDK `^3.14.0`）和 Android SDK。首次在本地跑先装依赖：

```bash
flutter pub get
flutter run              # 需要已连接设备或模拟器
flutter build apk --release
# 产物：build/app/outputs/flutter-apk/app-release.apk
```

- 包名 `com.demo.ba_app`，minSdk 24（Android 7.0+），应用名「行为激活」。
- release 包用 debug keystore 签名，方便直接侧载；要长期发布请换成自己的正式签名。
  换签名 = 无法覆盖安装，先备份数据。
- Android 构建使用国内 Maven / Gradle 镜像（见 `android/settings.gradle.kts`），
  网络环境不同可以自行调整。

---

## 配置 AI

设置页内置多个 OpenAI 兼容的厂商预设，**默认 MiniMax**（三个域名自动重试），
BaseUrl / 模型 / API Key 都可以改。首次使用到「设置 → 高级（BaseUrl / 模型 / Key）」
填入你自己的 API Key，再点「测试连接」。

| 名称 | 默认 BaseUrl | 默认模型 |
|---|---|---|
| MiniMax（默认） | `https://api.minimax.cn/v1` | `MiniMax-M4` |
| DeepSeek | `https://api.deepseek.com/v1` | `deepseek-chat` |
| OpenAI | `https://api.openai.com/v1` | `gpt-4o-mini` |
| 智谱 GLM | `https://open.bigmodel.cn/api/paas/v4` | `glm-4-flash` |
| 阿里百炼（通义千问） | `https://dashscope.aliyuncs.com/compatible-mode/v1` | `qwen-plus` |
| 硅基流动 | `https://api.siliconflow.cn/v1` | `Qwen/Qwen3-8B` |
| 自定义 / 本地代理 | `http://10.0.2.2:3400/v1` | `local-model` |

任何 OpenAI 兼容的 `/chat/completions` 服务都能接。`10.0.2.2` 是 Android 模拟器里
指向宿主机的别名。

---

## 测试

```bash
flutter analyze          # No issues found
flutter test             # 232 passed, 2 skipped
```

跳过的那 2 个是真实 API 连通性测试：不设 `MM_KEY` 就不跑。

```bash
flutter test --no-pub --dart-define="MM_KEY=<你的 Key>" test/live_api_test.dart
```

---

## AI 的边界

Prompt 写的是 **BA 的契约**，不是通用的「帮我拆任务」：

- 第一步必须**荒谬地小**（2 分钟内能做完且有可见产出），坏的例子是「整理思路 / 准备材料」
- 每步 ≤ 15 分钟，且有**可验证的产出**，禁止「想一想 / 梳理一下 / 反思」这类不可验证动作
- 总步数 3~7，宁少勿多；第 1 步是**最低可行版本**——状态很差时只做第 1 步也算数

回顾洞察的 prompt 只允许基于数据说事，明确禁止鸡汤和医学诊断。

> 这是一个自助工具，不是医疗器械，也不替代专业帮助。如果状态持续恶化，
> 请去找专业人士。

---

## License

[MIT](LICENSE)
