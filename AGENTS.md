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
    2. 宿主 App ↔ 键盘扩展跨进程通信必须同时走 **App Group（可选）+ 自定义 UTI / `GTB1:` 零机密白名单安全胶囊通道 `com.goutou.smart-bridge.v1`（免费 Apple ID 必通，≤8192 字节 / ≤300s TTL，绝不携带 `apiKey`/`baseURL`/私密档案与原话，且保留用户原纯文本）**，详见 [Shared/GoutouSmartBridge.swift](Shared/GoutouSmartBridge.swift)。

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

### 3.1 完整版军师典籍与全网严选高手实战 Skill（73 篇知识库 + 4D 智能路由 + 用户自定义秘籍）
- 双来源深度融合（详见 [`THIRD-PARTY.md`](THIRD-PARTY.md)）：
  - **30 篇「🔥高手实战」深度提炼 Skill**（[tools/master_skills/01..30-*.md](tools/master_skills)）：深度提炼全网高星开源恋爱/高情商 Skill 仓库方法论 + 经典心理学与谈判著作（Voss 战术共情与镜像、Gottman 情感邀约/四骑士/修复、Van Edwards 话题抓手、Manson 诚实筛选、Hussey 资格化与俏皮曲解、Aron 渐进自我暴露、Levine 依恋类型、Kahneman 峰终定律与蔡格尼克效应）+ 真实中文微信多轮实战范例，覆盖破冰、高分情绪价值、拉扯推拉、微信号解读、邀约铺垫、暧昧升温、主导权推进、双向投入评估、翻车救场、三阶体面止损与断联重启；
  - **43 篇 `goutoujunshi` 原版指南与知识库**（`https://github.com/shengjidaguai-china/goutoujunshi`，23 篇实战指南 + 20 篇专业知识库）；
  - **用户自定义专属秘籍**（主 App 导入/新建，经 App Group + Darwin IPC 实时同步到键盘，命中关键词优先级高于内置通用 Skill）。
- 打包脚本：[tools/build-skill-kb.py](tools/build-skill-kb.py) → 生成：
  - 主 App 完整全文：[App/Resources/SkillKB/goutou-skill-kb.json](App/Resources/SkillKB/goutou-skill-kb.json)（~513 KB，73 篇完整内容 + 实战口诀）
  - 键盘轻量路由索引：[Keyboard/Resources/SkillKB/goutou-skill-kb.json](Keyboard/Resources/SkillKB/goutou-skill-kb.json)（~151 KB，含 `promptExcerpt` / `streamCue` / `stages` / `keywords`、`body` 置空保低内存）
- 4D 智能路由器（26 类真实微信微信号探测 + 关键词 + `warmthScore` S1–S6 阶段加权 + 优先级分层 + 零半句截断按行裁切 + 去 AI 味短句门禁 + 0.3s SSE 极速流式 `streamCue` 注入 + 8 套离线速发锦囊 + 自定义秘籍持久化）：[Shared/GoutouSkillRouter.swift](Shared/GoutouSkillRouter.swift)
- 键盘核心人格：[Keyboard/GoutouSkill.md](Keyboard/GoutouSkill.md)
- 主 App 73 篇典籍离线阅读器与「+ 导入/新建我的专属秘籍」工作台：[App/SkillLibraryView.swift](App/SkillLibraryView.swift)

### 3.2 键盘扩展（`Keyboard/`）
- 顶栏（恒定 `44pt` 零跳动单槽仲裁 P0–P4，含空闲/拼字/实时流式候选 `.streamingReplies`/本地回看纠错 `.backCorrection` + 1 键撤销/Cursor-Tab 级原位外科手术 Diff `.inlineDiff` + 5 秒 1 键撤销/语义与共享旧梗幽灵补全 `.ghostTab` + 5 秒 1 键撤销/智能回复/活体副驾驶耳语 `.whisper`/私密问军师输入 `.privateAgentInput` 多态；整机键盘恒定 `260pt` = `44pt` 顶栏 + `216pt` 按键区）：[Keyboard/WeTypeTopBarView.swift](Keyboard/WeTypeTopBarView.swift)
  - 最左 `🐶` 中控 + 实时亲密度微胶囊，中间 `⚡` 识屏/下句、`✨` 润色/体检、`📖` 直达 `🧠问军师`、`😊` 表情，最右 `⌄` 收起键盘
- 拼音词库与全拼/九宫格引擎（线程安全异步预热、2~5 字简拼、`woxni` 混合拼、`niihao`/`woxiqng`/`shwnme` `<0.35ms` 物理邻键纠错、Viterbi 内建模糊音、`ProSpanCache` 10× 提速、英汉混输）：[Keyboard/GoutouPinyinTable.swift](Keyboard/GoutouPinyinTable.swift)、[Keyboard/NineKeyInputEngine.swift](Keyboard/NineKeyInputEngine.swift)、[Keyboard/FullPinyinInputEngine.swift](Keyboard/FullPinyinInputEngine.swift)
- 习惯词频自学习（严格按消费音节记账 + 字长分层隔离，高频单字绝不抢占长词/整句）：[Shared/GoutouUserFrequencyStore.swift](Shared/GoutouUserFrequencyStore.swift)
- 九宫格主键盘（零死区 `hitTest` 吸附 + `.touchDown` 0ms 出字 + 上滑 `2–9` 输数字 + 3 段加速连删）：[Keyboard/NineKeyKeyboardView.swift](Keyboard/NineKeyKeyboardView.swift)
- 26 键全拼与英文（零死区 `hitTest` + 顶排 `q-p` 气泡零裁切 + Shift 原位零重建 + 3 段加速连删）：[Keyboard/FullPinyinKeyboardView.swift](Keyboard/FullPinyinKeyboardView.swift)
- 机械键盘低延迟音效播放器（`AudioToolbox` `<1.5ms` 直驱 6 套 `.wav` 音效包）：[Keyboard/WeTypeSoundPlayer.swift](Keyboard/WeTypeSoundPlayer.swift)
- 键盘原生 AI Agent 4 标签工作台（`⚡出句` / `🧠问军师` / `✍️润色` / `🎯局势`；含 Goutou Code 实时工具执行时间线、1:1 数字孪生压测结论、档案改动一键撤回、跨天闭环浮窗卡、全场景通用技能快捷入口、两步沙盘后手、第三条路破局单问、军师自省纠偏卡与私密跨天跟进目标卡）：[Keyboard/GoutouDeluxeHubView.swift](Keyboard/GoutouDeluxeHubView.swift)
- 键盘本地发前顾问（停顿 ≥900ms + 按人/生命周期隔离 + C04 换店防改期 / v5.0.4 硬约束碰撞 / C05 未发第二段反问 / 自省态防冷敷衍 / C08 优质自然原话安静门禁）：[Keyboard/GoutouDraftAdvisor.swift](Keyboard/GoutouDraftAdvisor.swift)
- 键盘本地手动独立配置面板（绝不自动读剪贴板、拒收整包/桥包、API Key 全程遮挡不回显、保存/取消清空含隐藏端点的全部草稿、支持无密钥本地模型）：[Keyboard/GoutouLocalConfigEditorView.swift](Keyboard/GoutouLocalConfigEditorView.swift)
- 抽屉面板集合（120 字展开候选网格 +「全部/只看单字」快筛 / 符号 / 数字 / 屏蔽 `GTB1:`、`GOUTOU-AI/1` 与密钥特征的安全剪贴板 / 2×4 中控）：[Keyboard/WeTypeOverlaysView.swift](Keyboard/WeTypeOverlaysView.swift)
- 主控制器（原生 `setMarkedText` 框内拼写实时上屏、全输入路由 `emitTypedText`/`emitTypedBackspace`、`<5ms` 本地回看纠错与一键撤销、字节安全 SSE 流式候选消费、键盘内多步 ReAct 工具链离线/在线推理、私密跟进目标会话与 `GTAgentSignal` / `GTAgentInsightCapsule` 按人强隔离消费、光标移动失效清理与显式关闭退避、1 秒调教分级反馈、两步自博弈预演）：[Keyboard/KeyboardViewController.swift](Keyboard/KeyboardViewController.swift)
- 配置与安全存储（Keychain `apiKey` 原子写入/失败保留旧配置绝不回落明文、禁止公共剪贴板覆写配置、3 项独立功能开关 `sseStreamingEnabled` / `localBackCorrectionEnabled` / `clipboardBridgeTransferEnabled`）：[Keyboard/GoutouConfig.swift](Keyboard/GoutouConfig.swift)
- AI 网络客户端（独立 ephemeral `URLSession` + 字节安全 UTF-8 SSE 流式解析器 `GoutouCandidateSSEParser` + 协议路由与有界重试/非流降级 + 跨厂商思考强度）：[Keyboard/GoutouAIClient.swift](Keyboard/GoutouAIClient.swift)
- ATS 权限：[Keyboard/Info.plist](Keyboard/Info.plist) 与 [App/Info.plist](App/Info.plist) 均已开启 `NSAllowsArbitraryLoads = true`

