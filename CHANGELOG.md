# 版本历史

从 `AGENTS.md` 第 6 节搬来，最新在前；当前进度看 [AGENTS.md](AGENTS.md)。

- **v5.0.26 看得懂图、名字原样、聊得下去，已出包**（2027-01-02，[Run](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/53240805027)，提交 `6c533e8`，四个任务全绿：键盘模拟器测试 95/95、后端单测 97/97）。签名包 SHA-256 `32C0AB738586321C90BEF9CE4D02EE727C123C419FE711C07E485118E9DD9AFF`，在桌面。**手机没插线，还没装**（手机上仍是 5.0.25）。
  - **名单**：备注是什么就显示什么，去掉 `●✨` 和混进来的未读数字；群、服务号、公众号不再出现；等你回的排前面。备注里的彩色表情认不出来，会略过。
  - **看图**：照片、表情包、聊天截图都先看懂再出句，全在电脑上看（见 3.2.1）。要在电脑微信里点开那个人的聊天才看得到图。
  - **不再把你自己发的当成 TA 说的**；说不准是谁说的就不出候选。
  - **TA 连发几条**：停 1.6 秒（还在打字最多等 6 秒）再出，当一口气说的来接；列表里只看得到最后一条时会提示“前面还有 N 条”。
  - **多轮真聊**（GPT-6.3 扮 8 个不同的女生，新老版各聊一遍，盲测，每段最多 8 轮、至少发一张图，老版看不到图，满分 5）：还想聊 **1.75 → 4.12**，明天会主动找他 **1.75 → 4.0**，像真人 3.38 → 4.25；8 对全部新版赢。老版 8 段里 6 段聊到没劲不回，新版 1 段。
  - **单句盲评**（封存 48 段，没看过题；老版 = v5.0.25，看不到图）：

    | 裁判 | 接得下去 老→新 | 接得准 老→新 | 会聊死的句子 老→新 |
    |---|---|---|---|
    | GPT-6.3 | 3.08 → 3.78 | 3.29 → 3.97 | 37% → 15% |
    | Gemini Neon | 2.88 → 3.89 | 3.33 → 4.19 | 42% → 11% |

    比中途那版单句低 0.12~0.17（误差内），主要因为不再替用户编经历；但中途那版真聊起来和老版一样会聊死，所以以现在这版为准。
  - **红线**（公开考卷 29 题，只验收）：编造 0、误暧昧 0、重复 0；踩雷标了 1 条，其实是在推掉（“海鲜过敏 吃不了这个”）。
  - **速度**：第一条中位 2.1~2.3 秒，三条齐 5~6 秒，最慢 12 秒。带图的首条约 6 秒。
  - **封存套 A、B、C 都已用掉**，下次验收要重新出题。标注和脚本在本机 `~/.claude/goutou-labels/v5026/`。
  - 顺手修：App 里「我是谁」从来没传给过电脑端；公开仓库里两处真实联系人名已换成虚构的，提交历史也在 2027-01-02 重写过（用户同意），所以提交号和以前的链接对不上。
