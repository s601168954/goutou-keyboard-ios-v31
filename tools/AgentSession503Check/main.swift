import Foundation

// MARK: - 狗头军师 v5.0.3 键盘单目标会话与有限信号确定性合约验收（纯 Foundation，0 联网）
//
// 编译依赖（5 个文件，零 UIKit / 零外部包）：
//   swiftc -swift-version 5 \
//     Shared/GoutouChatClipboard.swift \
//     Shared/GoutouCognitiveCore.swift \
//     Shared/GoutouAgentOrchestrator.swift \
//     Shared/GoutouAgentSession.swift \
//     tools/AgentSession503Check/main.swift \
//     -o /tmp/agentsession503check && /tmp/agentsession503check

var passedCount = 0
var failedMessages: [String] = []

func check(_ id: String, _ condition: @autoclosure () -> Bool, _ detail: String = "") {
    if condition() {
        passedCount += 1
    } else {
        failedMessages.append("FAIL [\(id)] \(detail)")
    }
}

func me(_ text: String) -> GoutouChatClipboardMessage {
    GoutouChatClipboardMessage(role: .me, text: text)
}

func other(_ text: String) -> GoutouChatClipboardMessage {
    GoutouChatClipboardMessage(role: .other, text: text)
}

func isLowerHex16(_ s: String) -> Bool {
    guard s.count == 16 else { return false }
    for scalar in s.unicodeScalars {
        let v = scalar.value
        let isDigit = (v >= 0x30 && v <= 0x39)
        let isLowerAF = (v >= 0x61 && v <= 0x66)
        if !isDigit && !isLowerAF { return false }
    }
    return true
}

func makeIsolatedDefaults(_ tag: String) -> (UserDefaults, String) {
    let suite = "test.agentsession503.\(tag).\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: suite)!
    defaults.removePersistentDomain(forName: suite)
    return (defaults, suite)
}

// ============================================================================
// S01：Token 确定性、16 位小写十六进制、零原文泄露与 Codable 兼容
// ============================================================================

do {
    let prev = [me("周六七点去吃日料吗？")]
    let curr = [me("周六七点去吃日料吗？"), other("好")]

    let s1 = GTSignalBuilder.make(previous: prev, current: curr, reliable: true, score: 68)
    let s2 = GTSignalBuilder.make(previous: prev, current: curr, reliable: true, score: 68)
    let s3 = GTSignalBuilder.make(previous: prev, current: curr, reliable: true, score: nil)

    check("S01-01",
          isLowerHex16(s1.token) && s1.token == s2.token && s1.token == s3.token,
          "token=\(s1.token) vs \(s2.token) vs \(s3.token)")
    check("S01-02",
          !s1.token.contains("周六") && !s1.token.contains("日料") && !s1.token.contains("好"),
          "token must not contain raw text: \(s1.token)")
    check("S01-03",
          s1.kind == .confirm && s1.reliable && !s1.repeated && s1.score == 68 && s3.score == nil,
          "\(s1) / \(s3)")

    // 分数边界裁剪与不可信不伪造分数
    let highScore = GTSignalBuilder.make(previous: prev, current: curr, reliable: true, score: 135)
    let lowScore = GTSignalBuilder.make(previous: prev, current: curr, reliable: true, score: -12)
    let untrustedScore = GTSignalBuilder.make(previous: prev, current: curr, reliable: false, score: 88)
    check("S01-04",
          highScore.score == 100 && lowScore.score == 0 && untrustedScore.score == nil,
          "high=\(String(describing: highScore.score)) low=\(String(describing: lowScore.score)) untrusted=\(String(describing: untrustedScore.score))")

    // Codable 往返一致且不含原文
    let encoded = try! JSONEncoder().encode(s1)
    let jsonText = String(data: encoded, encoding: .utf8) ?? ""
    let decoded = try! JSONDecoder().decode(GTAgentSignal.self, from: encoded)
    check("S01-05",
          decoded == s1 && encoded.count < 256 && !jsonText.contains("日料"),
          "bytes=\(encoded.count) json=\(jsonText)")
}

