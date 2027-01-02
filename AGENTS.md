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
- 顶栏（`38pt`，5 槽：`🐶` / 聊天对象与电脑在线状态 / `😊` / `📋` / `⌄`；有候选时显示候选，打字时候选收起）。整机默认 `236pt`（38pt 顶栏 + 198pt 键区），设置里可选 `252pt`：[Keyboard/WeTypeTopBarView.swift](Keyboard/WeTypeTopBarView.swift)
  - 点 `🐶` 原地展开同高的军师菜单：首页 4 个（切对象 / 换语气 / 问军师 / 记一条），标题直接写「名字 · 聊得来 ↑ · 认识第 3 天」，点标题看凭什么、还差什么、下一步；其余在右上「更多」（你俩现在怎样 / 截图识别 / 键盘类型 / 皮肤 / 剪贴板 / 接口设置 / 高级工作台）
- 拼音词库与全拼/九宫格引擎（线程安全异步预热、2~5 字简拼、`woxni` 混合拼、`niihao`/`woxiqng`/`shwnme` `<0.35ms` 物理邻键纠错、Viterbi 内建模糊音、`ProSpanCache` 10× 提速、英汉混输）：[Keyboard/GoutouPinyinTable.swift](Keyboard/GoutouPinyinTable.swift)、[Keyboard/NineKeyInputEngine.swift](Keyboard/NineKeyInputEngine.swift)、[Keyboard/FullPinyinInputEngine.swift](Keyboard/FullPinyinInputEngine.swift)
- 习惯词频自学习（严格按消费音节记账 + 字长分层隔离，高频单字绝不抢占长词/整句）：[Shared/GoutouUserFrequencyStore.swift](Shared/GoutouUserFrequencyStore.swift)
- 九宫格主键盘（零死区 `hitTest` 吸附 + `.touchDown` 0ms 出字 + 上滑 `2–9` 输数字 + 3 段加速连删）：[Keyboard/NineKeyKeyboardView.swift](Keyboard/NineKeyKeyboardView.swift)
- 26 键全拼与英文（零死区 `hitTest` + 顶排 `q-p` 气泡零裁切 + Shift 原位零重建 + 3 段加速连删）：[Keyboard/FullPinyinKeyboardView.swift](Keyboard/FullPinyinKeyboardView.swift)
- 机械键盘低延迟音效播放器（`AudioToolbox` `<1.5ms` 直驱 6 套 `.wav` 音效包）：[Keyboard/WeTypeSoundPlayer.swift](Keyboard/WeTypeSoundPlayer.swift)
- 键盘原生 AI Agent 4 标签工作台（`⚡出句` / `🧠问军师` / `✍️润色` / `🎯局势`；含 Goutou Code 实时工具执行时间线、1:1 数字孪生压测结论、档案改动一键撤回、跨天闭环浮窗卡、全场景通用技能快捷入口、两步沙盘后手、第三条路破局单问、军师自省纠偏卡与私密跨天跟进目标卡）：[Keyboard/GoutouDeluxeHubView.swift](Keyboard/GoutouDeluxeHubView.swift)
- 键盘本地发前顾问（停顿 ≥900ms + 按人/生命周期隔离 + C04 换店防改期 / v5.0.4 硬约束碰撞 / C05 未发第二段反问 / 自省态防冷敷衍 / C08 优质自然原话安静门禁）：[Keyboard/GoutouDraftAdvisor.swift](Keyboard/GoutouDraftAdvisor.swift)
- 键盘本地手动独立配置面板（绝不自动读剪贴板、拒收整包/桥包、API Key 全程遮挡不回显、保存/取消清空含隐藏端点的全部草稿、支持无密钥本地模型）：[Keyboard/GoutouLocalConfigEditorView.swift](Keyboard/GoutouLocalConfigEditorView.swift)
- 主控制器拆分：`KeyboardViewController+Notes.swift`（记一条）、`KeyboardViewController+Contact.swift`（认人：拿不准时并排摆名字和候选、发出后本地比对纠正）、`KeyboardViewController+LiveInbox.swift`（实聊同步：长轮询、认人、让位、在线状态）、`KeyboardViewController+Sending.swift`（采用与实发回报）
- 抽屉面板集合（120 字展开候选网格 +「全部/只看单字」快筛 / 符号 / 数字 / 屏蔽 `GTB1:`、`GOUTOU-AI/1` 与密钥特征的安全剪贴板 / 2×4 中控）：[Keyboard/WeTypeOverlaysView.swift](Keyboard/WeTypeOverlaysView.swift)
- 主控制器（原生 `setMarkedText` 框内拼写实时上屏、全输入路由 `emitTypedText`/`emitTypedBackspace`、`<5ms` 本地回看纠错与一键撤销、字节安全 SSE 流式候选消费、键盘内多步 ReAct 工具链离线/在线推理、私密跟进目标会话与 `GTAgentSignal` / `GTAgentInsightCapsule` 按人强隔离消费、光标移动失效清理与显式关闭退避、1 秒调教分级反馈、两步自博弈预演）：[Keyboard/KeyboardViewController.swift](Keyboard/KeyboardViewController.swift)
- 配置与安全存储（Keychain `apiKey` 原子写入/失败保留旧配置绝不回落明文、禁止公共剪贴板覆写配置、3 项独立功能开关 `sseStreamingEnabled` / `localBackCorrectionEnabled` / `clipboardBridgeTransferEnabled`）：[Keyboard/GoutouConfig.swift](Keyboard/GoutouConfig.swift)
- AI 网络客户端（独立 ephemeral `URLSession` + 字节安全 UTF-8 SSE 流式解析器 `GoutouCandidateSSEParser` + 协议路由与有界重试/非流降级 + 跨厂商思考强度）：[Keyboard/GoutouAIClient.swift](Keyboard/GoutouAIClient.swift)
- ATS 权限：[Keyboard/Info.plist](Keyboard/Info.plist) 与 [App/Info.plist](App/Info.plist) 均已开启 `NSAllowsArbitraryLoads = true`

