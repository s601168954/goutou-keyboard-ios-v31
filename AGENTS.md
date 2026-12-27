# AGENTS.md — 狗头军师 iOS 项目长期交接与开发规范

> **重要**：每次新会话启动时请先完整读取本文件；每次完成重要改动、发版、编译或真机安装后，务必更新本文件底部的「当前进度与交接清单」。

---

## 1. 项目概览与工作目录

- **项目名称**：狗头军师（`GoutouInput` / `goutou-keyboard-ios`），面向 iPhone 的高情商中文聊天军师 + 微信输入法风格九宫格/26键全拼键盘。
- **代码仓库路径**：本地工作区 `repo/` 子目录
- **桌面 IPA 输出目录**：本地桌面目录（`Desktop/`）
- **真机环境**：
  - 设备：个人自测 iPhone（详见本地工作区外层 `AGENTS.md`，此处已脱敏）
  - 签名方式：免费 Apple ID + **SideStore**（`LiveContainer+SideStore`，配合 `LocalDevVPN` 手机本地续签）或电脑端 **Sideloadly**。
  - **关键约束**：免费 Apple ID 有 **3 个激活 App 上限**与 **10 个 App ID / 周上限**，且不支持付费 App Group 权限。因此：
    1. 严禁把 `GoutouCaptureWidget` 灵动岛扩展重新打包进宿主 App（保留 `GoutouInput.app` + `GoutouKeyboard.appex` 共 2 个 Target）；
    2. 宿主 App ↔ 键盘扩展跨进程通信必须同时走 **App Group（可选）+ 自定义 UTI 剪贴板通道 `com.goutou.smart-bridge.v1`（免费 Apple ID 必通，且保留用户原纯文本）**，详见 [Shared/GoutouSmartBridge.swift](Shared/GoutouSmartBridge.swift)。

---

## 2. GitHub 仓库与云端 macOS CI 构建

- **唯一有效构建库**：`https://github.com/s601168954/goutou-keyboard-ios-v31`（Git remote 名：`private-v31`；附带严格「保留所有权利 · 禁止二开与商用」[`LICENSE`](LICENSE)，切换为 Public 后享有 GitHub Actions 免费无限 macOS 编译额度）。
- **注意**：
  - `shen6011` 自己名下私有库的免费 Actions 额度已耗尽，**不要**推去 `shen6011/goutou-keyboard-ios` 编包；一律推 `private-v31` 的 `main` 分支。
  - Windows 环境下访问 GitHub API / 下载 Artifact 必须走代理且加证书参数：
    ```powershell
    curl.exe -s --ssl-no-revoke -x socks5h://127.0.0.1:10808 ...
    ```
  - CI 配置文件：[`.github/workflows/build-ios.yml`](.github/workflows/build-ios.yml)，使用 `macos-15-intel` + 预编译 `XcodeGen 2.49.1` 避开 GitHub ARM64 节点排队拥堵，全流程约 10～14 分钟。
  - **Windows GUI 工具铁律**：启动 `sideloadly.exe` 等持久化 GUI 应用时，**不要**用 `run_command` 里的 `Start-Process`（PowerShell 退出会杀子进程），请使用 `cua-driver` 的 `launch_app`。

---

## 3. 代码架构与核心文件索引

### 3.1 完整版 `goutoujunshi` Skill（43 篇知识库 + 按需路由）
- 上游来源：`https://github.com/shengjidaguai-china/goutoujunshi`（23 篇实战指南 + 20 篇专业知识库）
- 打包脚本：[tools/build-skill-kb.py](tools/build-skill-kb.py) → 生成：
  - 主 App 完整全文：[App/Resources/SkillKB/goutou-skill-kb.json](App/Resources/SkillKB/goutou-skill-kb.json)（~391 KB）
  - 键盘轻量索引：[Keyboard/Resources/SkillKB/goutou-skill-kb.json](Keyboard/Resources/SkillKB/goutou-skill-kb.json)（~93 KB，保键盘低内存）
- 路由与 8 套离线速发锦囊：[Shared/GoutouSkillRouter.swift](Shared/GoutouSkillRouter.swift)
- 键盘核心人格：[Keyboard/GoutouSkill.md](Keyboard/GoutouSkill.md)
- 主 App 43 篇典籍离线阅读器：[App/SkillLibraryView.swift](App/SkillLibraryView.swift)

### 3.2 键盘扩展（`Keyboard/`）
- 顶栏（极简 34pt，防 iOS 26 圆角越界）：[Keyboard/WeTypeTopBarView.swift](Keyboard/WeTypeTopBarView.swift)
  - 唯一一只狗头 `🐶` 位于最左（点开中控菜单切 9 键/26 键/英文/皮肤/自动识屏开关，长按进豪华军师工作台）
  - 中间 4 个图标：`⚡` 识屏/下句、`✨` 润色/豪华工作台、`📖` 43 篇离线锦囊、`😊` 表情
  - 最右仅保留纯净向下箭头 `⌄` 收起键盘（无多余键盘切换键）
