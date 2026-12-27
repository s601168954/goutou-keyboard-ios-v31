import Foundation

// MARK: - 3. 发前防翻车体检引擎（纯端侧 <2ms，离线可用）

struct GoutouRiskFlag: Equatable, Identifiable {
    let id = UUID()
    let severity: Severity
    let badge: String
    let reason: String

    enum Severity: Int {
        case info = 1
        case warning = 2
        case danger = 3
    }
}

struct GoutouPreSendReport: Equatable {
    let safetyScore: Int           // 0~100，越高越稳
    let simpingIndex: Int          // 舔狗/讨好指数 0~100
    let aggressionIndex: Int       // 情绪上头/攻击指数 0~100
    let aiFlavorIndex: Int         // AI 味/书面味指数 0~100
    let memoryMineHits: [String]   // 撞上的本地记忆雷区
    let flags: [GoutouRiskFlag]
    let timingAdvice: String       // 黄金发送节奏建议

    var headline: String {
        if !memoryMineHits.isEmpty {
            return "🚫 警告：疑似踩中 TA 的记忆雷区！"
        }
        if safetyScore >= 85 {
            return "✅ 稳得很（\(safetyScore)分）· 松弛自然可以直接发"
        } else if safetyScore >= 65 {
            return "⚡ 轻微扣分（\(safetyScore)分）· 建议润色一下更高级"
        } else {
            return "🚨 高翻车风险（\(safetyScore)分）· 强烈建议先改写再发"
        }
    }
}

enum GoutouPreSendGuard {

    private static let simpingPatterns: [(String, Int, String)] = [
        ("求你", 30, "姿态过低，容易让对方感到压力"),
        ("别生气了", 22, "未问清原因先道歉，易落入被动"),
        ("都是我的错", 28, "过度揽责会削弱框架与平等感"),
        ("只要你开心", 26, "讨好味偏重，缺乏自我边界"),
        ("为什么不回", 32, "追问式催回容易引发回避反感"),
        ("在吗", 18, "低信息量试探，建议直接带内容开场"),
        ("回我一下", 28, "催促感明显，建议留出松弛空间"),
        ("我好想你", 14, "若亲密度未到热恋期可能显得用力过猛"),
        ("你是不是讨厌我", 35, "暴露焦虑与不安全感，容易把人推远"),
        ("卑微", 22, "自贬姿态会降低吸引力"),
    ]

    private static let aggressionPatterns: [(String, Int, String)] = [
        ("你总是", 28, "绝对化指责容易激起对方防御"),
        ("你从来不", 30, "翻旧账式表达会升级冲突"),
        ("算了吧", 22, "带赌气撤退感，容易造成冷战误解"),
        ("随便你", 28, "冷暴力信号，不利于问题解决"),
        ("真无语", 24, "情绪化贬损会让沟通直接僵死"),
        ("懒得跟你", 32, "强烈排斥信号，发前建议先冷静十分钟"),
        ("爱回不回", 35, "对抗姿态过强，若不想彻底翻脸请改写"),
        ("有病", 40, "人身攻击会造成不可逆信任损伤"),
    ]

    private static let aiFlavorPatterns: [(String, Int, String)] = [
        ("综上所述", 35, "典型 AI 论文腔，一眼露馅"),
        ("此外", 25, "书面连接词，微信聊天太生硬"),
        ("首先", 22, "分点汇报感太重，不像真人聊天"),
        ("其次", 22, "书面结构词，建议改成口语短句"),
        ("总而言之", 30, "说教感明显"),
        ("亲爱的", 18, "略显油腻或客服腔"),
        ("宝子", 16, "泛滥网络套话，缺乏专属感"),
        ("愿你", 22, "鸡汤祝语味太重"),
        ("！！", 15, "感叹号连发情绪外溢，略显用力"),
    ]

    private static let mineKeywords = ["讨厌", "过敏", "雷区", "忌讳", "别提", "不喜欢", "反感", "害怕", "忌口", "不吃"]