### 3.2.1 怎么说话、是什么关系、走到哪一步（改候选质量先看这里）
- **长期记忆** [server/remember.py](server/remember.py)：聊天停下来以后，后台挑出 TA 说过的喜好、家人、宠物、怕什么、想去哪，抄原话当证据；聊天只留 30 天，这些一直在，App「对象」详情里能看能删，删掉 TA 就一起删。出句时只拿跟眼前这句沾边的一两条。
- **照活教材写（默认关着，`llm_config.json` 里 `"coached": true` 才开）**：[server/playbook.py](server/playbook.py)，依据写在 [docs/恋爱框架.md](docs/恋爱框架.md)。
  - **2027-01-02 盲评没过**（Gemini Neon 当裁判）：新旧混排 16 段，接得下去 3.60→3.83，「像真人」却从 4.92 掉到 3.85；封存题 30 段只有 3.43 / 3.77 / 3.78，聊死 24%。毛病是爱打比方、爱把 TA 说的换个花样再说一遍（「船票当帆 这心思绝了」「地砖替你收了一盒」）；平平常常接一句的反而满分（「那搭档位我占了」「没人，你说」）。**重新开之前必须再盲评，「像真人」不能低于 4.7。**
  - 活教材 [server/lessons.jsonl](server/lessons.jsonl)：一千六百多道虚构的「TA 说了这个，会聊天的人怎么回」，每句标了用的是十一招里的哪一招。有一部分句子本身就太俏皮，会把模型带偏，要先清一遍。
  - 出句前用 [server/embed.py](server/embed.py)（24 MB 小模型，0.4 毫秒一句，不联网）找出最像眼前这段的 7 道，当范例给大模型；再由 `pick_moves` 定先考虑哪三招。
  - 隔了大半天没话要回，`open_talk` 给几句有由头的开场（没用真模型试过，跟着一起关着，现在用的还是 `rapport.card` 里的开场）。
  - `move_log` 记下每次用了哪招、TA 接得怎么样（只记招，不记原话），对 TA 管用的往前排。
  - 加教材：按 `lessons.jsonl` 的格式往后加就行，`server/test_playbook.py` 会查格式、查有没有撞考题、查朋友同事那几类有没有混进撩人的。