- 九宫格主键盘：[Keyboard/NineKeyKeyboardView.swift](Keyboard/NineKeyKeyboardView.swift)
  - 已彻底去除九宫格键帽角落数字；右列发送键上方为空闲态「换行」/ 拼字态「重输」（无第二只狗头）
- 26 键全拼与英文：[Keyboard/FullPinyinKeyboardView.swift](Keyboard/FullPinyinKeyboardView.swift)
- 豪华军师工作台（键盘内 4 Tab：策略下句 / 润色大师 / 43 篇离线锦囊 / 档案速切）：[Keyboard/GoutouDeluxeHubView.swift](Keyboard/GoutouDeluxeHubView.swift)
- 抽屉面板集合（候选网格 / 符号 / 数字 / 剪贴板 / 2×4 中控）：[Keyboard/WeTypeOverlaysView.swift](Keyboard/WeTypeOverlaysView.swift)
- 主控制器：[Keyboard/KeyboardViewController.swift](Keyboard/KeyboardViewController.swift)
  - 紧凑高度：空闲 `224pt` / 拼字 `230pt` / 智能条 `226pt` / 豪华工作台 `296pt` / 经典面板 `302pt`
- AI 网络客户端（独立 ephemeral `URLSession` + 宽容 JSON 解析）：[Keyboard/GoutouAIClient.swift](Keyboard/GoutouAIClient.swift)
- ATS 权限：[Keyboard/Info.plist](Keyboard/Info.plist) 与 [App/Info.plist](App/Info.plist) 均已开启 `NSAllowsArbitraryLoads = true`

### 3.3 主 App 与无感识屏（`App/` & `Shared/`）
- 五标签主界面（军师 / 实战 / 人物 / 灵感 / 设置）：[App/ContentView.swift](App/ContentView.swift)
- 后台无感识屏 AppIntent：[App/Intents/AnalyzeScreenChatIntent.swift](App/Intents/AnalyzeScreenChatIntent.swift)
- 键盘外区域智能裁剪器（自动剔除键盘与输入框避免污染 OCR）：[Shared/ChatScreenCropper.swift](Shared/ChatScreenCropper.swift)
- 本地人物记忆库与 AI 分析编排：[App/GoutouMemoryVault.swift](App/GoutouMemoryVault.swift)
- Pro 离线资源（约 100MB 旗舰体量）：
  - 30 万 Pro 零拷贝 `mmap` 拼音词库 + 11,756 Bigram 联想：[Shared/GoutouLexiconPro.swift](Shared/GoutouLexiconPro.swift)
  - 10.4 万 × 512 维离线中文语义向量引擎：[App/GoutouSemanticEngine.swift](App/GoutouSemanticEngine.swift)
  - 16 张高清狗头斗图贴纸 + 6 套机械键盘音效

---

## 4. CI 回归测试与版本改动红线（改代码必守）

0. **版本递增与改动克制铁律（用户明确规定）**：
   - **每次改动版本号只递增 `+0.0.1`**（补丁位，例如 `4.0.1 → 4.0.2 → 4.0.3`），严禁擅自大跨度跳主版本/次版本；
   - **严禁擅自大改**：只做用户明确要求的小步增量修改，不主动重构或大改无关页面与架构，除非用户明确提出“大改”。
1. **`SharedChatUpdateCheck`**：`Keyboard/KeyboardViewController.swift` 中**严禁出现** `Timer.scheduledTimer`、`Timer(` 或 `while true`（轮询监听器必须在 `Shared/GoutouSmartBridge.swift` 用 `DispatchSourceTimer` 实现，延时动作使用 `DispatchQueue.main.asyncAfter`）。
2. **`NineKeyCheck`**：不要改动 `NineKeyInputEngine.pinyinHint`、`candidates`、`flushText()` 以及 `GoutouPinyinTable.syllablesByDigits` 的原有语义；微信输入法增强逻辑走 `weTypeState()` / `GoutouLexiconPro`。
3. **`GoutouPanelTests`**：经典全屏 `GoutouPanelView` 的高度 `302pt`、分页断言及按钮文案契约必须保持不变；新增 `Shared/` 文件如果被 `Keyboard/` 引用，必须同时加进 `project.yml` 的 `GoutouKeyboard` 和 `GoutouPanelTests` 两个 Target。
4. **提交前本地必跑**：`python tools/check-swift-braces.py` 确保全部 Swift 文件花括号配平为 0 错误。

---

## 5. SideStore 续签与侧载注意事项

- **电脑端 Sideloadly** 装的 App **不会**自动进入手机 SideStore 的 `My Apps`，且 SideStore 刷新时会吊销 Sideloadly 的证书。
- 要想永久纯手机 7 天续签：
  1. 用 `LiveContainer+SideStore.ipa`（官方 nightly，含内置 SideStore）重签修复 `LiveContainer` 后，先连 `LocalDevVPN` 进内置 SideStore 登录 Apple ID 并刷新一次 `LiveContainer` 本身；
  2. 再把新版 `GoutouInput-*.ipa` 传到手机「文件」，在 SideStore 点 `+` 安装（务必选 **Keep App Extensions**）。