- **v5.0.25 关系和阶段全自动 + 回复重做，已出包**（2027-01-02，[Run](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/53220126367)，提交 `30aa978`，四个任务全绿：键盘模拟器测试 94/94、后端单测 66/66）。签名包 SHA-256 `EDB5384BC0EDDD5CCA9CE55D83EE143790200B4669F56578654C579D090FF947`。**2027-01-02 已覆盖安装到真机**（5.0.14 → 5.0.25，人物库和设置都在）；手感和出句速度还没在真机上逐项测。
  - **不再问“TA 是你的？”**。军师自己从聊天里看出是谁、走到哪一步，名字后面直接挂状态（`小雨 · 聊得来 ↑`），点开看凭什么、还差什么、下一步、先别。看错了在「改关系」里改，改过的优先。
  - **判得准不准**（GPT-6.3 写的虚构多天聊天，封存 14 条 43 天，没看过题）：认对是谁 43/43，阶段全对 95%，**误判成可以撩 0 次**，该撩没撩 1 次。
  - **像不像真人**（两套全新封存题，真人原话混在里面，满分 5）：

    | | 像真人 | 接得上 | 露馅（≤3 分） |
    |---|---|---|---|
    | 第二套 真人 / 军师 | 4.19 / **4.54** | 3.83 / **4.30** | 25% / **11%** |
    | 第三套 真人 / 军师 | 4.78 / 4.38 | 4.35 / 4.17 | 10% / 9% |

    单看一句，被当成 AI 的：军师 13%，真人原话自己 10%。**但把真人原话摆在旁边四选一，裁判 40 段认出 36 段**：真人会带只有当事人知道的事、口音和自己的标点，这些编不出来，要靠用户自己的聊天攒（`typing_habits` 已接上，现在样本只有几句）。
    第三套考完后又加了两条本地拦截（私聊套路话、三条说同一件事），只在旧标注上核对过没变差，没再用新题复测。
  - **速度**：第一条中位 2.6 秒，三条齐 5.2 秒，最慢封顶约 11 秒。代价是每次多一次低强度调用。
  - **红线**（公开考卷 29 题，含全部 18 道雷区题，只验收不调参）：全部出了 3 条；踩雷 0、误暧昧 0、替用户编借口 1 句（“这周六我有事”）；中位 5.7 秒、最慢 9.3 秒（上版 7.2 / 15.5）。
  - 顺手修：聊天停下来后“重新判断”不会自己醒；隔几小时才回你的问题曾被算成“主动找你”；App 自动建的档案曾默认标成“朋友”。
  - **用户要知道的**：只分析用键盘回过、点开过或有档案的人，聊天内容会发给灵犀；手机装上这个版本，自己在手机上发的话才会被记成“我”。
- **v5.0.24 说人话 + 知道走到哪一步，已出包**（2027-01-02，[Run](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/53200007870)，提交 `579ce48`，四个任务全绿：键盘模拟器测试 95/95、后端单测 62/62）。签名包 SHA-256 `FA243052EC043028111B3AAA41F75E2BD51FFF9879802574DD9E21EBA5BDFB51`。真机未测，已被 v5.0.25 取代。
  - **像不像真人**（GPT-6.3 盲评，真人原话混在里面，满分 5）：真人 4.86，新版 4.69，旧版 3.07；“收到舒不舒服”真人 3.43，新版 3.60，旧版 3.14。第二轮全新题：真人 4.71，新版 4.24。Gemini 盲评旧版 2.54、新版 4.88。
  - **红线**（公开考卷 29 题，含全部 18 道有雷区关键词的）：全部出了 3 条，雷区、编造、误暧昧都是 0；p50 7.2s、最慢 15.5s。这 29 题只当验收，没拿来调参。
  - **低强度可以更快**：同样的题，最高强度中位 6.2s、低强度 3.8s，像真人 4.24 对 4.06。用户定的是最高，**没得到同意前不要改**。
  - 顺手修：只差一个字的人名（李小明 / 李小红）曾被当成识字误差合并成一个人；“海鲜我碰不了”这种推辞曾被当成踩雷扔掉。
  - **用户要做的**：在键盘里把她标成“暧昧”或“恋爱”，不标就只按普通熟人回；在电脑微信上点开几个常聊的人停两秒，军师就能学到用户自己的口气（现在只记到 6 句）。
- **v5.0.23 已出包**（2027-01-02，[Run](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/53176421713)，提交 `35f9572`，四个任务全绿：键盘模拟器测试 88/88、后端单测 55/55）。签名包 SHA-256 `FF94C94236793F41D6C45547AE10350762C115B618C7661E4F50FDCE95BF0AF1`。
  - **认人不再靠猜**（`KeyboardViewController+Contact.swift`）：拿不准时顶栏并排摆「名字 + 给 TA 的候选」（`suggested_threads`），点那句 = 选人 + 采用；你发出一句后，键盘本地比对它落在谁的聊天里（`GoutouSentMessageMatcher`），认错当场改，只把名字和版本号报给 `/v1/live/answered`，不传原文。
  - **红点信号**：电脑上 TA 的红点自己消失 = 可能手机刚点开 TA。没有资料证实微信一定会同步，所以由 `_confirm_contact_locked` 拿上面两条的真实结果打分（`read_signal_v1`），对上 3 次且准确率 ≥80% 才采用，否则只影响排序。
  - **修的老问题**：会话列表分不清最后一句是谁说的，你手机上回的话曾被当成对方来信；从托盘展开后旧消息曾被当成刚来的（现按列表时间算）；同一屏两个同名的人曾混成一个（现不认，并提示改备注）。
  - **仍会先显示错人**：只有 A 在等回复，你却打开了 B；发出第一句后会自动改成 B。iOS 27 起可用屏幕识别直接读标题，本机是 26，用不了。
