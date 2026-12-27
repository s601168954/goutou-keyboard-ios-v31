import Foundation

// MARK: - 1. 双人关系心电图 · 量化投入天平 & 关系 K 线引擎（纯端侧算法，零网络）

struct GoutouECGPoint: Identifiable, Equatable {
    let id = UUID()
    let index: Int
    let label: String
    let warmth: Int          // 0~100
    let myCharRatio: Double  // 0~1
}

struct GoutouRelationshipECGReport: Equatable {
    let personName: String
    let totalMessages: Int
    let myMessagesCount: Int
    let otherMessagesCount: Int
    let myChars: Int
    let otherChars: Int
    let myCharRatio: Double          // 我发字数占比（0.5 最健康）
    let myQuestionCount: Int
    let otherQuestionCount: Int
    let latestWarmth: Int
    let warmthTrendDelta: Int        // 最近走势变化（正=升温，负=降温）
    let stageBadge: String           // 双向奔赴 / 温和升温 / 暧昧拉扯 / 单向内耗预警 / 冷静止损区
    let balanceVerdict: String       // 一句话投入天平判决
    let calibrationInstruction: String // 自动注入键盘 AI 的投入校准指令！
    let points: [GoutouECGPoint]
}

enum GoutouRelationshipECG {

    /// 从某位联系人的历史会话与消息计算完整的「双人关系心电图 + 投入天平报告」。
    static func analyze(
        personName: String,
        sessions: [(date: Date, warmth: Int, messages: [GoutouChatClipboardMessage])]
    ) -> GoutouRelationshipECGReport {
        let chronological = sessions.reversed()
        var totalMyMsgs = 0
        var totalOtherMsgs = 0
        var totalMyChars = 0
        var totalOtherChars = 0
        var myQuestions = 0
        var otherQuestions = 0
        var points: [GoutouECGPoint] = []

        let df = DateFormatter()
        df.dateFormat = "MM/dd"

        for (idx, session) in chronological.enumerated() {
            var sMyChars = 0
            var sOtherChars = 0
            for msg in session.messages {
                let len = msg.text.trimmingCharacters(in: .whitespacesAndNewlines).count
                let hasQ = msg.text.contains("?") || msg.text.contains("？") || msg.text.contains("吗") || msg.text.contains("呢")
                if msg.role == .me {
                    totalMyMsgs += 1
                    totalMyChars += len
                    sMyChars += len
                    if hasQ { myQuestions += 1 }
                } else {
                    totalOtherMsgs += 1
                    totalOtherChars += len
                    sOtherChars += len
                    if hasQ { otherQuestions += 1 }
                }
            }
            let sTotal = max(1, sMyChars + sOtherChars)
            points.append(GoutouECGPoint(
                index: idx + 1,
                label: df.string(from: session.date),
                warmth: session.warmth,
                myCharRatio: Double(sMyChars) / Double(sTotal)
            ))
        }

        let totalChars = max(1, totalMyChars + totalOtherChars)
        let myRatio = (totalMyChars + totalOtherChars == 0) ? 0.5 : Double(totalMyChars) / Double(totalChars)
        let latestWarmth = points.last?.warmth ?? 68
        let prevWarmth = points.count >= 2 ? points[points.count - 2].warmth : latestWarmth
        let delta = latestWarmth - prevWarmth

        let myPct = Int((myRatio * 100).rounded())
        let otherPct = 100 - myPct

        let stageBadge: String
        let verdict: String
        let calibration: String

        if totalMyMsgs + totalOtherMsgs == 0 {
            stageBadge = "待采集数据"
            verdict = "识屏或导入 1 次聊天后，自动生成你和「\(personName)」的双人投入天平与温度 K 线。"
            calibration = ""
        } else if myRatio >= 0.72 {
            stageBadge = "⚠️ 单向内耗预警"
            verdict = "字数投入严重失衡（你 \(myPct)% : TA \(otherPct)%），你在狂写小作文而对方在惜字如金，立刻止损减字！"
            calibration = "【投入天平自动校准：用户近期字数投入严重超标（\(myPct):\(otherPct)），本次回复务必大幅压缩字数（≤12字）、降低热切度、收回主动追问，稳住高价值框架！】"
        } else if myRatio >= 0.60 && latestWarmth < 60 {
            stageBadge = "🧊 冷静止损区"
            verdict = "你的投入偏高（\(myPct)%）且关系温度偏低（\(latestWarmth)分），建议减少主动频率，观察对方是否愿意回流。"
            calibration = "【投入天平自动校准：用户投入略高且氛围偏冷，回复请保持体面简短、不主动追问、给轻松收尾留白。】"
        } else if latestWarmth >= 78 && myRatio >= 0.35 && myRatio <= 0.62 {
            stageBadge = "🔥 双向奔赴"
            verdict = "投入高度平衡（你 \(myPct)% : TA \(otherPct)%）且温度 \(latestWarmth) 分，关系正向共振，非常适合推进线下邀约！"
            calibration = "【投入天平状态：双向奔赴且投入均衡（\(myPct):\(otherPct)），可以大胆真诚表达欣赏并自然推进具体线下见面。】"
        } else if delta >= 5 {
            stageBadge = "📈 温和升温"
            verdict = "关系温度上升 +\(delta) 分，投入比 \(myPct):\(otherPct) 处于健康区间，保持松弛感继续加温。"
            calibration = "【投入天平状态：关系正在升温，保持当前松弛互动节奏，适度埋钩子。】"
        } else {
            stageBadge = "✨ 暧昧拉扯"
            verdict = "投入比 \(myPct):\(otherPct)，当前温度 \(latestWarmth) 分，适合用轻幽默和具体细节试探对方真实意愿。"
            calibration = "【投入天平状态：平稳拉扯期（\(myPct):\(otherPct)），一次只做一个轻动作，看反馈再推进。】"
        }

        return GoutouRelationshipECGReport(
            personName: personName,
            totalMessages: totalMyMsgs + totalOtherMsgs,
            myMessagesCount: totalMyMsgs,
            otherMessagesCount: totalOtherMsgs,
            myChars: totalMyChars,
            otherChars: totalOtherChars,
            myCharRatio: myRatio,
            myQuestionCount: myQuestions,
            otherQuestionCount: otherQuestions,
            latestWarmth: latestWarmth,
            warmthTrendDelta: delta,
            stageBadge: stageBadge,
            balanceVerdict: verdict,
            calibrationInstruction: calibration,
            points: points
        )
    }
}