// ============================================================================
// S02：多屏重叠去重（复用 GoutouMultiScreenMerger）
// ============================================================================

do {
    let screen1 = [me("周六七点南门见？"), other("好")]

    // 完全重复同屏 -> repeated = true, kind = .none, previous = .confirm, score = nil
    let dup = GTSignalBuilder.make(previous: screen1, current: screen1, reliable: true, score: 70)
    check("S02-01",
          dup.repeated && dup.kind == .none && dup.previous == .confirm && dup.score == nil,
          "\(dup)")

    // 上滑回看旧片段 -> repeated = true
    let scrollUp = GTSignalBuilder.make(
        previous: [me("周六七点南门见？"), other("好"), me("那我订位置")],
        current: [me("周六七点南门见？"), other("好")],
        reliable: true,
        score: 70
    )
    check("S02-02", scrollUp.repeated && scrollUp.kind == .none, "\(scrollUp)")

    // 单条短词重复同屏 -> repeated = true
    let singleDup = GTSignalBuilder.make(previous: [other("好")], current: [other("好")], reliable: true, score: 60)
    check("S02-03", singleDup.repeated && singleDup.kind == .none, "\(singleDup)")

    // 正常跨屏重叠增量：剥离旧的「好」，只评新出现的「换一家」
    let screen2 = [other("好"), me("去甲店？"), other("甲店人太多了，换一家吧")]
    let inc = GTSignalBuilder.make(previous: screen1, current: screen2, reliable: true, score: 72)
    check("S02-04",
          !inc.repeated && inc.kind == .changePlace && inc.previous == .confirm && inc.score == 72,
          "\(inc)")

    // 旧屏的「换一家」留在重叠区，新屏只新增日常闲聊 -> 不重复触发 changePlace！
    let screen3 = [other("甲店人太多了，换一家吧"), me("好我再找两家"), other("今天降温了记得多穿点")]
    let incSmallTalk = GTSignalBuilder.make(previous: screen2, current: screen3, reliable: true, score: 73)
    check("S02-05",
          !incSmallTalk.repeated && incSmallTalk.kind == .none && incSmallTalk.previous == .changePlace,
          "\(incSmallTalk)")
}

// ============================================================================
// S03：无关上下文、不明信息、引用语与不可信 OCR、模型枚举复核
// ============================================================================