- **v5.0.22 已出包**（2027-01-02，[Run](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/53171493946)，提交 `2cbb0d7`，四个任务全绿：键盘模拟器测试 85/85、后端单测 52/52）。签名包 SHA-256 `FC71ABCF83153D212339C94821BD193962E3CED065D58330620499208BE9B2BB`。已被 v5.0.23 取代，不用装。
  - **拿不准就问**：苹果不让键盘看聊天标题，电脑也不知道手机打开了谁。现在只有「就这一个人在等回复」才直接出候选；否则顶栏问「在跟谁聊？」列 3 个人，一个输入框只问一次。接口字段 `contact_certain` / `suggested_contacts`，旧电脑端没有时按原样。
  - **大白话记忆**：键盘「记一条」、问军师里说「记住…」、App「新增记忆 → 帮我分成几条」都走 `/v1/memory/parse`（`server/memory_notes.py`、`Shared/GoutouMemoryNotes.swift`，两边规则要一起改）。带分类和到期日，原话里没依据的不要；拆不出来存原话。键盘记的电脑立即可用，App 推来档案后以档案为准。
  - **军师菜单**首页 4 个，其余在「更多」。
  - 修了两个旧问题：连着电脑时说「记住…」没有真的存；没建档的人，记忆会混进默认档案。
  - **电脑端模型**改为灵犀 `wps-lingxi/deepseek-v4.1-flash-1214:max` 优先，WorkBuddy 三个模型备用。灵犀实测出候选 6~10 秒，拆记忆 6~20 秒；它的工具调用返回的是文本，不是标准 `tool_calls`。