### 3.3 主 App、Agent OS 5.0 运行时与无感识屏（`App/` & `Shared/`）
- 极简三标签主界面（`🧠军师` / `👥关系` / `🪪我的`）：[App/ContentView.swift](App/ContentView.swift)
- 统一真相账本与认知核心（纯 Foundation：`GoutouFactLedger` DAG 因果撤销与隐私脱敏快照、B1 中性语义判断、B2 分段发送追踪、B3 分级反馈与旧数据迁移、B4 原话/改写来源与否定翻转守卫、System 0 `<5ms` 本地回看纠错、44pt 单槽仲裁器 `GoutouTopBarArbiter`、草稿意图分类与建议自审）：[Shared/GoutouCognitiveCore.swift](Shared/GoutouCognitiveCore.swift)
- 跨屏/跨日多代理编排核心（纯 Foundation：5.0.5 跨屏增量合并与共享记忆隔离、5.0.6 跨日委派账本与幂等外部动作、5.0.7 分歧归因与反证撤回、5.0.8 最小冲突集软约束优先求解、5.0.11 多委派 UUID 强隔离仲裁、5.0.12 多模态去重/第三方/模拟沙盒隔离）：[Shared/GoutouAgentOrchestrator.swift](Shared/GoutouAgentOrchestrator.swift)
- 按人持久跟进会话与跨屏增量信号融合核心（纯 Foundation：`GTGoalSession`、`GTAgentSignal`、`GTSignalBuilder`、`GTGoalCard`）：[Shared/GoutouAgentSession.swift](Shared/GoutouAgentSession.swift)
- 键盘扩展运行时与双向同步（动态解析 `embedded.mobileprovision` 发现 App Group 与共享 Keychain，支持零剪贴板直传 + `GoutouAppGroupDeltaBridge` 键盘→主 App 双向增量回流 + 按人持久约束账本 `GTKeyboardConstraintLedger` + 按人持久 ReAct 对话 `GTKeyboardAgentChatStore` + System 0 上下文词库轻提权 `GoutouContextLexiconBooster` + 本地匿名指标 `GoutouAgentMetricsStore`）：[Shared/SharedConstants.swift](Shared/SharedConstants.swift)、[Shared/GoutouFullAgentCore.swift](Shared/GoutouFullAgentCore.swift)
- 键盘原生多步 ReAct 智能体（含泛化动态硬约束、真实分工统计 `GoutouInitiativeStats`、全 5 大出句出口统一防撞车质检、Hop-2 有界自愈重思与军师自省洞察胶囊）：[Shared/GoutouKeyboardAgentEngine.swift](Shared/GoutouKeyboardAgentEngine.swift)
- 狗头 AI Agent OS 5.0 基础运行时（`GoutouSelfProfile` / `GoutouTasteMemory` / `GoutouRollingStoryline` / `GoutouTurnDiffEngine` / `GoutouLiveCopilotGuard` / `GoutouPendingDraftCapsule` / `GoutouTwoStepPreview` / 国内直连天气&百科+可选博查/Tavily/高德 `GoutouAgentWebTools`）：[Shared/GoutouAgentOS.swift](Shared/GoutouAgentOS.swift)
- App Group 共享文件系统大脑与 `<5ms` Darwin 跨进程通知总线（纯 Foundation：`GoutouOSWorkspace` 维护 `SELF.md` / `TASTE.md` / 带快照撤回栈的 `people/<uuid>/DOSSIER.json+.md` / 跨周 `SESSIONS.jsonl` / `OPEN_LOOPS.json` / `LIVE_STATE.json` / 6 套全场景通用与自定义 `SKILLS/`，`GoutouDarwinIPC` 实现零轮询零剪贴板污染实时唤醒，严禁落盘密钥）：[Shared/GoutouOSWorkspace.swift](Shared/GoutouOSWorkspace.swift)
- 真正多轮 Function-Calling 自主智能体引擎与双子智能体（纯 Foundation：`GoutouAgentHarness` 原生 OpenAI `tools` → `tool_calls` → `role: "tool"` 5 跳有界循环 + HTTP 400 自动降级 JSON-Action 多轮工具协议 + 10 大真实工具 + 1:1 数字孪生压测子智能体 `GoutouDigitalTwinSubagent` + 去 AI 味口癖克隆子智能体 `GoutouVoiceClonerSubagent` + 不可绕过硬约束与停联防火墙）：[Shared/GoutouAgentHarness.swift](Shared/GoutouAgentHarness.swift)
- Goutou OS Ultra 前端极速核心引擎（纯 Foundation：`GoutouInlineDiffEngine` 原位外科手术 Diff + 撤销、`GoutouParallelDebateEngine` `async let` 真并发 3 专家辩论、`GoutouSpeculativePrefetchStore` 0.12s 预推演 3 分支缓存、`GoutouBrainServerClient` 可选私有大脑后端客户端与断连无感回退）：[Shared/GoutouUltraEngine.swift](Shared/GoutouUltraEngine.swift)
- Goutou OS Ultra 自进化大脑核心（纯 Foundation：`GoutouCausalPlaybookEngine` 因果策略胜率自学习、`GoutouMemoryCompactor` 睡眠记忆压缩去重与搬家/换工作矛盾消解、`GoutouGoalDAGStore` 多阶段目标路线图 DAG、`GoutouSkillForger` 高胜率自动技能锻造师、`GoutouWarRoomRadar` 全盘优先级作战雷达）：[Shared/GoutouEvolutionEngine.swift](Shared/GoutouEvolutionEngine.swift)
- Goutou Sovereign Agent OS 第一弹核心引擎（纯 Foundation：`GoutouPrivacyVault` 本地双射 PII 脱敏与无痕还原网关、`GoutouSuperTerminalParser` 全 App 穿透 9 类 `/超级终端`、`GoutouSemanticTabEngine` 语义外科 Diff 与共享旧梗幽灵补全、`GoutouSpokenIntentEngine` 大白话嘴替直转、`GoutouTrueDreamEngine` 微指纹基线+防误报反常雷达+三视角盲区+共享伏笔库+改写差分自学习、`GoutouDynamicDAGPlanner` 动态活体 DAG 与遇阻 Plan B 插枝、`GoutouDynamicSwarmEngine` 2 轮工具武装交叉质询动态蜂群 + `GoutouSovereignBrainClient`）：[Shared/GoutouSovereignOS.swift](Shared/GoutouSovereignOS.swift)
- 主 App 原生语音嘴替提词室 & 本地 PII 隐私脱敏网关页（基于 `SFSpeechRecognizer` `zh-CN` 实时听写 + 自定义敏感词管理与现场无损还原验证）：[App/VoiceIntentStudioView.swift](App/VoiceIntentStudioView.swift)
- 自托管零依赖私有大脑后端（纯 Python 3.9+ 标准库，0 外部 pip 依赖：`server/code_sandbox.py` AST 静态安全白名单+无密钥隔离 Python 沙盒+零依赖 SVG 出图、`server/tool_forge.py` 自主写代码造工具与热注册 MCP、`server/swarm_engine.py` 动态多智能体 2 轮交叉质询蜂群+深度做梦+动态 DAG+语义 Inline Tab、`server/goutou_brain_server.py` 多线程并发 + SSE 实时终端 `/v1/agent/swarm/stream` & `/v1/agent/stream` + SQLite & `GoutouOS/` Markdown 镜像、`server/mcp_bridge.py` 标准 MCP JSON-RPC 2.0 协议与 6 内置工具含 `sandbox.python` + 热插拔 `forged.*` + 外部 stdio 挂载、`server/dream_daemon.py` 24/7 后台压缩守护、`server/web_console.html` PC 大屏作战指挥台 Web IDE）：[server/code_sandbox.py](server/code_sandbox.py)、[server/tool_forge.py](server/tool_forge.py)、[server/swarm_engine.py](server/swarm_engine.py)、[server/goutou_brain_server.py](server/goutou_brain_server.py)、[server/mcp_bridge.py](server/mcp_bridge.py)、[server/dream_daemon.py](server/dream_daemon.py)、[server/web_console.html](server/web_console.html)、[server/README.md](server/README.md)
- 主 App「Goutou OS Ultra 作战控制台 IDE」（5 标签：作战雷达+全局深度做梦+语音嘴替/隐私网关入口+动态活体 DAG / 档案+512 维离线语义搜索+因果胜率表与技能锻造 / SELF / 技能 / Time-Sensitive 闭环）：[App/AgentWorkspaceIDEView.swift](App/AgentWorkspaceIDEView.swift)
- 确定性 CI 验收套件（纯 Foundation + Python 后端，全量门禁，共 522 项智能体合约 + 15 项后端/沙盒/锻造/蜂群/混合伴侣单测）：
  - `v5.0.2` 91 项核心合约（G01–G10 + M03–M12）：[tools/AgentOS502Check/main.swift](tools/AgentOS502Check/main.swift)
  - `v5.0.3` 69 项按人持久委托/跨屏信号/撤销合约：[tools/AgentSession503Check/main.swift](tools/AgentSession503Check/main.swift)
  - `v5.0.4` 54 项多步 ReAct/第三条路/军师自省/硬约束质检与零密钥胶囊合约：[tools/AgentReAct504Check/main.swift](tools/AgentReAct504Check/main.swift)
  - `v5.0.5 / v5.0.14` 80 项动态描述文件解析（含 `F01-12` 排除 `com.apple.token` 共享 Keychain 回归）/按人持久账本/泛化动态硬约束/Hop-2 自愈/双向 Delta 回流/真实分工/32 组回溯改字/System 0 提权与匿名指标合约（F01–F10）：[tools/AgentFull505Check/main.swift](tools/AgentFull505Check/main.swift)
  - `v5.0.6` 68 项 GoutouOS 共享文件系统/快照撤回/原生多轮 OpenAI `tool_calls` 循环/HTTP 400 JSON-Action 降级/硬约束防火墙/停联熔断/有界循环/数字孪生/口癖克隆/全场景技能与 Darwin IPC 合约（C01–C10）：[tools/AgentCode506Check/main.swift](tools/AgentCode506Check/main.swift)
  - `v5.0.7` 73 项三脑路由与 Keychain 隔离/原位外科 Diff/真并发 3 专家辩论/预推演缓存/因果胜率自学习/睡眠记忆压缩/目标路线图 DAG/技能锻造/全盘作战雷达合约（U01–U10）：[tools/AgentUltra507Check/main.swift](tools/AgentUltra507Check/main.swift)
  - `v5.0.8–v5.0.13` 87 项本地双射 PII 脱敏还原/9 类全 App `/超级终端`/微指纹防误报反常雷达/共享伏笔认知隔离/改写差分 ≥2 次晋升/三视角盲区/语义 Cursor-Tab Diff+幽灵补全/语音嘴替直转/动态活体 DAG+遇阻 Plan B 插枝/2 轮动态蜂群 + `v5.0.9–v5.0.10` 混合伴侣合约 + `v5.0.13` 73 篇 Master Skill/4D 智能路由/流式口诀/自定义秘籍 20 项合约（S01–S13）：[tools/AgentSovereign508Check/main.swift](tools/AgentSovereign508Check/main.swift)
  - 私有大脑后端、隔离沙盒、Tool Forge、PC 微信混合伴侣与 MCP JSON-RPC 2.0 协议自动化单测（15 项端到端用例）：[server/test_brain_server.py](server/test_brain_server.py)