    static func inspect(
        draft: String,
        memories: [String] = [],
        intimacy: Int = 50
    ) -> GoutouPreSendReport {
        let text = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else {
            return GoutouPreSendReport(
                safetyScore: 100,
                simpingIndex: 0,
                aggressionIndex: 0,
                aiFlavorIndex: 0,
                memoryMineHits: [],
                flags: [],
                timingAdvice: "先在微信输入框打一句草稿，点体检帮你防翻车"
            )
        }

        var simping = 0
        var aggression = 0
        var aiFlavor = 0
        var flags: [GoutouRiskFlag] = []

        for (kw, weight, reason) in simpingPatterns where text.contains(kw) {
            if kw == "我好想你" && intimacy >= 75 { continue }
            simping += weight
            flags.append(GoutouRiskFlag(severity: weight >= 28 ? .danger : .warning, badge: "偏讨好「\(kw)」", reason: reason))
        }

        for (kw, weight, reason) in aggressionPatterns where text.contains(kw) {
            aggression += weight
            flags.append(GoutouRiskFlag(severity: weight >= 28 ? .danger : .warning, badge: "情绪上头「\(kw)」", reason: reason))
        }

        for (kw, weight, reason) in aiFlavorPatterns where text.contains(kw) {
            aiFlavor += weight
            flags.append(GoutouRiskFlag(severity: .warning, badge: "AI书面味「\(kw)」", reason: reason))
        }

        if text.count >= 55 {
            aiFlavor += 25
            flags.append(GoutouRiskFlag(severity: .warning, badge: "小作文过长(\(text.count)字)", reason: "微信单条太长像发论文，建议开启「短句连发」拆成 2~3 条"))
        }

        let qCount = text.filter { $0 == "?" || $0 == "？" }.count
        if qCount >= 3 {
            simping += 18
            flags.append(GoutouRiskFlag(severity: .warning, badge: "连环发问(\(qCount)问)", reason: "一次问太多像查户口，每条消息尽量只留 1 个主动作"))
        }

        // 本地记忆雷区实时碰撞检测
        var mineHits: [String] = []
        for mem in memories {
            let isMine = mineKeywords.contains { mem.contains($0) }
            guard isMine else { continue }
            // 提取记忆里的核心名词片段（去掉常见功能词后做 2 字切片重叠检测）
            let cleanMem = mineKeywords.reduce(mem) { $0.replacingOccurrences(of: $1, with: " ") }
            let chars = Array(cleanMem.filter { !$0.isWhitespace && !$0.isPunctuation })
            var hit = false
            if chars.count >= 2 {
                for i in 0..<(chars.count - 1) {
                    let bigram = String(chars[i...i + 1])
                    if !["对方", "自己", "东西", "时候", "觉得", "非常", "特别", "一点"].contains(bigram),
                       text.contains(bigram) {
                        hit = true
                        break
                    }
                }
            }
            if hit {
                mineHits.append(mem)
                flags.insert(GoutouRiskFlag(severity: .danger, badge: "🚫 撞上记忆雷区", reason: "本地档案记着：「\(mem)」"), at: 0)
            }
        }

        simping = min(100, simping)
        aggression = min(100, aggression)
        aiFlavor = min(100, aiFlavor)

        let penalty = Int(Double(simping) * 0.45 + Double(aggression) * 0.55 + Double(aiFlavor) * 0.3) + mineHits.count * 30
        let safety = max(10, min(100, 100 - penalty))

        let timing: String
        if aggression >= 25 {
            timing = "⏱ 检测到情绪偏冲，建议放手机 5 分钟冷静后再发"
        } else if simping >= 25 {
            timing = "⏱ 别秒回显得太急，建议等 3~8 分钟并精简语气再发"
        } else if text.count <= 14 {
            timing = "⏱ 节奏松弛自然，1~3 分钟内顺手发出最舒服"
        } else {
            timing = "⏱ 建议拆成 2 条短句隔 3 秒发出，更有真人打字呼吸感"
        }

        return GoutouPreSendReport(
            safetyScore: safety,
            simpingIndex: simping,
            aggressionIndex: aggression,
            aiFlavorIndex: aiFlavor,
            memoryMineHits: mineHits,
            flags: Array(flags.prefix(5)),
            timingAdvice: timing
        )
    }

    /// 根据聊天对方最后一句话与关系温度，给出「黄金发送时机」建议。
    static func timingAdvice(forIncoming incoming: String, warmth: Int = 70) -> String {
        let lower = incoming.lowercased()
        if lower.contains("难过") || lower.contains("哭") || lower.contains("委屈") || lower.contains("崩") || lower.contains("生病") {
            return "⏱ 对方情绪需要托底 · 建议 1 分钟内及时回复接住"
        }
        if lower.contains("哦") || lower.contains("嗯") || lower.contains("随便") || lower.contains("算了") {
            return "⏱ 对方回应偏冷 · 建议缓 10~20 分钟，保持体面不急追"
        }
        if lower.contains("约") || lower.contains("见面") || lower.contains("吃饭") || lower.contains("周末") {
            return "⏱ 邀约窗口期 · 2~5 分钟内爽快落具体选项最佳"
        }
        if warmth >= 75 {
            return "⏱ 氛围升温期 · 1~3 分钟自然接球，可拆 2 条短句连发"
        }
        return "⏱ 保持松弛节奏 · 3~8 分钟内自然回复，不卑不亢"
    }
}