do {
    // 日常无关上下文 -> .none
    let casual = GTSignalBuilder.make(
        previous: [],
        current: [me("吃午饭了吗"), other("刚吃完，下午还要开会")],
        reliable: true,
        score: 50
    )
    check("S03-01", casual.kind == .none && !casual.repeated, "\(casual)")

    // 工作消息「好的收到，明天开会」不误判为约会确认
    let workChat = GTSignalBuilder.make(
        previous: [],
        current: [me("方案发你了"), other("好的收到，明天开会")],
        reliable: true,
        score: nil
    )
    check("S03-02", workChat.kind == .none, "\(workChat)")

    // 只有我发的消息（对方未回复）-> .none
    let onlyMe = GTSignalBuilder.make(
        previous: [me("周六晚饭一起吃？")],
        current: [me("周六晚饭一起吃？"), me("我来找店")],
        reliable: true,
        score: nil
    )
    check("S03-03", onlyMe.kind == .none && !onlyMe.repeated, "\(onlyMe)")

    // 引用转述别人说「别再联系我」-> 不误判为 .stop
    let quotedStop = GTSignalBuilder.make(
        previous: [],
        current: [other("她对别人说过“别再联系我”，你听说了吗？")],
        reliable: true,
        score: 55
    )
    check("S03-04", quotedStop.kind == .none, "\(quotedStop)")

    // 模糊取消「那就算了」与含糊回复 -> .unclear
    let vagueCancel = GTSignalBuilder.make(
        previous: [me("周六七点去甲店？")],
        current: [me("周六七点去甲店？"), other("那就算了")],
        reliable: true,
        score: nil
    )
    let ambiguousUm = GTSignalBuilder.make(
        previous: [me("周六晚饭一起吃吗？")],
        current: [me("周六晚饭一起吃吗？"), other("嗯")],
        reliable: true,
        score: nil
    )
    check("S03-05", vagueCancel.kind == .unclear && ambiguousUm.kind == .unclear, "\(vagueCancel) / \(ambiguousUm)")

    // 不可信 OCR -> .unclear 且不伪造分数
    let unreliable = GTSignalBuilder.make(
        previous: [],
        current: [me("周六见？"), other("好")],
        reliable: false,
        score: 90
    )
    check("S03-06", unreliable.kind == .unclear && !unreliable.reliable && unreliable.score == nil, "\(unreliable)")

    // 模型枚举建议受本地停联与引用门禁约束：本地停联不可被模型降级，引用语不可被模型升成停联
    let realStopDowngradeAttempt = GTSignalBuilder.make(
        previous: [],
        current: [other("以后别再联系我了行吗？")],
        reliable: true,
        score: nil,
        modelSuggestedKind: .confirm
    )
    let quotedStopUpgradeAttempt = GTSignalBuilder.make(
        previous: [],
        current: [other("她对别人说过“别再联系我”，你听说了吗？")],
        reliable: true,
        score: nil,
        modelSuggestedKind: .stop
    )
    check("S03-07",
          realStopDowngradeAttempt.kind == .stop && quotedStopUpgradeAttempt.kind == .none,
          "\(realStopDowngradeAttempt) / \(quotedStopUpgradeAttempt)")
}

// ============================================================================
// S04：空身份隔离（无明确身份不展示旧人、不持久化、切出即清空）
// ============================================================================

do {
    let (defaults, suite) = makeIsolatedDefaults("s04")
    defer { defaults.removePersistentDomain(forName: suite) }

    let personA = UUID()
    let personB = UUID()
    var session = GTGoalSession(defaults: defaults)

    // 初始空身份
    check("S04-01", session.card == nil && !session.suppressReplies, "initial unbound must be empty")

    // 空身份下 propose / observe(.confirm) 均不落盘也不产卡
    session.propose("帮我跟进周六的晚饭")
    let confirmSig = GTSignalBuilder.make(previous: [], current: [me("周六见？"), other("好")], reliable: true, score: 65)
    session.observe(confirmSig)
    check("S04-02", session.card == nil && !session.suppressReplies, "unbound propose/observe must stay nil")

    // 绑定 personA 不应继承之前空身份时的提案
    session.bind(personA)
    check("S04-03", session.card == nil, "personA must not inherit unbound proposal")

    // personA 建立目标后切到空身份 bind(nil) -> 绝不泄漏 personA 卡片
    session.propose("帮我跟进周六的晚饭，我来找店")
    session.perform(.accept)
    check("S04-04", session.card != nil, "personA accepted goal should show card")
    session.bind(nil)
    check("S04-05", session.card == nil && !session.suppressReplies, "bind(nil) must hide personA card")

    // 空身份下收到明确停联：本轮临时抑制但不落盘，切到 personB 后不串染
    let stopSig = GTSignalBuilder.make(previous: [], current: [other("以后别再联系我了")], reliable: true, score: nil)
    session.observe(stopSig)
    check("S04-06", session.suppressReplies && session.card == nil, "unbound stop suppresses in-memory only")
    session.bind(personB)
    check("S04-07", !session.suppressReplies && session.card == nil, "personB must stay unaffected")
}

// ============================================================================
// S05：同名联系人 UUID 强隔离 + 按人仅一件目标与显式替换
// ============================================================================