- 我的真实档案（Self OS）与品味铁律管理页：[App/SelfProfileView.swift](App/SelfProfileView.swift)
- ReAct 9 工具 + 多模态看图超级总参谋：[App/GoutouAgentCommander.swift](App/GoutouAgentCommander.swift) / [App/AgentCommanderView.swift](App/AgentCommanderView.swift)
- 后台无感视觉直读 + 时间戳/系统提示/通话记录保留 AppIntent：[App/Intents/AnalyzeScreenChatIntent.swift](App/Intents/AnalyzeScreenChatIntent.swift)
- 键盘外区域智能裁剪器（自动剔除键盘与输入框避免污染 OCR）：[Shared/ChatScreenCropper.swift](Shared/ChatScreenCropper.swift)
- 本地人物记忆库（含多模态 `image_url` + 400/415/422 纯文本无感降级、记忆 TTL 过期过滤、跨屏差分自动反哺与 System 1 极速脑）：[App/GoutouMemoryVault.swift](App/GoutouMemoryVault.swift)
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

- **进行中：v5.0.21 合并版（8 步合成一个版本，中途不加版本号、不出安装包）**（2027-01-01）：
  - ⚠️ 下面 Run #76 的 v5.0.21 安装包是**半成品，空格会触发两次，不要安装**。等全部做完只出一个包。
  - ✅ 第 1 步手感（`9e0a596`）；✅ 语言模型提前做完（`c22d8f7` / `4f13047` / `42c844e`，词级 2/3 元模型 GTLM v2）。公开考卷 126 句：九键首选 45.2%→**79.4%**、前三 92.1%、每键 p95 1.30ms；26 键首选 69.8%→**85.7%**、前三 94.4%、p95 约 0.5ms。真机内存未测。
  - ✅ 第 2 步军师说真话（`e377e56`、`18d1c26`）。
  - 🔶 第 3 步键盘零点击（`b75ab44`）：长轮询 `GET /v1/live/inbox?since_rev=&wait=秒&passive=1`，新消息自动出候选；认人、让位、在线状态胶囊。后端单测通过，模拟器测试等 CI。
  - 🔶 第 4 步军师统一大脑（电脑端）：看最近 20 条并标出隔了多久；轮到对方时只写“再补一句”；学用户对此人说过的原话（排除军师写的）；改写只在同一人/同关系内学，满 8 条才总结；编造的时间/金额/已做的事在本地拦掉；首条流式先出（`reply_state=generating` 时也可能带 1 条候选）；「问军师」返回完整 `answer`。后端单测 43/43。
  - 模型考卷要用本机 Magpie 的 WorkBuddy 账号，账号掉登录时要在 Magpie → Providers → WorkBuddy 重新登录。隐藏考题不入库。
  - 快速工作流 `lm-bench-swift.yml`（Linux）跑九键检查和打字考卷；提交信息带 `[exam]` 时加跑公开考卷。