- **怎么回**：[server/voice.py](server/voice.py) 是唯一源头。范例 `_SHOTS` 当成一问一答的聊天喂给模型；本地 `choose()` 拿 3 条；AI 腔由 `smell()` 拦（`PATTERNS`、`QUIPS`）。
  - **先弄清 TA 此刻想要什么，再给 TA 那个**：模型先写 `analysis`（想被夸 / 想被心疼 / 要句准话 / 别再争了），再写回复。让人想接着聊靠的是这个，**不是多问一句**：专门要求「每句都抛话头」的那版，盲评反而比老版差（「好困」回「几点能下班啊」不及格，回「那你先睡」满分）。
  - **给的时候顺手带点新东西**（一个打算、一句逗、一个具体的好奇）。光附和，单看一句挺好，连着三轮就聊死了。
  - **碰上了才说的一句**（别写进总提示词）：TA 在问你 → 第一条先答上（`ASKED`，光反问的排最后）；TA 只剩「哈哈」了 → 从前面没聊完的接着聊（`LULL`）。
  - **不替用户编经历**：TA 问「两次都去哪」「谈了多久」，真答案只有用户知道（`ASKED_OPEN`）。给不编也说得通的，再留一条半句「上次去的是…」，点了填进输入框时「…」会去掉，自己接着打。模型自己标成「猜」的排最后；没提过的人名、数字，没填过的名字、工作、老家、学校，由 `find_fabrication` 在本地拦。App「设置 → 教它懂我 → 我是谁」填了就照实答（`about_me`）。
  - **写四份再挑**（2027-01-02 深夜，`FastReplyEngine._ask` / `_by_vote` / [server/judge.py](server/judge.py)）：模型一口气写十几句，最好的那句平均 4.9 分，随便拿一句 3.5 分，难在挑。现在一句话同时写四份（想得深、想得浅各两份；其中两份多看 6 道它自己写过、裁判给满分的句子 [server/good_lines.jsonl](server/good_lines.jsonl)），再不让它长考、同时投三票：换到 TA 的位置，想不想回、接没接住各打分，好的排前面。
    - 没人看过的新题 48 段，两个裁判盲评：三句的「接得下去」3.57→3.97（GPT-6.3）、3.58→3.98（Gemini），「像真人」4.61→4.71、4.44→4.62，会聊死的 24%→9%。
    - 第一条照样约 3 秒先上屏，约 10 秒挑好。已经上屏的那句，只有明显更好（差 `STEADY` 以上）才换，六成时候不动。手动换人时三句一摆出来就给（`set_focus`），不干等。
    - 一条回复问 7 次，在 Teamo 上约 1.3 分钱。
  - **接口**：现在用 TeamoRouter（`https://api.teamorouter.cn/v1`，`deepseek-flash-1214#max`，用户 2027-01-02 定的），密钥用 DPAPI 加密存在 `llm_config.json`。模型名后面 `#max`/`#low` 是思考强度，`#off` 是不思考。查余额：`GET /v1/user/balance`。一次几十个请求一起发会被限流，平时碰不到。
  - **WorkBuddy 留不住登录，别再用它**：对着 Magpie 的记录数过，1 月 1 日以来 13 次掉登录里 12 次都是每个账号用到 14~25 句就被收回，4 秒一句和 90 秒一句一样（别人也遇到，连官方客户端一起掉：magpie-community/plugins#2156，原因没人知道）。灵犀用户已要求停用。代码里给这种账号留着省着用的办法：一句话只问一遍、不挑（`ONE_AT_A_TIME`），后台活儿一小时最多 6 次（`BACKGROUND_PER_HOUR`），一天的请求归成一场对话（`X-Magpie-Session`）。
  - 你不在手机前、上次写好的还没人看过，TA 又说了新的：先欠着，你一打开键盘就补写（`_left_unread_locked`），不一句一句重写。
  - **每一份都是头一句最好**：两千一百句原始候选盲评过，头一句 4.1 分、第二句 3.7、第三句 3.4，越往后越水，所以投票时也算上先后（每靠后一位减半分）。
  - **试过、没用的**（别再走一遍）：①把范例换成 GPT-6.3 写的示范，或者从一千六百多道 GPT 写的教学题里找最像的当范例：更接得住一点，但不像真人（4.9→3.8）；②换措辞、要求「分两截说」：不涨，还更像 AI；③按长短、常不常见、两截、「我来」这些规律加分来排先后：几乎不涨；④本机训小模型来挑（0.6B、1.7B）或来写（4B）；⑤挑的那一步：给它看打过分的例子、换 V4 Pro 来挑、投更多票，都不比三票强。V4 Pro 来写只好一点点，慢三倍、贵七倍。
  - **规矩不要写进提示词**：写得越细，模型想得越久、越像写文案。想改口气就改范例，想拦什么就加本地规则。
  - **范例不能有口癖、不能和考题撞**：模型会照单全收。标点、语气、「啥/什么」都要杂着来。
  - **连着发的几条当一口气说的**（`unanswered` / `incoming`）：隔了 3 小时以前的不算。看不到的图、听不到的语音会明说（`unseen`），不让模型装懂。
  - **照用户自己的习惯打字**（`typing_habits` / `dress`）：攒够他自己发的话以后，逗号还是空格、问号打不打、说「什么」还是「啥」都跟他一样；样本不够的那一项不管。
  - 备注名不会被叫出来（聊天里没出现过的）；「我叫XX」这种留空的直接拦掉。
  - 手机端 [Shared/GoutouVoice.swift](Shared/GoutouVoice.swift) 读导出的 [Shared/Voice/voice.json](Shared/Voice/voice.json)。**改完 voice.py 必须跑 `python tools/export-voice.py`**，单测和键盘测试会逐条对两边的结果。
  - 秘籍（SkillKB）里的“活人正例”本身有 AI 味，只借思路（`tactic_only`）。口头禅只从用户对**这个人**说过的话里取。
  - **改写法必须盲评，而且要真聊几轮**：自己看着觉得好不算数；单句盲评高了一大截的那版，真聊起来和老版一样会聊死。让 GPT-6.3 扮女生，两版混着聊 8 轮，聊完问它还想不想聊、明天会不会主动找他。练习题随便看，封存题不许看。
