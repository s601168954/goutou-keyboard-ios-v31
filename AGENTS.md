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
- 顶栏（恒定 `44pt` 零跳动，含空闲/拼字/智能回复/活体副驾驶耳语 `.whisper`/私密问军师输入 `.privateAgentInput` 五态；整机键盘恒定 `260pt` = `44pt` 顶栏 + `216pt` 按键区）：[Keyboard/WeTypeTopBarView.swift](Keyboard/WeTypeTopBarView.swift)
  - 最左 `🐶` 中控 + 实时亲密度微胶囊，中间 `⚡` 识屏/下句、`✨` 润色/体检、`📖` 直达 `🧠问军师`、`😊` 表情，最右 `⌄` 收起键盘
- 拼音词库与全拼/九宫格引擎（线程安全异步预热、2~5 字简拼、`woxni` 混合拼、`niihao`/`woxiqng`/`shwnme` `<0.35ms` 物理邻键纠错、Viterbi 内建模糊音、`ProSpanCache` 10× 提速、英汉混输）：[Keyboard/GoutouPinyinTable.swift](Keyboard/GoutouPinyinTable.swift)、[Keyboard/NineKeyInputEngine.swift](Keyboard/NineKeyInputEngine.swift)、[Keyboard/FullPinyinInputEngine.swift](Keyboard/FullPinyinInputEngine.swift)
- 习惯词频自学习（严格按消费音节记账 + 字长分层隔离，高频单字绝不抢占长词/整句）：[Shared/GoutouUserFrequencyStore.swift](Shared/GoutouUserFrequencyStore.swift)
- 九宫格主键盘（零死区 `hitTest` 吸附 + `.touchDown` 0ms 出字 + 上滑 `2–9` 输数字 + 3 段加速连删）：[Keyboard/NineKeyKeyboardView.swift](Keyboard/NineKeyKeyboardView.swift)
- 26 键全拼与英文（零死区 `hitTest` + 顶排 `q-p` 气泡零裁切 + Shift 原位零重建 + 3 段加速连删）：[Keyboard/FullPinyinKeyboardView.swift](Keyboard/FullPinyinKeyboardView.swift)
- 机械键盘低延迟音效播放器（`AudioToolbox` `<1.5ms` 直驱 6 套 `.wav` 音效包）：[Keyboard/WeTypeSoundPlayer.swift](Keyboard/WeTypeSoundPlayer.swift)
- 键盘原生 AI Agent 4 标签工作台（`⚡出句` / `🧠问军师` / `✍️润色` / `🎯局势`）：[Keyboard/GoutouDeluxeHubView.swift](Keyboard/GoutouDeluxeHubView.swift)
- 抽屉面板集合（120 字展开候选网格 +「全部/只看单字」快筛 / 符号 / 数字 / 剪贴板 / 2×4 中控）：[Keyboard/WeTypeOverlaysView.swift](Keyboard/WeTypeOverlaysView.swift)
- 主控制器（原生 `setMarkedText` 框内拼写实时上屏、全输入路由 `emitTypedText`/`emitTypedBackspace`、英文自动首字母大写+双击空格变句号、活体副驾驶耳语、1 秒调教飞轮、两步自博弈预演、半句续写、想法变原话、键盘内私密对话+联网）：[Keyboard/KeyboardViewController.swift](Keyboard/KeyboardViewController.swift)
- AI 网络客户端（独立 ephemeral `URLSession` + 宽容 JSON 解析 + 跨厂商思考强度）：[Keyboard/GoutouAIClient.swift](Keyboard/GoutouAIClient.swift)
- ATS 权限：[Keyboard/Info.plist](Keyboard/Info.plist) 与 [App/Info.plist](App/Info.plist) 均已开启 `NSAllowsArbitraryLoads = true`

### 3.3 主 App、Agent OS 5.0 运行时与无感识屏（`App/` & `Shared/`）
- 极简三标签主界面（`🧠军师` / `👥关系` / `🪪我的`）：[App/ContentView.swift](App/ContentView.swift)
- 狗头 AI Agent OS 5.0 纯 Foundation 核心运行时（`GoutouSelfProfile` / `GoutouTasteMemory` / `GoutouRollingStoryline` / `GoutouTurnDiffEngine` / `GoutouLiveCopilotGuard` / `GoutouPendingDraftCapsule` / `GoutouTwoStepPreview` / `GoutouAgentWebTools`）：[Shared/GoutouAgentOS.swift](Shared/GoutouAgentOS.swift)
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