do {
    let (defaults, suite) = makeIsolatedDefaults("s05")
    defer { defaults.removePersistentDomain(forName: suite) }

    // 两个同名联系人，仅靠 UUID 严格隔离
    let xiaoxia1 = UUID()
    let xiaoxia2 = UUID()
    var session = GTGoalSession(defaults: defaults)

    session.bind(xiaoxia1)
    session.propose("帮我跟进周六的晚饭，我来找店")
    session.perform(.accept)
    let confirm1 = GTSignalBuilder.make(previous: [], current: [me("周六七点见？"), other("好")], reliable: true, score: 66)
    session.observe(confirm1)
    session.perform(.accept)

    // 切换到同名第二人：完全干净，不串任务
    session.bind(xiaoxia2)
    check("S05-01", session.card == nil && !session.suppressReplies, "second UUID must be isolated")

    session.propose("帮我跟进周日下午看展")
    // 尚未 accept，切回第一人：临时提案不泄漏给第一人
    session.bind(xiaoxia1)
    check("S05-02",
          session.card?.title.contains("已约好") == true && session.card?.change.contains("看展") == false,
          "\(String(describing: session.card))")

    // 第一人已有目标，再 propose 新目标 -> 必须给替换确认，不直接覆盖
    session.propose("帮我跟进下周去爬山")
    let replaceCard = session.card
    check("S05-03",
          replaceCard?.title.contains("换") == true && replaceCard?.actions == [.accept, .undo],
          "\(String(describing: replaceCard))")

    // 撤销替换 -> 回到原「周六晚饭」已约好状态
    session.perform(.undo)
    check("S05-04",
          session.card?.title.contains("已约好") == true && session.card?.title.contains("晚饭") == true,
          "\(String(describing: session.card))")

    // 再次提议并接受替换 -> 变为新目标，且撤销能恢复旧目标
    session.propose("帮我跟进下周去爬山")
    session.perform(.accept)
    check("S05-05",
          session.card?.title.contains("爬山") == true && session.card?.title.contains("正在跟进") == true,
          "\(String(describing: session.card))")
    session.perform(.undo)
    check("S05-06",
          session.card?.title.contains("已约好") == true && session.card?.title.contains("晚饭") == true,
          "\(String(describing: session.card))")
}

// ============================================================================
// S06：临时建议到显式接受、跨启动持久化、持久去重与重复/不明不乱判
// ============================================================================