- **改了备注还认得 TA**（`LiveInboxManager._seen_as_locked`）：靠头像（`window_eyes.face_of`，5×5 的颜色指纹）和聊过的话认；认出来就把聊天、关系、记过的事全挪到新名字下面（`store.rename_contact`）。两个名字同屏出现过就永远是两个人；只差一个字的过三秒再看一眼。备注太长、露出的字忽长忽短的也会并到一起（`_gather_scattered_locked`）。
- **看电脑微信窗口**：[server/window_eyes.py](server/window_eyes.py)。先按头像切开，再只认文字那一小条：
  - 名字只认名字那一条：未读数字、表情、时间都在外面，备注是什么就是什么；群头像外圈是一圈灰，群和服务号靠这个认，不摆到手机上。
  - 谁说的看头像在哪边；一个头像一条消息；图单独抠出来，图里的字不会混进聊天。切不开才退回 `wechat_companion.py` 里的老办法。
  - 名字后面跟着彩色「@公司」的是企业微信的品牌、客服（瑞幸这种），算 `service`，不摆到手机上（`tinted` → 带颜色再认一遍，有 `@` 就是）。
  - 会话列表不写最后一句是谁说的：有未读的一定是 TA，键盘报过的一定是你，其余记成 `unknown`，**绝不当成 TA 说的**（以前因此会给你自己的话出回复）。电脑点开那个聊天就看得清。
  - 单测用 [server/fake_wechat.py](server/fake_wechat.py) 画假窗口（浅色、深色、各种缩放；没中文字体的机器也分得清名字）。