- 安装后手机必开两项权限：
  - `设置 → 通用 → 键盘 → 狗头军师 → 允许完全访问`（不开则微信内键盘无法联网！）
  - `设置 → App → 狗头军师 → 从其他 App 粘贴 → 允许`

---

## 6. 当前进度与交接清单（每次会话结束前更新）

- **最新已产出成品**：
  - `v4.0.1`（Run `#10` 一次全绿通过，`GoutouInput-v4.0.1-unsigned.ipa`，约 `102.7 MB`）：含完整版 43 篇 `goutoujunshi` Skill 典籍、紧凑不越界 iOS 26 键盘（224pt、去数字、去双狗头、发送上方换行、右端纯向下箭头）、修复微信识屏网络失败与键盘外区域裁剪。
  - `v4.0.3`（Run `#12` 一次全绿通过，`GoutouInput-v4.0.3-unsigned.ipa`，约 `102.98 MB`）：已下载至桌面验证完毕。
  - 手机已装：`v4.0.0 Pro` + `LiveContainer+SideStore`（`v3.8.18 + SS 0.7.0`）。
- **正在构建的新版本**：`v4.0.5`（遵循每次只递增 `+0.0.1` 规范，「地表最强全栈情商操作系统」10 大前沿系统合体，累计 17 合 1 超级兵器库）：
  1. **🕸️ 人物关系知识图谱星图**（[Shared/GoutouKnowledgeGraph.swift](Shared/GoutouKnowledgeGraph.swift) + [App/KnowledgeGraphView.swift](App/KnowledgeGraphView.swift)）：6 大簇辐射星图可视化 + 盲区侦测 + 点选星点一键生成话题切入；
  2. **⚔️ 博弈论 3 步先手预测树**（[App/GameTheoryPlannerView.swift](App/GameTheoryPlannerView.swift)）：Depth-3 Lookahead，3 条战略路径 × 3 步推演（你发 → TA 反应概率 → 反手杀招 + 胜率评分）；
  3. **🧪 无限自定义军师技能工坊**（[Shared/GoutouSkillStudio.swift](Shared/GoutouSkillStudio.swift) + [App/SkillStudioView.swift](App/SkillStudioView.swift)）：12 套进阶高阶插件一键启停 + 无限自建专属 Skill 与斜杠指令，实时同步至键盘执行；
  4. **🏥 关系危机 72 小时急救中心**（[App/CrisisERView.swift](App/CrisisERView.swift)）：吵架/已读不回/社死/冷淡 30 秒止血 + 0-2h/2-24h/24-72h 分时段 SOP + AI 定制急救包；
  5. **🧠 微信黑话 & 微表情权威破译词典**（[Shared/GoutouWeChatSubtextDict.swift](Shared/GoutouWeChatSubtextDict.swift) + [App/SubtextDictView.swift](App/SubtextDictView.swift)）：深度接入键盘 X 光照妖镜，0ms 离线破译「改天/洗澡/嗯/[微笑]/原则上可以」等 21 组核心暗语；
  6. **🏆 高难 Boss 实战闯关道场**（[App/EQBossArenaView.swift](App/EQBossArenaView.swift)）：6 大地狱级社交 Boss 实时过招 + 军师评判打分；
  7. **📊 每周情商成长战报**（[App/WeeklyEQReportView.swift](App/WeeklyEQReportView.swift)）：6 维能力雷达 + 全联系人关系温度排行；
  8. **🚀 军师超级兵器库（17 合 1 总指挥中心）**（[App/SuperHubView.swift](App/SuperHubView.swift)）：优雅收纳全部 17 大系统（含前序 43 篇 Skill、大语料 Tone DNA、短句连发、亲密度滑块、发前防翻车体检、朋友圈视觉破冰、AI 分身预演沙盘、关系心电图、群聊生存大师、约会现场暗袋、语音提词导演、斜杠极速代写）。
- **CI 与协议更新（2026-12-28）**：
  - 已新增中英双语严格 [`LICENSE`](LICENSE)（Source-Available / All Rights Reserved，严禁二开、修改、重新分发与商用）并在 [`README.md`](README.md) 顶部与 [`THIRD-PARTY.md`](THIRD-PARTY.md) 补全版权声明；
  - 已彻底清理 `repo/` 及历史提交中的个人设备 UDID / Apple ID 邮箱信息，安全准备切换为 Public 公开库以恢复免费无限 macOS 云端编译；
  - 全部 `v4.0.5` 代码（107/107 Swift 文件自检通过）已就绪，待仓库设为 Public 后立即编译并下载 `GoutouInput-v4.0.5-unsigned.ipa` 到桌面。
- **下一步待办**：
  1. 将 `s601168954/goutou-keyboard-ios-v31` 设为 Public 后，触发/重跑 CI 编译 `v4.0.5` 并下载 `GoutouInput-v4.0.5-unsigned.ipa` 到桌面。