- **最新已产出成品 v5.0.1（系统级打字输入引擎与手感彻底重构）**（2026-12-29，[Run #32](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52508438968)，构建提交 `0bb6e18`）：
  - 桌面 `GoutouInput-v5.0.1-unsigned.ipa`（109,087,588 bytes，104.03 MiB）。已核对 GitHub Artifact SHA-256（`9c58e22d750977087a263b8d91e63c6a9e3ea719a20ec8501c468a87120f51e4`）、IPA CRC（无损）、主 App 与唯一键盘扩展 `GoutouKeyboard.appex` 均为 `5.0.1 (1)`（含 54 个内置 `.wav` 机械音效资源），以及默认可继承 NTFS 权限（`AreAccessRulesProtected: False`，Sideloadly/SideStore 可直接读取）。IPA SHA-256 为 `FD017E74A76FD451DC0D052742F1B157317D14B04AAC841C5B037F18F9245735`。
  - 全量验证通过：Swift 括号配平（116 文件 0 错）、Vision OCR 合成回归、15 项 Foundation 基础逻辑/合约测试、Xcode 模拟器全量编译、22 项 UIKit 全量测试（含新增 `testTypingEngineV501JianpinMixedTypoFuzzyHabitZeroDeadZoneAndGrid`）及 Release arm64 打包均全绿通关。
  1. **⚡ 原生 `setMarkedText` 框内实时预览 + `260pt` 黄金人体工学零跳动（`Keyboard/KeyboardViewController.swift`、`Keyboard/WeTypeTopBarView.swift`）**：
     - 彻底接入 iOS 原生 `textDocumentProxy.setMarkedText` / `unmarkText`，微信/系统输入框内实时跟随显示高亮拼音（与「私密问军师」态严格隔离，退后台自动清理不留残影）；
     - 键盘恒定总高从偏挤的 `228pt` 升级为微信/原生黄金手感 **`260pt`**（恒定 `44pt` 宽敞顶栏 + `216pt` 舒展按键区），所有状态零跳动；全面关闭 `UIScrollView.delaysContentTouches` 彻底砍掉候选栏/音节栏 150ms 粘滞感。
  2. **🧠 根治“高频单字劫持整句”的习惯词频毒化 Bug + 异步零卡顿预热（`Shared/GoutouUserFrequencyStore.swift`、`Keyboard/GoutouPinyinTable.swift`）**：
     - 九宫格与 26 键 `commitCandidate` 现精确返回实际消费的拼音/数字键，不再把整串多音节错误记账到单个汉字头上；`boostCandidates` 强制按字长分层隔离，高频单字（`我/的/你`）绝不再挤掉多字词/整句；
     - `GoutouPinyinTable` 加入线程安全锁 + `preloadAsync()` 后台异步预热，彻底消除冷切键盘首帧 400ms 主线程冻结。
  3. **🎯 26 键全拼系统级补齐：2~5 字简拼 + 混合拼 + `<0.35ms` 物理邻键纠错 + Viterbi 模糊音 + 英汉混输（`Keyboard/FullPinyinInputEngine.swift`、`Keyboard/GoutouPinyinTable.swift`）**：
     - 支持 2~5 字高频简拼（`wm`→我们、`nh`→你好、`zsm`→做什么、`mbw`→没办法）、全拼+首字母混合拼（`woxni`→我想你、`nizaigm`→你在干嘛、`woqchifan`→我去吃饭）、高频英汉混输（`ok/wifi/app/ppt/ai/mbti/emo` + 兜底原英文直出）；
     - 内置 `<0.35ms` 物理 QWERTY 邻键容错：连点去重（`niihao`→你好）、相邻换位（`nihoa`→你好、`jintain`→今天）、整音节窗口误触替换（`woxiqng`→我想、`shwnme`→什么、`jintiqn`→今天）；
     - 真正把模糊音（`z/zh`、`c/ch`、`s/sh`、`n/l`、`an/ang`、`en/eng`、`in/ing`）融入 Viterbi 整句网格（`wosi`→我是、`buxin`→不行）。
  4. **🔢 九宫格 10× 提速 + 上滑真输数字 + 双键盘零死区触控 + 顶排气泡零裁切 + 3 段加速连删（`Keyboard/NineKeyInputEngine.swift`、`Keyboard/NineKeyKeyboardView.swift`、`Keyboard/FullPinyinKeyboardView.swift`）**：
     - 九宫格 Viterbi 增加 `proSpanCache` 记忆化缓存并扩展 Top-4 音节查 30 万 Pro 词库，解码提速 ~10×；实装九宫格上滑 `2–9` 键直接输入数字并保 0ms `.touchDown` 速度；
     - 九宫格与 26 键均重写 `hitTest(_:with:)`，按进键缝或中排边缘自动吸附最近有效按键（零死区漏按）；修复 26 键顶排 `q-p` 按键放大气泡被隐藏裁切的 Bug，Shift 大小写切换原位零重建，双键盘均支持 3 段加速长按退格（85ms→45ms）。
  5. **📚 120 字展开候选网格（全部 / 只看单字快筛）+ 6 套机械键盘音效实装 + 智能英文（`Keyboard/WeTypeOverlaysView.swift`、`Keyboard/WeTypeSoundPlayer.swift`）**：
     - 打破旧版 28 字上限，支持展开最多 120 个候选并内置「全部 / 只看单字」一键快筛，冷僻同音字秒选；
     - 实装 `WeTypeSoundPlayer` 零延迟接入 6 套内置 `.wav` 机械音效包（支持设置页切换）；英文键盘补齐句首自动大写与双击空格自动变 `". "`。
- **历史版本**：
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
  1. 在真机安装验收 `GoutouInput-v5.0.1-unsigned.ipa`：重点实测系统级打字手感（微信输入框内原生 `setMarkedText` 实时跟手拼音、260pt 宽敞零跳动手感、九宫格/26 键按进键缝零死区、26 键简拼 `wm/nh/zsm` + 混合拼 `woxni/nizaigm` + 误触纠错 `niihao/woxiqng/shwnme` + 模糊音 `wosi/buxin` + 英汉混输 `ok/wifi`、九宫格上滑 `2–9` 输数字、展开 `⌄` 120 字「全部/只看单字」快筛，以及「设置 → 30万Pro词库」里体验 6 套机械键盘音效）；
  2. 后续所有增量优化严格遵循 `+0.0.1` 规则（下一版本 `v5.0.2`）。