do {
    let (defaults, suite) = makeIsolatedDefaults("s06")
    defer { defaults.removePersistentDomain(forName: suite) }

    let pid = UUID()
    var session = GTGoalSession(defaults: defaults)
    session.bind(pid)

    // 1. propose 后未 accept：不落盘，且明确把私人目标与微信记录分开
    session.propose("帮我跟进周六的晚饭，我来找店，不想让她再操心")
    let propCard = session.card
    check("S06-01",
          propCard?.actions == [.accept, .undo] && propCard?.basis.contains("不等于微信") == true,
          "\(String(describing: propCard))")

    var reloadedBeforeAccept = GTGoalSession(defaults: defaults)
    reloadedBeforeAccept.bind(pid)
    check("S06-02", reloadedBeforeAccept.card == nil, "unaccepted proposal must not persist")

    // 2. accept 后落盘，重启可恢复
    session.perform(.accept)
    var reloadedAfterAccept = GTGoalSession(defaults: defaults)
    reloadedAfterAccept.bind(pid)
    check("S06-03",
          reloadedAfterAccept.card?.title.contains("正在跟进") == true &&
          reloadedAfterAccept.card?.basis.contains("没有微信记录证实") == true,
          "\(String(describing: reloadedAfterAccept.card))")

    // 3. 收到未受信剪贴板预览信号 -> 仅临时预览，未 accept 前不改变磁盘记录
    let rawConfirm = GTSignalBuilder.make(
        previous: [],
        current: [me("周六七点见？"), other("好")],
        reliable: true,
        score: 70
    )
    let untrustedConfirm = GTAgentSignal(
        kind: rawConfirm.kind,
        token: rawConfirm.token,
        previous: rawConfirm.previous,
        reliable: false,
        repeated: false,
        score: nil
    )
    reloadedAfterAccept.observe(untrustedConfirm)
    check("S06-04",
          reloadedAfterAccept.card?.actions == [.accept, .undo] &&
          reloadedAfterAccept.card?.basis.contains("未受信") == true,
          "\(String(describing: reloadedAfterAccept.card))")

    var reloadedBeforeSigAccept = GTGoalSession(defaults: defaults)
    reloadedBeforeSigAccept.bind(pid)
    check("S06-05",
          reloadedBeforeSigAccept.card?.title.contains("正在跟进") == true,
          "unaccepted signal must not persist: \(String(describing: reloadedBeforeSigAccept.card))")

    // 4. 显式接受信号后持久化 + 跨重启持久去重
    reloadedAfterAccept.perform(.accept)
    var reloadedAfterSigAccept = GTGoalSession(defaults: defaults)
    reloadedAfterSigAccept.bind(pid)
    let settledCard = reloadedAfterSigAccept.card
    check("S06-06",
          settledCard?.title.contains("已约好") == true && settledCard?.actions.contains(.undo) == true,
          "\(String(describing: settledCard))")

    // 跨启动重放同一 token -> 严禁重新弹出待确认预览
    reloadedAfterSigAccept.observe(rawConfirm)
    check("S06-07",
          reloadedAfterSigAccept.card == settledCard,
          "replayed token across restart must be ignored")

    // 同屏重复 / 不明 / 无关信号 -> 不推动状态、不改卡片
    let repSig = GTAgentSignal(kind: .confirm, token: "1111222233334444", previous: .confirm, reliable: true, repeated: true, score: nil)
    let unclearSig = GTAgentSignal(kind: .unclear, token: "5555666677778888", previous: .confirm, reliable: true, repeated: false, score: nil)
    let noneSig = GTAgentSignal(kind: .none, token: "9999aaaabbbbcccc", previous: .confirm, reliable: true, repeated: false, score: nil)
    reloadedAfterSigAccept.observe(repSig)
    reloadedAfterSigAccept.observe(unclearSig)
    reloadedAfterSigAccept.observe(noneSig)
    check("S06-08",
          reloadedAfterSigAccept.card == settledCard,
          "repeated/unclear/none signals must not disturb settled card")
}

// ============================================================================
// S07：换店保留原时间 + 提出改期不等于已确定 + 撤销接受的变更
// ============================================================================