- **替你点开聊天、翻列表**：[server/chat_opener.py](server/chat_opener.py)，往微信窗口里投点击和滚轮，不动鼠标、不抢前台。**只点会话列表那一行，绝不打字、不发送。**
  - 手机停在谁那儿就点开谁（`LiveInboxManager.chat_to_open`）；点之前再看一眼那行还在不在，点完核对开的是不是 TA。
  - 不点的时候：你正在用微信、全屏看片或打游戏；没亲手选过的人还有未读（点开等于替你读了）；点开过你又在电脑上换走了。手机收起 75 秒后点回原来的聊天。
  - 每隔一阵把列表往下翻到 7 天前（`browse` → `remember_people`），名单才收得全；手机在用时半小时一次（刚打开键盘、刚换人时不翻，有人等着出句就停），平时一小时一次且要等你离开电脑。
  - 桌面上没有任何窗口占着最前面时，微信被点一下会自己冒出来，所以先让别的窗口占住（`Desk.quietly`）。
- **点评你自己发的那句**：[server/review.py](server/review.py)。发完停 2.5 秒再看，先想 TA 的第一反应再判断；砸了给能补救的话，说得好只说一声，普通的话不出声；军师写的那句不点评。润色时 `draft_note` 先说这句草稿给人的感觉。两个开关在 App「AI 模型与 PC 微信伴侣」里（`/v1/live/switches`）。
- **看图**：[server/picture_reader.py](server/picture_reader.py)，在电脑上跑 Qwen3.5-4B（`~/.goutou_brain/vision`，3.3 GB），图片不出电脑、不落盘。用到才启动，闲 3 分钟退出；显卡空着约 1 秒一张，在打游戏就用 CPU（约 4 秒）。聊天截图放大两种倍数各抄一遍，**两遍一致的才算数**。重装：`python server/picture_reader.py --install`。Magpie 里现在没有一个模型真能收到图（灵犀会把图丢掉）。
- **是什么关系、走到哪一步**：[server/rapport.py](server/rapport.py)，全自动，不问用户。
  - 聊天停下来以后，后台让模型看一遍，**抄原话**当证据；`judge()` 按证据定：刚认识 / 聊得来 / 走近了 / 有意思 / 就差说开 / 在一起，或者朋友、家人、同事、客户。原话对不上的不算，撑不住就往回收。
  - **「有意思」以上只认对方的原话**，同事、客户、家人、哥们嘴再甜也不算。误撩必须是 0，改规则先保这一条。
  - 有对象、明确拒绝、冷下来各有说法；手动改过的关系（「你俩现在怎样 → 改关系」）永远优先，选「自动判断」交还。
  - 只分析用户跟进的人（有档案、点开过、用键盘回过）。`RapportKeeper` 自己走表，不靠画面变化叫醒；看完会通知手机刷新。
  - 关系决定用哪组范例：`fresh`（刚认识~走近了，不撩）、`dating`（有意思以上）、其余按关系；看不出来用 `general`（刚跟进的人头几天都走这组，别忽略它）。
- **消息的真实时间**：微信窗口中间那行时间、「已添加…可以开始聊天了」都会用上（`parse_chat_time`），所以「认识第几天」「谁先开口」是准的。
- 练习题：`server/evals/dev_voice.json`、`dev_taboo.json` 可以拿来调；`check_voice.json` 已经看过，不能再当验收。