- **（半成品，勿安装）v5.0.21「手感止血 + 真实打字评测」（2.1–2.10 全落地）**（2027-01-01，[Run #76](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/53119668008)，构建提交 `24db248`，`build` + `vision-regression` 双 Job 一次全绿）：
  1. **手感止血（2.1–2.9）**：
     - **2.1 滑得动**：新增 `GoutouScrollView`（`touchesShouldCancel(in:) -> true`），接入顶栏候选/智能回复、展开候选网格、符号面板、九键左侧标点与拼音列；
     - **2.2 不乱序**：`FullPinyinKeyboardView` 所有功能键（空格/删除/符号/数字/中英/分词/Shift/回车/地球）按下即触发 `flushActiveKeyForRollover()`，模拟字母未抬起按空格/删除各 200 次错序 0；
     - **2.3 不误发**：新增 `GoutouReturnKeyGuard`，有拼音时回车仅上屏且标题显示「确定」，上屏后 0.4 秒内忽略再次回车；九键「重输」变「换行」同样 0.4 秒保护；普通无拼音回车/发送零延迟不误吞；
     - **2.4 空格**：移除会吞点击的 `UIPanGestureRecognizer`，改用 `GoutouSpacebarButton` + `GoutouSpacebarStateMachine`，抬起且位移 `<18pt` 一律出空格，无拼音时横移 `≥18pt` 或长按进光标模式，有拼音严禁进光标模式；
     - **2.5 26 键上滑符号**：统一至九宫格规则（`dy ≥ 44pt`、明显向上、无拼音），系统 `cancelTracking` 时结算主/副字符不丢字；
     - **2.6 不残留**：键盘收起、切换输入框、宿主清空、点到别处及宿主文本外部变化时，引擎与 `markedText` 同步复位（外部变更仅本地复位，绝不误删用户已有正文）；
     - **2.7 长按删除**：新增 `GoutouDeleteRepeatGuard`，从拼音起手的长按删除到拼音清空即停，松手重按才删正文；
     - **2.8 换聊天就清场**：切换输入框同步清空上一聊天的 AI 候选、连发队列与私密提问态；
     - **2.9 触觉与按键音**：`GoutouHaptics.prepare()` 提前预热；九键/26 键遵循 `UIInputViewAudioFeedback` + `WeTypeSoundPlayer` / `GoutouSoundPack.system` 支持系统按键音；`preferredScreenEdgesDeferringSystemGestures` + 清除窗口边缘手势 `delaysTouchesBegan`。
  2. **真实打字评测与词库重合门禁（2.10）**：
     - 新增 `tools/TypingBench/main.swift`、`eval-open.tsv`（126 句虚构日常口语）与 `check_overlap.py`（检查 `goutou_lexicon_pro.bin`、`goutou_t9_pro.bin`、`pinyin-words.tsv`、`build-lm-assets.py` 写死表整句重合率，>3% 则 CI 失败）；当前重合率 **3/126 (2.38%) ≤ 3.0%**；
     - CI（`swiftc -O`）`t9`/`py` 并行跑准确率、`latT9`/`latPY` 顺序单独跑耗时并写入 `GITHUB_STEP_SUMMARY`，支持 `workflow_dispatch` 通过 `env` 安全传入可选 Base64 评测集；
     - **v5.0.21 真实基线数字（`eval-open.tsv` 126 句，未调引擎）**：
       - **九键 T9**：首选 **57/126 (45.2%)**、前 3 **74/126 (58.7%)**、单字 **81.6% (725/889)**；按句长 `<=4`: 2/4 (50.0%)、`5-7`: 36/73 (49.3%)、`>=8`: 19/49 (38.8%)；每键耗时（688 键）**p50 7.07 ms / p95 29.85 ms / max 118.41 ms**（`>=15keys`: p50 15.99 ms / p95 43.31 ms）；
       - **26 键 PY**：首选 **88/126 (69.8%)**、前 3 **102/126 (81.0%)**、单字 **91.6% (814/889)**；按句长 `<=4`: 2/4 (50.0%)、`5-7`: 54/73 (74.0%)、`>=8`: 32/49 (65.3%)；每键耗时（688 键）**p50 3.50 ms / p95 17.15 ms / max 35.26 ms**（`>=15keys`: p50 7.33 ms / p95 23.89 ms）；
     - `tools/NineKeyCheck/main.swift` 原 16 条金标保留作回归并修正注释说明整句在词库中、不代表真实准确率。
  3. **测试与产物验收**：
     - Swift 括号配平 144/144 0 错；后端单测 **28/28**；`NineKeyCheck` **530/530**；UIKit 模拟器测试 **59/59** 全绿（含新增 9 项 v5.0.21 回归测试，`TypingStabilityTests` 18/18）；`vision-regression` 全绿；
     - 桌面未签名 IPA `GoutouInput-v5.0.21-unsigned.ipa`（112,368,732 bytes，SHA-256 `B17C00D6A55D5A11A89D16327D9E3636F92ABFD9FC0F97750BFAD835BB6CBEF6`，CRC `None`，`PlugIns == ['GoutouKeyboard.appex']`，双端 `5.0.21 (1)`）；桌面已签名 IPA `GoutouInput-v5.0.21-signed.ipa`（112,667,253 bytes，SHA-256 `BED37854A2D64AF66C90750E847AD7DF0DC0B0D8E229D4BCDEAFEF5AC347032A`，CRC `None`，XML+DER 双签校验通过，未自动安装，由用户决定是否装机）。
- **最新后端版本 v5.0.20「电脑端说真话」（仅改 `server/` + 版本号，手机端无代码改动，沿用 v5.0.19 安装包）**（2027-01-01）：
  1. **窗口过滤与版面校验（1.1）**：`server/wechat_companion.py` `FindWeChatWindows` 新增纯函数 `IsWeChatMainWindowCandidate`，仅接受标题为 `微信/WeChat/Weixin`（及旧版 `WeChatMainWndForPC`）、类名不含 `ToolSaveBits`、非铺满显示器无边框窗口的主窗口；新增 OCR 版面校验（左栏至少 2 行带时间标记的会话，否则整帧丢弃并记 `not_chat_view`）；丢弃日志仅记录类名、尺寸与原因，绝不记标题和正文。
  2. **全像素帧哈希与按句柄提交（1.2）**：C# `ComputeFrameHash` 改用 `LockBits(Format24bppRgb)` + `SHA-256` 覆盖「会话列表」「聊天区」两块全部像素并严格排除输入框区域；Python 侧按 `hwnd` 分别维护哈希，仅在 `ingest` 成功后提交，失败自动重试。
  3. **消息合并与左栏预览重写（1.3）**：`server/live_inbox.py` `merge_incremental_messages` 改用归一化 + 序列模糊对齐（相似度 ≥ 0.85，保留更长/更完整文本），拦截历史回翻误追加，保留真实连发重复消息；左栏截断/前缀预览只更新未读和预览，绝不重复追加。
  4. **联系人分类与自动生成收紧（1.4）**：去 `(人数)` 前识别 `person / group / service / unknown`，清理尾部省略号/时间并支持截断名唯一前缀归并（有歧义不并）；自动生成候选仅对 `person` 且满足「有档案 或 用户点选过（持久化）」开放，手动 `set_focus` 允许生成。
  5. **焦点规则与候选有效期（1.5–1.6）**：严格按「用户点选锁定 > 已关注人新消息 > 电脑打开聊天」切焦，锁定期间不切人；候选仅在指纹与当前消息一致时返回，生成期消息变化则丢弃并重排一次；接口向后兼容新增 `reply_state`（`ready / generating / no_llm / error / not_needed`）、`reply_error` 与 `kind`。
  6. **真实实发统计与 30 天保留（1.7–1.8）**：PC 观察到的 `.me` 气泡仅用于核验手机端已上报的采用候选，手打与历史消息不再写入 `sent_feedback`；`verified_sent_count` 仅统计采用过候选且核验到的记录；`BrainStore` 启动/压缩/定时自动清理 30 天前 `chat_messages`。
  7. **单测与本机上线**：后端单测扩展至 **27/27** 全绿（含 `repro_inbox` A/B/C/D 正式单测、真实 Windows C# 窗口过滤与 3×400=1200 例帧哈希 0 漏检、合成代码/网页图 RapidOCR 拦截）；Swift 括号配平 143/143 0 错误；本机 `GoutouBrainServer` 已备份旧库、清理脏表并重启上线（`/v1/health` 返回 `5.0.20`）。
  8. **验收补丁（免打扰群误判为个人）**：免打扰会话预览带 `[N条]` 前缀，原实现见 `[` 即跳过群判断；现先剥离计数并计入未读，发言人昵称允许空格/括号；有档案的人只在**名字本身**像群时才判为群。后端单测 **28/28**。
- **最新已产出 iOS 成品 v5.0.19（系统级重建与减法 4 阶段合集：PC 常驻 RapidOCR 引擎 + 236pt/252pt 零闪烁 5 槽键盘 + 选词删改实发闭环 + 同高 2×4 极简军师菜单 + 主 App 极简 3 Tab 与折叠归档）**（2027-01-01，[Run #73](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/53026152082)，构建提交 `e912116`（含 `59c04be` / `88fdeab` / `6785c51` / `b77de78` / `c400b70` / `fd01e01`），`build` + `vision-regression` 双 Job 全绿）：
  - 桌面未签名产物 `GoutouInput-v5.0.19-unsigned.ipa`（112,357,034 bytes，107.15 MiB，SHA-256 `A22A4014B99A56D9C805A108AAD0B0332B1670049F4B22B07D6988D17230671C`，CRC `None` 无损，`PlugIns == ['GoutouKeyboard.appex']`，主 App 与键盘扩展均为 `5.0.19 (1)`，已注册 `CFBundleURLSchemes: ['goutouinput']`，含 54 个 `.wav` 机械音效、4 个 Pro 词库与语言模型二进制 `goutou_bigram_pro.bin` / `goutou_lexicon_pro.bin` / `goutou_lm_pro.bin` / `goutou_t9_pro.bin`，`AppSkillKB=73(combat=30)`，`ExtSkillKB=73(combat=30)`）；本地已完成 1 年期满血双描述文件签名产出 `GoutouInput-v5.0.19-signed.ipa`（112,653,754 bytes，107.43 MiB，SHA-256 `F52CD2999EE0761E6D77CE062E808F7F560EA67A0D39861DF512D26CE0409B21`，CRC `None`，`PlugIns == ['GoutouKeyboard.appex']`，XML+DER 权限与双签校验通过；待插回 USB 数据线执行 3 秒直装）。
  - 全量 CI 验证全绿通关：Swift 括号配平（143 文件 0 错）、18 套纯 Foundation 合约测试（含 `NineKeyCheck` 18/18 黄金整句 + 25 组 Fuzz，智能体总计 **522/522**）、**21/21** 项 Python 私有大脑与常驻反馈单测、`vision-regression`、**50/50** 项 UIKit 模拟器全量测试（含 `TypingStabilityTests` **9/9**，新增 `v5.0.17` 236pt 零闪烁/实发闭环与 `v5.0.18` 同高 2×4 军师菜单回归）及 Release arm64 IPA 打包全绿通过。
  1. **Phase 0–1（`v5.0.15`–`v5.0.16`，[Run #69](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/53011359821)）— 输入手感与 PC 常驻 RapidOCR 引擎**：
     - 止血九宫格拼写态上滑出数字误触、提亮深色候选对比度、默认关闭停顿 AI 耳语并接入 `GTD9`/`GTLM` 统计语言模型整句解码；
     - PC 后端新增 `server/reply_engine.py`（73 篇 Skill 路由 + 单次 Fast 1.5s 3 候选预生成 + 亲密度/阶段/止损/顺嘴问题 + 硬约束防火墙 + 联系人纠偏 + `sent_feedback` 改写闭环自动晋升 `style_rules`）；
     - 新增 `POST /v1/config/llm`、`POST /v1/live/regenerate`、`POST /v1/live/ask`、`POST /v1/live/sent-feedback` 与规范 SQLite 表（`chat_messages` / `sent_feedback` / `style_rules` / `contact_aliases`）；
     - PC 微信伴侣接入分区高清 `rapidocr-onnxruntime`（无 pip 环境自动回退 WinRT OCR）+ 像素帧哈希 0% CPU 空闲跳过 + 托盘自动唤醒（本机守护进程已热更新至 `v5.0.16` RapidOCR 常驻运行）。
  2. **Phase 2（`v5.0.17`）— 键盘降高 + 零闪烁 + 5 槽工具栏 + 实发改写闭环**：
     - 键盘总高默认压至 **`236pt`**（`38pt` 顶栏 + `198pt` 键区），设置内提供 **`紧凑 236pt` / `标准 252pt`** 两档切换；
     - 顶栏与九宫格左侧拼音列全部按钮切换 `.custom` + `CATransaction` 禁用隐式动画 + 脏检查去重，彻底消灭打字候选与拼音闪烁；
     - 顶栏精简为 5 槽（`[🐶] [📡 对象·亲密度 / 离线⚡识屏] [😊] [📋] [⌄]`）并新增 38pt 内联 1 点切人条，支持选词后自由增删修改并捕获键盘发送与微信原生绿色发送回传 `/v1/live/sent-feedback`。
  3. **Phase 3（`v5.0.18`）— 键盘军师大减法（`236pt` 同高 2×4 极简菜单）**：
     - 点左上角 `🐶` 原地展开 `236pt` 同高零跳动 2×4 军师菜单（`切对象 / 换语气 / 问军师 / 局势 / 布局轮切 / 识屏兜底 / 换皮肤 / 更多`）及 3 个同高子页（4 档直白语气、只读局势与 1 点顺嘴了解问题、布局与高级入口）；
     - 连接 PC 后端时「换语气 / 润色 / 问军师」全程托管给 PC 后端，3 条候选直出 38pt 顶栏不再弹出 332pt 大屏。
  4. **Phase 4（`v5.0.19`）— 主 App 极简 3 Tab 重建（旧页保留折叠归档）**：
     - Tab 1 `状态`：去营销大卡，重建为「三灯就绪卡（键盘权限 / AI 模型 / PC 微信伴侣，打开即自动探测并在需要时一键下发 LLM 至电脑）+ PC 实聊动态预览 + 手感测试框」；
     - Tab 2 `对象`：叠加 `📡 实聊` 在线标识、PC 正在聊联系人一键建档条与右上角截图导入；
     - Tab 3 `设置`：明确划分「⌨️ 直接控制键盘」「🧠 控制 AI 与电脑大脑」「📱 无 PC 备选、权限与数据」与默认折叠的「📦 旧版工具与实验室归档（保留）」，0 重复入口且完整保留旧页面代码。
- **历史版本**：
  - **`v5.0.14`**（2026-12-31，[Run #67](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52994309079)，构建提交 `eb1335d`，`105.84 MiB` / `110,981,678` bytes，未签名 SHA-256 `170B75C72778E9BC827E8E21A996DCB6D55EFFB6894541064A930EA83C72BB63`，已签名 SHA-256 `A51E0184A4175C5F2C64ABB3D91996D8590295C8ADDD5267AC5C42A4AAAE1B08`）：根治真实描述文件 `com.apple.token` 劫持共享 Keychain 导致键盘拉取 `📡 实聊` 401、工作台自动同步与一键刷新实聊条 + PC 微信 4.2 WinRT OCR 2× 高清放大识别（522/522 合约 + 15/15 后端单测 + 47/47 UIKit 测试全绿）。
  - **`v5.0.13`**（2026-12-31，[Run #66](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52982661784)，构建提交 `4f978bf`（含核心提交 `78a644f`、`88a6c14`），`105.84 MiB` / `110,978,865` bytes，未签名 SHA-256 `4FCB2DB41CD631BC257B7A47BAFF408A8980C17E59A9EAE2E3AC9F948D358982`，已签名 SHA-256 `7C25D2DD8DF1C7795B2A00B8BBCEFEAE0560CECC1647DBC3331A577806696824`）：73 篇全网深度严选高手实战 Skill 典籍（新增 30 篇 🔥高手实战 + 43 篇原版典籍）、4D 智能微信号路由与去 AI 味门禁、0.3s SSE 流式口诀注入及主 App「我的专属秘籍」导入与 Darwin IPC 毫秒同步（521/521 合约 + 15/15 后端单测 + 47/47 UIKit 测试全绿；已合并包含于 `v5.0.14` 成品包中）。
  - **`v5.0.12`**（2026-12-31，[Run #63](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52956051825)，构建提交 `cc6a5aa`（含核心提交 `f4d9399`），`105.74 MiB` / `110,879,058` bytes，未签名 SHA-256 `9EE493A658DC3F6258D8822CBBC9412F16EBEF94D095EADFF53DCC286444E7CD`，已签名 SHA-256 `55356EDC9BA1D7D197CA659E653FBD96DAD639EF5AD71C228587ECCF4A2DDCDC`）：普通文字输入准确度、顶栏/空格统一修订绑定快照、精确跨度扣位与快捷短语优先级重构 + `UITextDocumentProxy.documentIdentifier` 空值安全防崩 + 快速输入期间防外部异步回传打断（501/501 合约 + 15/15 后端单测 + 47/47 UIKit 测试含 6/6 `TypingStabilityTests` 全绿；已合并包含于 `v5.0.13` 成品包中）。
  - **`v5.0.11`**（2026-12-31，[Run #61](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52942565988)，构建提交 `1c08f65`，`build` + `vision-regression` 双 Job 全绿）：修复主 App「模型接口」页 `List` 内 `DisclosureGroup` 点击穿透劫持（将私有大脑拆分为独立 `Section`、新增可见密码框/小眼睛开关与测试连通前自动保存，并将进阶折叠行拍平；已合并包含于 `v5.0.12` 成品包中）。
  - **`v5.0.10`**（2026-12-31，[Run #60](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52928371954)，构建提交 `8ca4f21`，`105.66 MiB` / `110,787,416` bytes，未签名 SHA-256 `B72F091A4BAED70D541CD2DFAE0A2BE1C77CEB53AE05901E8CFF6CF96F8F9A97`，已签名 SHA-256 `9017B3AEC5C639856D3F05C80ADF12ACEC4CB26D76BC4A2C0781D4B3598FCB1B`）：PC 微信零截屏混合无感伴侣（UIA + Windows 原生 WinRT OCR 内存 `PrintWindow` 自动降级适配微信 4.2+ + 桌面 1 按需静默唤醒/自动收回）+ 多联系人 3 信号自动追焦实时收件箱 + 樱花内网穿透 HTTPS 安全直连 + 键盘 0.05s `📡 实聊` 快切胶囊（501/501 合约 + 13/13 后端单测 + 41/41 UIKit 测试全绿）。
  - **`v5.0.9`**（2026-12-31，[Run #59](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52899143095)，构建提交 `d12a126`，`105.63 MiB` / `110,764,091` bytes，未签名 SHA-256 `BB29ED553ED6794070799BA68084B259D2D93A43EBEB8FB52A23CCBA8DF8E2E5`，已签名 SHA-256 `534E80A6BB25B4376F4F5895BEACF40FEC35028D04876ADBE5988E1C1A1D8B63`）：六大维度全栈深度打磨合集版（全链路出网脱敏还原 + 消除 5Hz 磁盘风暴 + 键盘按人缓存与 0 记忆 `/` 斜杠终端 + 主 App 极简引导与语音嘴替直推回流 + PC 私有大脑 AST/SSRF/Token 安全加固，497/497 合约 + 12/12 后端单测 + 41/41 UIKit 测试全绿）。
  - **`v5.0.8`**（2026-12-31，[Run #52](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52809186509)，构建提交 `9c705fb`，`105.54 MiB` / `110,667,731` bytes，IPA SHA-256 `7C8231C09984173D7FB91718F8612E374C5CABDEEEEA6594A9EC5F833B4E89FD`）：Goutou Sovereign Agent OS 第一弹满载版（隔离 Python 沙盒+AST安全门禁+SVG出图 + 自主写代码造工具 Tool Forge 热注册 MCP + 2 轮工具武装动态多智能体蜂群 + 44pt 顶栏语义 Cursor-Tab 外科 Diff 与共享旧梗幽灵补全 + 本地双射 PII 脱敏还原网关 + 真正的深度做梦与防误报微指纹雷达 + 动态活体目标 DAG + 主 App 原生语音嘴替提词室，488/488 合约 + 11/11 后端单测 + 41/41 UIKit 测试全绿）。
  - **`v5.0.7`**（2026-12-30，[Run #49](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52770507445)，构建提交 `d30e841`，`105.34 MiB` / `110,457,938` bytes，IPA SHA-256 `5AE2EDE44B68B5F9B9BF6FA28674872E58739AC22A8750C5D345B2B095F2CAA0`）：Goutou OS Ultra 端云一体全自主智能体键盘（44pt 原位外科 Diff + `async let` 并发 3 专家 + 0.12s 预推演缓存 + 因果胜率/睡眠压缩/目标 DAG/技能锻造/全盘雷达 + 零依赖 MCP 私有大脑后端与 PC Web IDE，434/434 合约 + 6/6 后端单测 + 39/39 UIKit 测试全绿）。
  - **`v5.0.6`**（2026-12-30，[Run #44](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52751727288)，构建提交 `10fb45c`，`105.15 MiB` / `110,253,953` bytes，IPA SHA-256 `C6B7891C8680BBE7C7438EDD29883842DFB331D6B390F0DB234BF81630794E7B`）：Goutou Code 自主智能体键盘 OS（App Group 共享文件系统大脑 + `<5ms` Darwin IPC + 原生多轮 OpenAI `tool_calls` 10 工具循环 + 1:1 数字孪生/去 AI 味双子智能体 + 主 App 大脑 IDE 与 Time-Sensitive 闭环提醒，`AgentCode506Check` 68/68 + 37/37 UIKit 测试全绿）。
  - **`v5.0.5`**（2026-12-30，[Run #42](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52726081028)，构建提交 `985807b`，`104.90 MiB` / `109,995,819` bytes，IPA SHA-256 `09723BA094BE759EC504F28E124E02A8BDE0B8110CF77E23FE2FF2885369B6BD`）：动态描述文件 App Group/共享 Keychain 零硬编码直连 + 2-Hop 自愈 ReAct + 泛化动态硬约束全 5 出口守卫 + 10.4 万词语义共享经历闭环 + 32 组回溯改字与 System 0 上下文提权（`AgentFull505Check` 79/79 + 35/35 UIKit 测试全绿，已在个人自测真机验证双显式证书安装与 App Group/共享 Keychain/高内存限额挂载成功）。
  - **`v5.0.4`**（2026-12-30，[Run #39](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52665157106)，构建提交 `28c049d`，`104.74 MiB` / `109,823,693` bytes，IPA SHA-256 `D66BE81C1B92011DEF81CB3C26B023376E31145E429C206A17A7BB3598AEECFC`）：键盘原生多步 ReAct 自主智能体 + 第三条路约束求解 + 军师自省纠偏 + 硬约束发前门禁 + 合并 `v5.0.3` 全部私密跟进会话与安全独立配置（`AgentReAct504Check` 54/54 + 33/33 UIKit 模拟器测试全绿）。
  - **`v5.0.2`**（2026-12-30，[Run #35](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52584563207)，构建提交 `1f87be9`，`104.49 MiB` / `109,560,781` bytes，IPA SHA-256 `C8B7E182EC2A4E4F707C76865027738EE497FD3273B31D0FBEDDCF034214C832`）：11 里程碑全合一自主键盘 Agent OS + 零机密安全桥接重构（`AgentOS502Check` 91/91 + 23/23 UIKit 测试全绿，含零密钥白名单 `GTB1:` 胶囊、Keychain 密钥迁移、`GoutouFactLedger` DAG 因果撤销、B1–B4 防污染核心、字节安全 SSE 流式候选、System 0 `<5ms` 本地回看纠错与 44pt 单槽仲裁器）。
  - **`v5.0.1`**（2026-12-29，[Run #32](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52508438968)，构建提交 `0bb6e18`，`104.03 MiB` / `109,087,588` bytes，IPA SHA-256 `FD017E74A76FD451DC0D052742F1B157317D14B04AAC841C5B037F18F9245735`）：系统级打字输入引擎与手感重构——原生 `setMarkedText` 框内实时拼音预览、`260pt`（44+216）黄金人体工学零跳动、根治高频单字毒化整句的习惯词频分层记账 + `GoutouPinyinTable` 后台异步预热、26 键 2~5 字简拼/混合拼/`<0.35ms` 物理邻键纠错/Viterbi 模糊音/英汉混输、九宫格 `ProSpanCache` 10× 提速与上滑 `2–9` 输数字、双键盘 `hitTest` 零死区 + 顶排气泡零裁切 + 3 段加速连删、120 字展开候选网格（「全部/只看单字」快筛）与 6 套机械键盘 `.wav` 音效。
  - **`v5.0.0`**（2026-12-29，[Run #30](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52499045822)，构建提交 `7e9fddf`，`104.01 MiB` / `109,063,256` bytes，IPA SHA-256 `1D3506A2D351A0FC76AC5749DAC38B48D657D8C9FFD259B94068F91C00CD85B7`）：用户授权全面重构狗头 AI Agent 键盘 OS 5.0——视觉直读照片/表情包 + 完整时间戳/撤回/通话感知、键盘零延迟活体副驾驶耳语条/想法变原话/半句续写/待发胶囊、键盘内「私密问军师」独立输入态与 4 标签工作台（`⚡出句/🧠问军师/✍️润色/🎯局势`）、1 秒调教飞轮（`GoutouTasteMemory`）+ 单句两步自博弈 `⚔️预演`、跨屏自动差分真因果闭环 + 跨天剧情时间线 + Self OS + 2 秒现实联网。
  - **`v4.0.16`**（2026-12-28，[Run #28](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52294230015)，构建提交 `f4b7eac`，`103.84 MiB` / `108,879,165` bytes，SHA-256 `76F1F934C8506EB5F852A0D614E35A7F2A82015DF1ED9B6793E28C5391E844D5`）：2~3 秒极速双通道识屏 + 1440px 实时 OCR + 0.2s 键盘监听、跨厂商 5 档思考强度调节与 HTTP 400 自动降级重试、操作按钮静音/识屏双合一向导。
  - **`v4.0.15`**（2026-12-28，[Run #27](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52289979749)，构建提交 `fe4e7ed`，`103.80 MiB` / `108,841,956` bytes，SHA-256 `6653D4E6A82BC63F9A53A9BAD790563BE299970508B07164FB990E11D30A709E`）：真·ReAct 8 工具自主总参谋（`GoutouAgentCommander` / `AgentCommanderView`）、跨全盘联系人主动巡检 + 定时战术任务与 iOS 本地提醒、键盘「润色」页双核对抗压测（模拟她看到这句怎么回）、微信输入框 `//自由指令` 直连与三角色内部审稿协议。
  - **`v4.0.14`**（2026-12-28，[Run #26](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52278541396)，构建提交 `6ae027e`，`103.62 MiB` / `108,650,350` bytes，SHA-256 `02EA8EBADEB628A7D8AF2290F22689042F9D6FFB52228584D09DEC33419BAB3E`）：全量 LLM 狗头军师自主恋爱智能体大脑（节奏控场/潜台词 X 光/双路径沙盘/三步牵引/朋友圈狙击/邀约 Plan B/跨回合自学）、最新消息绝对锚定 + 实时原声镜像 + 识屏完自动弹出 332pt 多行 6 回复页、九宫格 `.touchDown` 零延迟多段锁音 + 30 万 Pro 词库接入 Viterbi 网格。
  - **`v4.0.13`**（2026-12-28，[Run #25](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52257818307)，构建提交 `77d2707`，`103.50 MiB` / `108,528,525` bytes，SHA-256 `E76CF8D19E71E8233DEF5789C221DD04B71474F1F884741EFADD49B120276833`）：非重叠单调对数概率联合 Viterbi Lattice 整句解码、候选栏首位去背景填充、按钮池复用 + `weTypeState` 缓存 + 零分配 Pro 二分 + 后台批量频次落盘；同步产出 8 页图文实战说明书 PDF `狗头军师-v4.0.13-全功能实战使用说明书.pdf`。
  - **`v4.0.12`**（2026-12-28，[Run #24](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52250509670)，构建提交 `93b7c58`，`103.49 MiB` / `108,512,529` bytes，SHA-256 `ED1A19639F5D86545FEE01060B450136036753CF57197B49CC54EE3CF6EE6F5F`）：九宫格 53 组单音节抢词治理 + 163 组高频单字置顶、顶栏三态恒定 `38pt` 零跳动、军师工作台重塑、`Set<Unicode.Scalar>` 彻底根治「某人 A」幽灵档案、亲密度指纹防抖锁与完整「行程跟进」卡片。
  - **`v4.0.11`**（2026-12-28，[Run #21](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52237695696)，构建提交 `ac877ff`，`103.43 MiB` / `108,454,035` bytes，SHA-256 `063C979A08F6029C820B49FE39386F069FFCC5F21CDD4CBCA5410856A1496C4C`）：工作台聚焦两条首选回复与按需展开、按联系人 0° 起算亲密度并移除全局分数与滑块、九宫格自适应列宽。
  - **`v4.0.10`（Run `#20` 一次全绿通过，`GoutouInput-v4.0.10-unsigned.ipa`，`103.42 MB` / `108,442,704` bytes，SHA-256 `53C83C95CE16D733833DBAEC636A5DE1A64F6C94B085A92ADE996878E8843E9B`，主 App 与键盘均验证为 `4.0.10 build 1`，已下载至桌面验证完毕）**：打通 iOS 26 后台无感识屏「最后一公里」回传键盘！
    1. **彻底穿透 iOS 18/26 后台禁止 App 写剪贴板 (`PBErrorDomain Code=10`) 限制**：`AnalyzeScreenChatIntent` 升级为 `ReturnsValue<String>` 直接输出精简 `GTB1:<base64>` 桥接载荷；配合快捷指令末尾第 5 步系统内置 **`拷贝至剪贴板`**（系统级权限 100% 写入成功），键盘 `GoutouSmartBridgeWatcher` 0.1 秒自动解码，瞬间在顶栏弹出该联系人的 6 条回复 + 实时亲密度徽章 + 恋爱战略面板，且自动屏蔽 `GTB1:` 不污染剪贴板历史；
    2. **点键盘 `⚡` 跳转后平滑收起键盘**：在原生 SwiftUI `Link` 上挂载 `.simultaneousGesture` 延时 0.35s 调用 `dismissKeyboard()`，兼顾 100% 跳转成功与自动收起露出全屏聊天气泡；
    3. **提升 `GoutouMemoryVault` `max_tokens` 至 `4096`**，确保 6 条回复 + 新记忆 + 完整 `playbook` 恋爱推进战略永不截断。
  - **`v4.0.9`（Run `#19` 全绿，`GoutouInput-v4.0.9-unsigned.ipa`，`103.41 MB`，SHA-256 `DE06CEE012B01028A00B73BA99B062D6E621E57A91190F80D55CD7EB74AFA11C`）**：真机实测原生 SwiftUI `Link` 成功拉起「狗头识屏」+ 切回微信截屏 + 15 秒完成后台分析零闪退！
    1. **iOS 18/26 键盘 `⚡` 改用系统原生 SwiftUI `Link(destination: shortcuts://...)`**（[Keyboard/SwiftUILinkHostView.swift](Keyboard/SwiftUILinkHostView.swift)）：彻底绕过 iOS 18+ 封禁 UIKit responder-chain `openURL` 的限制，顶栏 `⚡` 与战略面板 `⚡ 一键无感识屏` 均以原生 SwiftUI `Link` 承载点击直连「狗头识屏」；
    2. **修复无关剪贴板文字劫持聊天上下文**：`latestAvailableContextText()` 优先采用真实识屏聊天记录 `recognizedChat.active`，不再被旧剪贴板覆盖，且两端一次性自动迁移 `shortcutScanEnabled = true`；
    3. **清洗 AI 旁白元评论 & 美化顶栏 `||` 显示**：新增 `sanitizeSmartReplies` 剔除「这三句里我最爱最后一句…」等模型自评脏句；顶栏隐藏原始 `||` 改用 ` · ` 呈现同时保留拆条连发能力；
    4. **修复战略面板 5 标签轻微裁切**：改为紧凑 `💘战略 / ⚡下句 / 🛡️体检 / 📖锦囊 / 👤档案` + `✕` 关闭按钮并自动缩放适配。
  - **`v4.0.8`（Run `#18` 全绿，`GoutouInput-v4.0.8-unsigned.ipa`，`103.40 MB`，SHA-256 `20B81F80B94F7EC6B1EE7FBCF40C33B231BB7D1FE80E498C399ADA86748115E0`）**：已下载至桌面验证完毕！集成打字习惯字词置顶 + 顶级恋爱全周期 6 阶段推进 OS + 12 维女生情报探测 + 及时止损判决。
    1. **打字习惯高频字词自学习置顶 (`Shared/GoutouUserFrequencyStore.swift`)**：实时学习用户在九宫格/26 键下最常打、最常选的字词与个人上下文 Bigram，自动把高频/常用字词稳定置顶到候选栏第 1、第 2 位；
    2. **顶级恋爱高手「全周期 6 阶段关系推进框架 + 女生 12 维深度情报 + 及时止损判决」引擎 (`Shared/GoutouLovePlaybookEngine.swift`)**：
       - AI 结合微信资料、长期记忆与聊天记录实时推算客观亲密度（`0°–100°`）与所处阶段（`S1 破冰 → S2 熟悉 → S3 吸引 → S4 暧昧 → S5 锁定 → S6 确认关系`）；
       - 主动侦测 AI 最想了解女生的详细情报盲区（作息/口味/约会偏好/雷区/感情观/情绪缺口等）并生成「绝不查户口的顺嘴自然套话」，点一下直接上屏；
       - 实时评估确认关系窗口，同时一旦检测到敷衍冷暴力/养鱼画饼/严重单向内耗，立即亮出「及时止损红/橙/黄牌」+ 铁证依据 + 体面撤退句；
    3. **键盘实时呈现**：键盘顶栏左侧新增紧凑实时 AI 亲密度微胶囊（如 `🔥68° 暧昧` / `🛑止损 22°`），点一下直达键盘内新增的第 1 标签页 **`💘 战略`（恋爱高手关系总控台）**，支持键盘内一键调大模型实时重算！
  - **`v4.0.7`（Run `#17`）**：ARM64e PAC 安全 `⚡` 识屏 + 九宫格/26 键 Viterbi DP 长句多字连打 + Tone DNA 无限随机大模型出题 + 全功能大模型优先思考。
  - **`v4.0.6`（Run `#16` 全绿，`GoutouInput-v4.0.6-unsigned.ipa`，`103.22 MB`）** 与 **`v4.0.5`（Run `#15` 全绿，`GoutouInput-v4.0.5-unsigned.ipa`，`103.22 MB`）**。
  - **历史图文使用说明书 PDF**：`狗头军师-v4.0.5-使用说明书.pdf`（9 页）。
- **协议与隐私保护（2026-12-28 完成）**：
  - 仓库 `s601168954/goutou-keyboard-ios-v31` 已配备中英双语严格 [`LICENSE`](LICENSE)（Source-Available / All Rights Reserved，严禁二开、修改、重新分发与商用）并在 [`README.md`](README.md) 顶部与 [`THIRD-PARTY.md`](THIRD-PARTY.md) 补全版权声明；
  - 已彻底清理 `repo/` 与提交历史中的个人设备 UDID / Apple ID 邮箱信息（仅本地外层 `AGENTS.md` 保存，不入 Git）。
- **下一步待办**：
  1. 手机插回电脑数据线后，一条命令直装已满血双签的 `GoutouInput-v5.0.19-signed.ipa`：
     - 装完后先打开一次主 App「状态」页：页面会自动探测 PC 私有大脑并把手机已配好的 LLM 接口静默同步给 PC 后端（`POST /v1/config/llm`），三盏灯全绿即正式开启常驻游戏模式；
     - 实测微信收消息 → 狗头键盘 38pt 顶栏零点击浮出 3 条预生成候选 → 点选任意一条自由删改发送 → 核验电脑后端记入 `sent_feedback` / `style_rules`；
     - 实测 236pt 紧凑高度（及设置内 252pt 标准档切换）、连续打字零闪烁与左上角 `🐶` 同高 2×4 极简军师菜单。
  2. 后续如用户确认旧版折叠归档内功能不再需要，再按 `+0.0.1` 做物理删减减包体（当前严格按用户要求保留折叠归档，零删除旧页面）。