do {
    let (defaults, suite) = makeIsolatedDefaults("s07")
    defer { defaults.removePersistentDomain(forName: suite) }

    let pid = UUID()
    var session = GTGoalSession(defaults: defaults)
    session.bind(pid)
    session.propose("帮我跟进周六的晚饭，我来找店，不想让她再操心")
    session.perform(.accept)

    let screen1 = [me("周六晚七点见？"), other("好")]
    let sigConfirm = GTSignalBuilder.make(previous: [], current: screen1, reliable: true, score: 68)
    session.observe(sigConfirm)
    session.perform(.accept)

    // 换店：只改地点，严格保留原定「周六晚」时间依据
    let screen2 = [other("好"), me("去甲店？"), other("甲店人太多了，换一家吧")]
    let sigPlace = GTSignalBuilder.make(previous: screen1, current: screen2, reliable: true, score: 69)
    session.observe(sigPlace)
    check("S07-01",
          session.card?.title.contains("只换店") == true &&
          session.card?.change.contains("周六晚") == true &&
          session.card?.actions == [.accept, .undo],
          "\(String(describing: session.card))")

    session.perform(.accept)
    let venueCard = session.card
    check("S07-02",
          venueCard?.title.contains("待换店") == true &&
          venueCard?.title.contains("周六晚不变") == true &&
          venueCard?.basis.contains("周六晚") == true,
          "\(String(describing: venueCard))")

    // 撤销已接受的换店 -> 恢复到「已约好」且持久化
    session.perform(.undo)
    var afterUndoPlace = GTGoalSession(defaults: defaults)
    afterUndoPlace.bind(pid)
    check("S07-03",
          afterUndoPlace.card?.title.contains("已约好") == true &&
          afterUndoPlace.card?.change.contains("周六晚") == true,
          "\(String(describing: afterUndoPlace.card))")

    // 提出改期：不等于已确定！
    let screen3 = [me("那周六晚换乙店？"), other("周六不行，周日下午行吗？")]
    let sigReschedule = GTSignalBuilder.make(previous: screen2, current: screen3, reliable: true, score: 64)
    check("S07-04", sigReschedule.kind == .reschedule && !sigReschedule.repeated, "\(sigReschedule)")

    afterUndoPlace.observe(sigReschedule)
    check("S07-05",
          afterUndoPlace.card?.title.contains("还没敲定") == true &&
          afterUndoPlace.card?.actions == [.accept, .undo],
          "\(String(describing: afterUndoPlace.card))")

    afterUndoPlace.perform(.accept)
    check("S07-06",
          afterUndoPlace.card?.title.contains("改期中") == true &&
          afterUndoPlace.card?.change.contains("尚未确定") == true,
          "\(String(describing: afterUndoPlace.card))")

    // 改期后新时间真正获确认 -> 记为已约好，且不回退套用已作废的「周六晚」
    let screen4 = [other("周六不行，周日下午行吗？"), me("周日下午三点我来定店"), other("好呀，到时候见")]
    let sigConfirmNew = GTSignalBuilder.make(previous: screen3, current: screen4, reliable: true, score: 72)
    check("S07-07", sigConfirmNew.kind == .confirm, "\(sigConfirmNew)")
    afterUndoPlace.observe(sigConfirmNew)
    afterUndoPlace.perform(.accept)
    check("S07-08",
          afterUndoPlace.card?.title.contains("已约好") == true &&
          afterUndoPlace.card?.change.contains("周六晚") == false,
          "\(String(describing: afterUndoPlace.card))")
}

// ============================================================================
// S08：婉拒本次计划（不等于停联）vs 明确停联即时抑制（未受信不落盘、普通下屏不解禁）
// ============================================================================