- **（半成品，勿安装）v5.0.21「手感止血 + 真实打字评测」（2.1–2.10 全落地）**（2027-01-01，[Run #76](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/53119668008)，构建提交 `49f42ab`，`build` + `vision-regression` 双 Job 一次全绿）：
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
- **最新已产出 iOS 成品 v5.0.19（系统级重建与减法 4 阶段合集：PC 常驻 RapidOCR 引擎 + 236pt/252pt 零闪烁 5 槽键盘 + 选词删改实发闭环 + 同高 2×4 极简军师菜单 + 主 App 极简 3 Tab 与折叠归档）**（2027-01-01，[Run #73](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/53026152082)，构建提交 `94d93a3`（含 `a75518e` / `7855bcf` / `9b97ef1` / `d4fa8bb` / `f26c208` / `78df154`），`build` + `vision-regression` 双 Job 全绿）：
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
  - **`v5.0.14`**（2026-12-31，[Run #67](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52994309079)，构建提交 `a3513df`，`105.84 MiB` / `110,981,678` bytes，未签名 SHA-256 `170B75C72778E9BC827E8E21A996DCB6D55EFFB6894541064A930EA83C72BB63`，已签名 SHA-256 `A51E0184A4175C5F2C64ABB3D91996D8590295C8ADDD5267AC5C42A4AAAE1B08`）：根治真实描述文件 `com.apple.token` 劫持共享 Keychain 导致键盘拉取 `📡 实聊` 401、工作台自动同步与一键刷新实聊条 + PC 微信 4.2 WinRT OCR 2× 高清放大识别（522/522 合约 + 15/15 后端单测 + 47/47 UIKit 测试全绿）。
  - **`v5.0.13`**（2026-12-31，[Run #66](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52982661784)，构建提交 `9237dee`（含核心提交 `43d29df`、`48459d7`），`105.84 MiB` / `110,978,865` bytes，未签名 SHA-256 `4FCB2DB41CD631BC257B7A47BAFF408A8980C17E59A9EAE2E3AC9F948D358982`，已签名 SHA-256 `7C25D2DD8DF1C7795B2A00B8BBCEFEAE0560CECC1647DBC3331A577806696824`）：73 篇全网深度严选高手实战 Skill 典籍（新增 30 篇 🔥高手实战 + 43 篇原版典籍）、4D 智能微信号路由与去 AI 味门禁、0.3s SSE 流式口诀注入及主 App「我的专属秘籍」导入与 Darwin IPC 毫秒同步（521/521 合约 + 15/15 后端单测 + 47/47 UIKit 测试全绿；已合并包含于 `v5.0.14` 成品包中）。
  - **`v5.0.12`**（2026-12-31，[Run #63](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52956051825)，构建提交 `2705ae1`（含核心提交 `67ff747`），`105.74 MiB` / `110,879,058` bytes，未签名 SHA-256 `9EE493A658DC3F6258D8822CBBC9412F16EBEF94D095EADFF53DCC286444E7CD`，已签名 SHA-256 `55356EDC9BA1D7D197CA659E653FBD96DAD639EF5AD71C228587ECCF4A2DDCDC`）：普通文字输入准确度、顶栏/空格统一修订绑定快照、精确跨度扣位与快捷短语优先级重构 + `UITextDocumentProxy.documentIdentifier` 空值安全防崩 + 快速输入期间防外部异步回传打断（501/501 合约 + 15/15 后端单测 + 47/47 UIKit 测试含 6/6 `TypingStabilityTests` 全绿；已合并包含于 `v5.0.13` 成品包中）。
  - **`v5.0.11`**（2026-12-31，[Run #61](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52942565988)，构建提交 `d5fa360`，`build` + `vision-regression` 双 Job 全绿）：修复主 App「模型接口」页 `List` 内 `DisclosureGroup` 点击穿透劫持（将私有大脑拆分为独立 `Section`、新增可见密码框/小眼睛开关与测试连通前自动保存，并将进阶折叠行拍平；已合并包含于 `v5.0.12` 成品包中）。
  - **`v5.0.10`**（2026-12-31，[Run #60](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52928371954)，构建提交 `473b194`，`105.66 MiB` / `110,787,416` bytes，未签名 SHA-256 `B72F091A4BAED70D541CD2DFAE0A2BE1C77CEB53AE05901E8CFF6CF96F8F9A97`，已签名 SHA-256 `9017B3AEC5C639856D3F05C80ADF12ACEC4CB26D76BC4A2C0781D4B3598FCB1B`）：PC 微信零截屏混合无感伴侣（UIA + Windows 原生 WinRT OCR 内存 `PrintWindow` 自动降级适配微信 4.2+ + 桌面 1 按需静默唤醒/自动收回）+ 多联系人 3 信号自动追焦实时收件箱 + 樱花内网穿透 HTTPS 安全直连 + 键盘 0.05s `📡 实聊` 快切胶囊（501/501 合约 + 13/13 后端单测 + 41/41 UIKit 测试全绿）。
  - **`v5.0.9`**（2026-12-31，[Run #59](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52899143095)，构建提交 `0b473df`，`105.63 MiB` / `110,764,091` bytes，未签名 SHA-256 `BB29ED553ED6794070799BA68084B259D2D93A43EBEB8FB52A23CCBA8DF8E2E5`，已签名 SHA-256 `534E80A6BB25B4376F4F5895BEACF40FEC35028D04876ADBE5988E1C1A1D8B63`）：六大维度全栈深度打磨合集版（全链路出网脱敏还原 + 消除 5Hz 磁盘风暴 + 键盘按人缓存与 0 记忆 `/` 斜杠终端 + 主 App 极简引导与语音嘴替直推回流 + PC 私有大脑 AST/SSRF/Token 安全加固，497/497 合约 + 12/12 后端单测 + 41/41 UIKit 测试全绿）。
  - **`v5.0.8`**（2026-12-31，[Run #52](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52809186509)，构建提交 `0044e7c`，`105.54 MiB` / `110,667,731` bytes，IPA SHA-256 `7C8231C09984173D7FB91718F8612E374C5CABDEEEEA6594A9EC5F833B4E89FD`）：Goutou Sovereign Agent OS 第一弹满载版（隔离 Python 沙盒+AST安全门禁+SVG出图 + 自主写代码造工具 Tool Forge 热注册 MCP + 2 轮工具武装动态多智能体蜂群 + 44pt 顶栏语义 Cursor-Tab 外科 Diff 与共享旧梗幽灵补全 + 本地双射 PII 脱敏还原网关 + 真正的深度做梦与防误报微指纹雷达 + 动态活体目标 DAG + 主 App 原生语音嘴替提词室，488/488 合约 + 11/11 后端单测 + 41/41 UIKit 测试全绿）。
  - **`v5.0.7`**（2026-12-30，[Run #49](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52770507445)，构建提交 `6f6c4a2`，`105.34 MiB` / `110,457,938` bytes，IPA SHA-256 `5AE2EDE44B68B5F9B9BF6FA28674872E58739AC22A8750C5D345B2B095F2CAA0`）：Goutou OS Ultra 端云一体全自主智能体键盘（44pt 原位外科 Diff + `async let` 并发 3 专家 + 0.12s 预推演缓存 + 因果胜率/睡眠压缩/目标 DAG/技能锻造/全盘雷达 + 零依赖 MCP 私有大脑后端与 PC Web IDE，434/434 合约 + 6/6 后端单测 + 39/39 UIKit 测试全绿）。
  - **`v5.0.6`**（2026-12-30，[Run #44](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52751727288)，构建提交 `4138ac6`，`105.15 MiB` / `110,253,953` bytes，IPA SHA-256 `C6B7891C8680BBE7C7438EDD29883842DFB331D6B390F0DB234BF81630794E7B`）：Goutou Code 自主智能体键盘 OS（App Group 共享文件系统大脑 + `<5ms` Darwin IPC + 原生多轮 OpenAI `tool_calls` 10 工具循环 + 1:1 数字孪生/去 AI 味双子智能体 + 主 App 大脑 IDE 与 Time-Sensitive 闭环提醒，`AgentCode506Check` 68/68 + 37/37 UIKit 测试全绿）。
  - **`v5.0.5`**（2026-12-30，[Run #42](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52726081028)，构建提交 `cc5a58e`，`104.90 MiB` / `109,995,819` bytes，IPA SHA-256 `09723BA094BE759EC504F28E124E02A8BDE0B8110CF77E23FE2FF2885369B6BD`）：动态描述文件 App Group/共享 Keychain 零硬编码直连 + 2-Hop 自愈 ReAct + 泛化动态硬约束全 5 出口守卫 + 10.4 万词语义共享经历闭环 + 32 组回溯改字与 System 0 上下文提权（`AgentFull505Check` 79/79 + 35/35 UIKit 测试全绿，已在个人自测真机验证双显式证书安装与 App Group/共享 Keychain/高内存限额挂载成功）。
  - **`v5.0.4`**（2026-12-30，[Run #39](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52665157106)，构建提交 `6e38be2`，`104.74 MiB` / `109,823,693` bytes，IPA SHA-256 `D66BE81C1B92011DEF81CB3C26B023376E31145E429C206A17A7BB3598AEECFC`）：键盘原生多步 ReAct 自主智能体 + 第三条路约束求解 + 军师自省纠偏 + 硬约束发前门禁 + 合并 `v5.0.3` 全部私密跟进会话与安全独立配置（`AgentReAct504Check` 54/54 + 33/33 UIKit 模拟器测试全绿）。
  - **`v5.0.2`**（2026-12-30，[Run #35](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52584563207)，构建提交 `00e180e`，`104.49 MiB` / `109,560,781` bytes，IPA SHA-256 `C8B7E182EC2A4E4F707C76865027738EE497FD3273B31D0FBEDDCF034214C832`）：11 里程碑全合一自主键盘 Agent OS + 零机密安全桥接重构（`AgentOS502Check` 91/91 + 23/23 UIKit 测试全绿，含零密钥白名单 `GTB1:` 胶囊、Keychain 密钥迁移、`GoutouFactLedger` DAG 因果撤销、B1–B4 防污染核心、字节安全 SSE 流式候选、System 0 `<5ms` 本地回看纠错与 44pt 单槽仲裁器）。
  - **`v5.0.1`**（2026-12-29，[Run #32](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52508438968)，构建提交 `a84b29e`，`104.03 MiB` / `109,087,588` bytes，IPA SHA-256 `FD017E74A76FD451DC0D052742F1B157317D14B04AAC841C5B037F18F9245735`）：系统级打字输入引擎与手感重构——原生 `setMarkedText` 框内实时拼音预览、`260pt`（44+216）黄金人体工学零跳动、根治高频单字毒化整句的习惯词频分层记账 + `GoutouPinyinTable` 后台异步预热、26 键 2~5 字简拼/混合拼/`<0.35ms` 物理邻键纠错/Viterbi 模糊音/英汉混输、九宫格 `ProSpanCache` 10× 提速与上滑 `2–9` 输数字、双键盘 `hitTest` 零死区 + 顶排气泡零裁切 + 3 段加速连删、120 字展开候选网格（「全部/只看单字」快筛）与 6 套机械键盘 `.wav` 音效。
  - **`v5.0.0`**（2026-12-29，[Run #30](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52499045822)，构建提交 `2fc553e`，`104.01 MiB` / `109,063,256` bytes，IPA SHA-256 `1D3506A2D351A0FC76AC5749DAC38B48D657D8C9FFD259B94068F91C00CD85B7`）：用户授权全面重构狗头 AI Agent 键盘 OS 5.0——视觉直读照片/表情包 + 完整时间戳/撤回/通话感知、键盘零延迟活体副驾驶耳语条/想法变原话/半句续写/待发胶囊、键盘内「私密问军师」独立输入态与 4 标签工作台（`⚡出句/🧠问军师/✍️润色/🎯局势`）、1 秒调教飞轮（`GoutouTasteMemory`）+ 单句两步自博弈 `⚔️预演`、跨屏自动差分真因果闭环 + 跨天剧情时间线 + Self OS + 2 秒现实联网。
  - **`v4.0.16`**（2026-12-28，[Run #28](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52294230015)，构建提交 `5c9bc3d`，`103.84 MiB` / `108,879,165` bytes，SHA-256 `76F1F934C8506EB5F852A0D614E35A7F2A82015DF1ED9B6793E28C5391E844D5`）：2~3 秒极速双通道识屏 + 1440px 实时 OCR + 0.2s 键盘监听、跨厂商 5 档思考强度调节与 HTTP 400 自动降级重试、操作按钮静音/识屏双合一向导。
  - **`v4.0.15`**（2026-12-28，[Run #27](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52289979749)，构建提交 `9d2e51d`，`103.80 MiB` / `108,841,956` bytes，SHA-256 `6653D4E6A82BC63F9A53A9BAD790563BE299970508B07164FB990E11D30A709E`）：真·ReAct 8 工具自主总参谋（`GoutouAgentCommander` / `AgentCommanderView`）、跨全盘联系人主动巡检 + 定时战术任务与 iOS 本地提醒、键盘「润色」页双核对抗压测（模拟她看到这句怎么回）、微信输入框 `//自由指令` 直连与三角色内部审稿协议。
  - **`v4.0.14`**（2026-12-28，[Run #26](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52278541396)，构建提交 `40bb6b1`，`103.62 MiB` / `108,650,350` bytes，SHA-256 `02EA8EBADEB628A7D8AF2290F22689042F9D6FFB52228584D09DEC33419BAB3E`）：全量 LLM 狗头军师自主恋爱智能体大脑（节奏控场/潜台词 X 光/双路径沙盘/三步牵引/朋友圈狙击/邀约 Plan B/跨回合自学）、最新消息绝对锚定 + 实时原声镜像 + 识屏完自动弹出 332pt 多行 6 回复页、九宫格 `.touchDown` 零延迟多段锁音 + 30 万 Pro 词库接入 Viterbi 网格。
  - **`v4.0.13`**（2026-12-28，[Run #25](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52257818307)，构建提交 `568f1bb`，`103.50 MiB` / `108,528,525` bytes，SHA-256 `E76CF8D19E71E8233DEF5789C221DD04B71474F1F884741EFADD49B120276833`）：非重叠单调对数概率联合 Viterbi Lattice 整句解码、候选栏首位去背景填充、按钮池复用 + `weTypeState` 缓存 + 零分配 Pro 二分 + 后台批量频次落盘；同步产出 8 页图文实战说明书 PDF `狗头军师-v4.0.13-全功能实战使用说明书.pdf`。
  - **`v4.0.12`**（2026-12-28，[Run #24](https://github.com/s601168954/goutou-keyboard-ios-v31/actions/runs/52250509670)，构建提交 `66b1653`，`103.49 MiB` / `108,512,529` bytes，SHA-256 `ED1A19639F5D86545FEE01060B450136036753CF57197B49CC54EE3CF6EE6F5F`）：九宫格 53 组单音节抢词治理 + 163 组高频单字置顶、顶栏三态恒定 `38pt` 零跳动、军师工作台重塑、`Set<Unicode.Scalar>` 彻底根治「某人 A」幽灵档案、亲密度指纹防抖锁与完整「行程跟进」卡片。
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