### 3.3 主 App、Agent OS 5.0 运行时与无感识屏（`App/` & `Shared/`）
- 三标签主界面（`状态` / `对象` / `设置`），首次打开走 4 步引导（[App/FirstRunView.swift](App/FirstRunView.swift)）：[App/ContentView.swift](App/ContentView.swift)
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
- 确定性 CI 验收套件（纯 Foundation + Python 后端，全量门禁，共 522 项智能体合约 + 120 项后端单测）：
  - `v5.0.2` 91 项核心合约（G01–G10 + M03–M12）：[tools/AgentOS502Check/main.swift](tools/AgentOS502Check/main.swift)
  - `v5.0.3` 69 项按人持久委托/跨屏信号/撤销合约：[tools/AgentSession503Check/main.swift](tools/AgentSession503Check/main.swift)
  - `v5.0.4` 54 项多步 ReAct/第三条路/军师自省/硬约束质检与零密钥胶囊合约：[tools/AgentReAct504Check/main.swift](tools/AgentReAct504Check/main.swift)
  - `v5.0.5 / v5.0.14` 80 项动态描述文件解析（含 `F01-12` 排除 `com.apple.token` 共享 Keychain 回归）/按人持久账本/泛化动态硬约束/Hop-2 自愈/双向 Delta 回流/真实分工/32 组回溯改字/System 0 提权与匿名指标合约（F01–F10）：[tools/AgentFull505Check/main.swift](tools/AgentFull505Check/main.swift)
  - `v5.0.6` 68 项 GoutouOS 共享文件系统/快照撤回/原生多轮 OpenAI `tool_calls` 循环/HTTP 400 JSON-Action 降级/硬约束防火墙/停联熔断/有界循环/数字孪生/口癖克隆/全场景技能与 Darwin IPC 合约（C01–C10）：[tools/AgentCode506Check/main.swift](tools/AgentCode506Check/main.swift)
  - `v5.0.7` 73 项三脑路由与 Keychain 隔离/原位外科 Diff/真并发 3 专家辩论/预推演缓存/因果胜率自学习/睡眠记忆压缩/目标路线图 DAG/技能锻造/全盘作战雷达合约（U01–U10）：[tools/AgentUltra507Check/main.swift](tools/AgentUltra507Check/main.swift)
  - `v5.0.8–v5.0.13` 87 项本地双射 PII 脱敏还原/9 类全 App `/超级终端`/微指纹防误报反常雷达/共享伏笔认知隔离/改写差分 ≥2 次晋升/三视角盲区/语义 Cursor-Tab Diff+幽灵补全/语音嘴替直转/动态活体 DAG+遇阻 Plan B 插枝/2 轮动态蜂群 + `v5.0.9–v5.0.10` 混合伴侣合约 + `v5.0.13` 73 篇 Master Skill/4D 智能路由/流式口诀/自定义秘籍 20 项合约（S01–S13）：[tools/AgentSovereign508Check/main.swift](tools/AgentSovereign508Check/main.swift)
  - 私有大脑后端、隔离沙盒、Tool Forge、PC 微信混合伴侣与 MCP JSON-RPC 2.0 协议自动化单测（120 项，含 `test_seeing.py`）：[server/test_brain_server.py](server/test_brain_server.py)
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

历史版本见 [CHANGELOG.md](CHANGELOG.md)。本机还有一份给人看的交接文档和发版脚本，在仓库外层（`狗头军师-交接文档.md`、`发版工具/`，不入库），两边一起更新。