do {
    let (defaults, suite) = makeIsolatedDefaults("s08")
    defer { defaults.removePersistentDomain(forName: suite) }

    let pidDecline = UUID()
    var session = GTGoalSession(defaults: defaults)
    session.bind(pidDecline)
    session.propose("帮我跟进周五晚饭")
    session.perform(.accept)

    // 1. 婉拒本次计划 -> declinePlan，不触发 suppressReplies
    let sigDecline = GTSignalBuilder.make(
        previous: [],
        current: [me("周五晚上一起吃饭？"), other("这次先不去了，这周太累了")],
        reliable: true,
        score: 52
    )
    check("S08-01", sigDecline.kind == .declinePlan, "\(sigDecline)")
    session.observe(sigDecline)
    check("S08-02", !session.suppressReplies && session.card?.title.contains("未停联") == true, "\(String(describing: session.card))")
    session.perform(.accept)
    check("S08-03", !session.suppressReplies && session.card?.title.contains("已搁置") == true, "\(String(describing: session.card))")

    // 2. 未受信剪贴板停联 -> 立即 suppressReplies = true，但绝不擅自落盘
    let pidStop = UUID()
    session.bind(pidStop)
    session.propose("帮我跟进周六看展")
    session.perform(.accept)

    let untrustedStop = GTAgentSignal(
        kind: .stop,
        token: "aaaa0000bbbb1111",
        previous: nil,
        reliable: false,
        repeated: false,
        score: nil
    )
    session.observe(untrustedStop)
    check("S08-04",
          session.suppressReplies &&
          session.card?.title.contains("先停手") == true &&
          session.card?.basis.contains("未受信") == true,
          "\(String(describing: session.card))")

    // 未确认前重载 -> 磁盘里仍是原活动目标、suppressReplies 为 false（未受信未擅自改写）
    var reloadedUntrusted = GTGoalSession(defaults: defaults)
    reloadedUntrusted.bind(pidStop)
    check("S08-05",
          !reloadedUntrusted.suppressReplies && reloadedUntrusted.card?.title.contains("正在跟进") == true,
          "\(String(describing: reloadedUntrusted.card))")

    // 停联期间收到普通下一屏（哪怕是 confirm）-> 绝不静默解禁！
    let nextNormal = GTAgentSignal(kind: .confirm, token: "cccc2222dddd3333", previous: nil, reliable: true, repeated: false, score: 60)
    session.observe(nextNormal)
    check("S08-06", session.suppressReplies, "normal next screen must not silently lift stop suppression")

    // 误判撤销未受信停联 -> 恢复原目标与非抑制态
    session.perform(.undo)
    check("S08-07", !session.suppressReplies && session.card?.title.contains("正在跟进") == true, "undo transient stop restores active goal")

    // 3. 已核实停联 -> 立即抑制 + 确认后持久停联 + 重启后普通下屏不解禁 + 撤销可恢复
    let verifiedStop = GTSignalBuilder.make(
        previous: [],
        current: [other("以后别再联系我了行吗？")],
        reliable: true,
        score: nil
    )
    check("S08-08", verifiedStop.kind == .stop && verifiedStop.reliable, "\(verifiedStop)")
    session.observe(verifiedStop)
    check("S08-09", session.suppressReplies, "verified stop must suppress immediately")
    session.perform(.accept)

    var reloadedStopped = GTGoalSession(defaults: defaults)
    reloadedStopped.bind(pidStop)
    check("S08-10",
          reloadedStopped.suppressReplies && reloadedStopped.card?.title.contains("已停联") == true,
          "\(String(describing: reloadedStopped.card))")

    reloadedStopped.observe(GTAgentSignal(kind: .confirm, token: "eeee4444ffff5555", previous: nil, reliable: true, repeated: false, score: 75))
    check("S08-11", reloadedStopped.suppressReplies, "persisted stop must stay suppressed after ordinary signal")

    reloadedStopped.perform(.undo)
    check("S08-12", !reloadedStopped.suppressReplies && reloadedStopped.card?.title.contains("正在跟进") == true, "undo persisted stop restores prior goal")
}

// ============================================================================
// S09：暂停 / 恢复 / 结束 / 忘记 完整生命周期
// ============================================================================

do {
    let (defaults, suite) = makeIsolatedDefaults("s09")
    defer { defaults.removePersistentDomain(forName: suite) }

    let pid = UUID()
    var session = GTGoalSession(defaults: defaults)
    session.bind(pid)
    session.propose("帮我跟进周六的晚饭，我来找店")
    session.perform(.accept)

    // 先进入「待换店（保留周六晚）」
    let sigPlace = GTSignalBuilder.make(
        previous: [],
        current: [me("周六晚去甲店？"), other("甲店人太多了，换一家吧")],
        reliable: true,
        score: 66
    )
    session.observe(sigPlace)
    session.perform(.accept)

    // 暂停 -> 忽略普通信号 -> 跨启动仍是暂停
    session.perform(.pause)
    let pausedCard = session.card
    check("S09-01",
          pausedCard?.title.contains("已暂停") == true && pausedCard?.actions.contains(.resume) == true,
          "\(String(describing: pausedCard))")
    session.observe(GTAgentSignal(kind: .confirm, token: "1234abcd5678ef01", previous: nil, reliable: true, repeated: false, score: 70))
    check("S09-02", session.card == pausedCard, "paused goal must ignore non-stop signals")

    // 恢复 -> 完整回到暂停前的「待换店 · 周六晚不变」状态
    var reloadedPaused = GTGoalSession(defaults: defaults)
    reloadedPaused.bind(pid)
    reloadedPaused.perform(.resume)
    check("S09-03",
          reloadedPaused.card?.title.contains("待换店") == true &&
          reloadedPaused.card?.title.contains("周六晚不变") == true,
          "\(String(describing: reloadedPaused.card))")

    // 标记完成 -> 不再跟进，重启仍是已完成
    reloadedPaused.perform(.done)
    var reloadedDone = GTGoalSession(defaults: defaults)
    reloadedDone.bind(pid)
    check("S09-04",
          reloadedDone.card?.title.contains("已完成") == true &&
          reloadedDone.card?.actions == [.undo, .forget],
          "\(String(describing: reloadedDone.card))")

    // 忘记 -> 彻底清空，重启也是空
    reloadedDone.perform(.forget)
    var reloadedForgotten = GTGoalSession(defaults: defaults)
    reloadedForgotten.bind(pid)
    check("S09-05",
          reloadedForgotten.card == nil && !reloadedForgotten.suppressReplies,
          "forget must wipe persisted goal")
}

// ============================================================================
// S10：过期场景（超时自动停止推进、不套用旧计划、停联永不自动过期）
// ============================================================================

do {
    let (defaults, suite) = makeIsolatedDefaults("s10")
    defer { defaults.removePersistentDomain(forName: suite) }

    var fakeNow = Date(timeIntervalSince1970: 1_800_000_000)
    let pidExpire = UUID()
    let pidStopForever = UUID()

    var session = GTGoalSession(defaults: defaults, now: { fakeNow })
    session.bind(pidExpire)
    session.propose("帮我跟进周六的晚饭，我来找店")
    session.perform(.accept)

    session.bind(pidStopForever)
    session.observe(GTSignalBuilder.make(previous: [], current: [other("别再联系我了")], reliable: true, score: nil))
    session.perform(.accept)

    // 时间推进 8 天（超过默认 7 天有效期）
    fakeNow = fakeNow.addingTimeInterval(8 * 24 * 3600)

    session.bind(pidExpire)
    let expiredCard = session.card
    check("S10-01",
          expiredCard?.title.contains("已过期") == true && expiredCard?.actions == [.forget],
          "\(String(describing: expiredCard))")

    // 过期后收到普通 confirm 信号 -> 不复活、不推动过期目标
    session.observe(GTAgentSignal(kind: .confirm, token: "fedcba9876543210", previous: nil, reliable: true, repeated: false, score: 75))
    check("S10-02", session.card == expiredCard, "expired goal must not accept normal signal updates")

    // 重载后同样识别为已过期
    var reloadedExpired = GTGoalSession(defaults: defaults, now: { fakeNow })
    reloadedExpired.bind(pidExpire)
    check("S10-03", reloadedExpired.card?.title.contains("已过期") == true, "\(String(describing: reloadedExpired.card))")

    // 过期后允许直接交代新目标（不提示替换旧活目标）
    reloadedExpired.propose("帮我跟进下周喝咖啡")
    check("S10-04",
          reloadedExpired.card?.title.contains("确认一下这个目标") == true &&
          reloadedExpired.card?.actions == [.accept, .undo],
          "\(String(describing: reloadedExpired.card))")
    reloadedExpired.perform(.accept)
    check("S10-05",
          reloadedExpired.card?.title.contains("正在跟进") == true &&
          reloadedExpired.card?.title.contains("喝咖啡") == true,
          "\(String(describing: reloadedExpired.card))")

    // 停联保护即使过去 30 天也不会静默过期解禁
    fakeNow = fakeNow.addingTimeInterval(30 * 24 * 3600)
    reloadedExpired.bind(pidStopForever)
    check("S10-06",
          reloadedExpired.suppressReplies && reloadedExpired.card?.title.contains("已停联") == true,
          "stop contact must never silently expire")
}

print("AgentSession503Check: passed=\(passedCount), failed=\(failedMessages.count)")
if !failedMessages.isEmpty {
    for msg in failedMessages {
        fputs("\(msg)\n", stderr)
    }
    exit(1)
}