- **v5.0.28 跟着新备注走、能看能删电脑记住的事，已出包，等插线装**（2027-01-02 深夜，[Run](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/53313435111)，提交 `7a071db`，四个任务全绿：键盘模拟器测试 98/98、后端单测 163/163）。签名包 SHA-256 `7A4602D04AD2B9400C02C46772AD61A586DEB52A9A20257D757AB7F0F854A3B8`，在桌面。手机上现在是 5.0.27。
  - 你在微信里改了备注：键盘正停在 TA 这儿就直接换名、候选照常更新；按老名字记的事搬过去；App 里的档案跟着改名，新名字已有档案就并到一起（先备份）。老备注给了别人的，两边都不会认错。
  - App「对象」详情里列出电脑从聊天里记下的事，一条条可删，删掉的真抹掉、不会再捡回来；顺带显示 TA 更爱接哪种话（用过三次以上才说）。
  - 电脑端已先上线：改备注认人、长期记忆、少问模型、假全屏修复。改备注认人在真名单上测：22 人认出 21，认错 0。
- **电脑端服务在跑 5.0.28**，走 Teamo。模型名可写「首选,备用1,备用2」，首选掉登录、没额度或报错时自动换下一个，1 分钟后再试首选。
- **还没做完**：
  1. 真机：测来消息到出候选的时间、未读归零、打字延迟、键盘内存（手机里的报告显示 12-28 以后键盘没闪退过，也没因为内存被系统杀过；具体占多少没测）；打字习惯存在键盘共享区，电脑读不到，没核对过；
  2. 军师还能更像“你”：等用户自己的聊天攒够，看 `typing_habits` 和口头禅有没有起作用；
  3. 隐藏打字集还没用过，只用一次；公开 CI 日志会泄题，不能直接在上面跑；
  4. 挑得再准一点还能涨：同样那十几句，挑到最好的有 4.9 分，现在头一句约 4.1。换更强的模型来挑应该还能涨（它们看得到对方底细时能挑到 4.5，上线时看不到，会低一些，没实测），但要花钱、聊天内容也会发给那家，等用户定；
  5. 电脑微信要登录着。最小化没关系，手机一来会自己在最底层展开（真窗口实测 1.2 秒读到，不抢前台）；点了关闭、只剩托盘图标的情况代码支持，没在真窗口上试过。别的输入法发的话，要切回这个键盘才看得到点评；
  6. 聊天单独弹出成一个小窗口时读不到（只读主窗口）。
- **跑军师考卷**：用 Teamo（或别的有正式密钥的接口），密钥放环境变量 `EVAL_API_KEY`（不写进文件），`--base-url` 指向接口，模型名写成「模型#max」表示最高思考强度；同时发的请求别超过 16 个。**WorkBuddy 一律不许拿来测。** 跑之前看余额，这是用户的钱。
- **CI**：`build-ios.yml` 四个任务并行；只改 `server/`、`docs/`、`*.md` 不触发 iOS 打包；同一分支连推只跑最新一次。`lm-bench-swift.yml`（Linux）跑九键检查、引擎自检、学习模拟和打字考卷，提交信息带 `[exam]` 加跑公开考卷、带 `[sweep]` 在开发集上扫参。
- **扫码配对**：电脑端跑 `server/pair_phone.bat`，手机 App 首次引导里扫码；码 5 分钟内只能用一次，公网地址必须是 https。
- **考试纪律**：`tools/TypingBench/eval-open.tsv` 是考卷，不得写进词库、语料、提示词，也不得拿它调参；调参只用 `eval-dev.tsv`。
- **协议与隐私保护（2026-12-28 完成）**：
  - 仓库 `s601168954/goutou-keyboard-ios-v31` 已配备中英双语严格 [`LICENSE`](LICENSE)（Source-Available / All Rights Reserved，严禁二开、修改、重新分发与商用）并在 [`README.md`](README.md) 顶部与 [`THIRD-PARTY.md`](THIRD-PARTY.md) 补全版权声明；
  - 已彻底清理 `repo/` 与提交历史中的个人设备 UDID / Apple ID 邮箱信息（仅本地外层 `AGENTS.md` 保存，不入 Git）。
