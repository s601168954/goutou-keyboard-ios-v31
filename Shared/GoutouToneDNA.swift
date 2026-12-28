import Foundation

// MARK: - 1. 大语料统计学个人口癖克隆引擎（Tone DNA v2：支持千条真实语料 + 自动挖掘口头禅 + 动态 Few-Shot 检索）

enum GoutouCorpusSource: String, Codable {
    case dialogueTraining = "对话训练"
    case batchImport = "批量导入"
    case ocrMine = "截图自采"
    case keyboardAuto = "打字沉淀"
}

struct GoutouToneDNASample: Codable, Equatable, Identifiable {
    let id: UUID
    let scenario: String
    let incoming: String
    var userReply: String
    var source: GoutouCorpusSource
    var createdAt: Date

    init(
        id: UUID = UUID(),
        scenario: String,
        incoming: String,
        userReply: String,
        source: GoutouCorpusSource = .dialogueTraining,
        createdAt: Date = Date()
    ) {
        self.id = id
        self.scenario = scenario
        self.incoming = incoming
        self.userReply = userReply
        self.source = source
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(UUID.self, forKey: .id)) ?? UUID()
        scenario = (try? c.decode(String.self, forKey: .scenario)) ?? "日常"
        incoming = (try? c.decode(String.self, forKey: .incoming)) ?? ""
        userReply = (try? c.decode(String.self, forKey: .userReply)) ?? ""
        source = (try? c.decode(GoutouCorpusSource.self, forKey: .source)) ?? .dialogueTraining
        createdAt = (try? c.decode(Date.self, forKey: .createdAt)) ?? Date()
    }
}

struct GoutouToneDNA: Codable, Equatable {
    var isEnabled: Bool = true
    var isTrained: Bool = false
    /// 是否允许键盘在日常发送微信时（非密码框）本地静默收集你的真实发送句持续训练口癖
    var autoLearnFromKeyboard: Bool = true
    var avgLength: Int = 14
    var p90Length: Int = 26
    var noPeriodRatio: Int = 80             // 0~100%
    var prefersNoPeriod: Bool = true
    var prefersSpaceSplit: Bool = false
    var prefersMultiBubble: Bool = true
    var laughStyle: String = "哈哈"
    var emojiLevel: String = "低频克制"
    var topEndings: [String] = []           // 真实统计出的句尾助词 Top-6（例如 "吧(24%)"）
    var catchphrases: [String] = []         // 自动 N-gram 挖掘的真实高频口头禅 Top-12
    var forbiddenWords: [String] = ["此外", "综上所述", "首先", "其次", "亲爱的", "宝子", "家人们", "总而言之"]
    var personaSummary: String = ""
    var aiStyleNotes: String = ""           // 可选：AI 深度提炼后的风格备忘
    /// 最多保留 600 条真实个人语料样本（本地纯端侧），推理时按当前语境动态检索最像的 Top-8！
    var corpus: [GoutouToneDNASample] = []
    var updatedAt: Date = Date()

    static let storageKey = "goutou.tone.dna.v2"
    static let maxCorpusCount = 600

    var sampleCount: Int { corpus.count }

    /// 语料成熟度等级（明确告诉用户：8 句只是冷启动，语料越多越以假乱真！）
    var maturityLevel: (level: String, progress: Double, nextHint: String) {
        let n = corpus.count
        switch n {
        case 0..<10:
            return ("Lv.0 未建模 (\(n)句)", Double(n) / 10.0, "先导入聊天记录或聊满 10 句完成冷启动")
        case 10..<50:
            return ("Lv.1 冷启动 (\(n)句)", 0.25 + Double(n - 10) / 40.0 * 0.25, "再喂入 \(50 - n) 句日常原话即可达到「初具神韵」")
        case 50..<150:
            return ("Lv.2 初具神韵 (\(n)句)", 0.50 + Double(n - 50) / 100.0 * 0.25, "再沉淀 \(150 - n) 句（或开键盘自动学习）进入「以假乱真」")
        case 150..<300:
            return ("Lv.3 以假乱真 (\(n)句)", 0.75 + Double(n - 150) / 150.0 * 0.20, "已具备高拟真口癖指纹，继续日常打字向「完全体分身」进化")
        default:
            return ("Lv.4 完全体分身 (\(n)句)", 1.0, "已拥有大规模真实语料库，按语境动态检索本人原话")
        }
    }

    static func load(from defaults: UserDefaults = .standard) -> GoutouToneDNA {
        guard let data = defaults.data(forKey: storageKey),
              let decoded = try? JSONDecoder().decode(GoutouToneDNA.self, from: data)
        else { return GoutouToneDNA() }
        return decoded
    }

    func save(to defaults: UserDefaults = .standard) {
        if let data = try? JSONEncoder().encode(self) {
            defaults.set(data, forKey: Self.storageKey)
        }
    }

    /// 32 轮多维真实场景题库（不再局限于 8 题！用户可无限自由聊、换一批、叠加批量导入和日常打字采集）。
    static let trainingScenarios: [(id: String, title: String, tag: String, incoming: String, hint: String)] = [
        ("greeting1", "下班寒暄", "日常", "刚下班累死了，你在干嘛呀", "按平时回微信的感觉随手打"),
        ("humor1", "接梗调侃", "幽默", "我刚刚出门忘带钥匙被锁外面了笑死", "平时怎么笑怎么损朋友就怎么回"),
        ("flirt1", "被夸接球", "暧昧", "突然发现你今天还挺靠谱的嘛", "自谦、顺杆爬还是反撩？"),
        ("invite1", "周末试探", "邀约", "周末好无聊啊，完全不知道去干嘛", "你会怎么自然抛邀约？"),
        ("empathy1", "委屈吐槽", "安抚", "今天被领导莫名其妙骂了一顿，好委屈", "平时安慰人最自然的说法"),
        ("cold1", "突然冷淡", "边界", "哦", "对方突然只回一个字，你的真实反应"),
        ("refuse1", "婉拒帮忙", "拒绝", "周末能顺便帮我搬个家吗？东西不多", "不想去时你怎么体面推掉"),
        ("night1", "睡前收尾", "晚安", "有点困了，我先睡啦", "平时说晚安的真实写法"),
        ("food1", "吃什么难题", "日常", "晚上吃啥呀完全没头绪", "日常聊吃喝的语气"),
        ("late1", "回复迟了", "松弛", "不好意思刚才在忙现在才看到你消息", "对方晚回你通常怎么接"),
        ("photo1", "对方发自拍", "赞美", "刚换了个新发型，你看看会不会太短了", "你平时怎么夸人不油腻"),
        ("tease2", "被对方调侃", "拉扯", "你回消息怎么这么慢，是不是在跟别人聊呢", "被轻微吃醋/调侃怎么回"),
        ("sick1", "对方不舒服", "关心", "今天好像有点发烧，头晕乎乎的", "关心对方时的真实口吻"),
        ("rain1", "天气闲聊", "日常", "外面突然下好大的雨，你带伞了吗", "生活化短句习惯"),
        ("cancel1", "临时爽约", "边界", "对不起啊今晚临时要加班，可能去不了了", "被放鸽子时你的体面回法"),
        ("conflict1", "小摩擦降温", "冲突", "我觉得你刚刚说话语气有点冲", "被指责语气不好时你怎么化解"),
        ("share1", "分享好玩事", "互动", "刚刚在地铁上看到一只穿西装的小狗哈哈哈哈", "接对方分享欲的写法"),
        ("miss1", "轻度想念", "升温", "好久没见面了感觉你都要把我忘了", "暧昧期怎么自然接住想念"),
        ("money1", "抢着买单", "分寸", "今天这顿饭必须我来请，你上次已经请过了", "推拉买单时的自然说法"),
        ("work1", "职场同事", "职场", "这个方案麻烦今天下班前帮忙看一眼哈", "微信上回复同事/工作的语气"),
        ("gift1", "收到小礼物", "感谢", "路过买了一杯你爱喝的放你桌上了", "表达感谢不生分的话"),
        ("emo1", "深夜内耗", "共情", "感觉最近干什么都不顺，有点想摆烂", "深夜陪聊时的温度与节奏"),
        ("plan1", "确认时间", "邀约", "那咱们周六下午三点还是四点碰面呀", "敲定细节时的利落程度"),
        ("joke1", "废话文学", "玩梗", "你猜我刚刚吃了什么", "平时怎么配合玩梗"),
    ]

    /// 批量解析大段粘贴的聊天记录（支持微信导出格式 / `我：xxx` / 逐行原话，自动去重合并进语料库）。
    static func parseBulkText(_ raw: String, myPrefixHint: String = "我") -> [GoutouToneDNASample] {
        let lines = raw
            .replacingOccurrences(of: "\r\n", with: "\n")
            .components(separatedBy: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var samples: [GoutouToneDNASample] = []
        var lastOpponent = ""

        // 检测是否包含「我：/ 对方：」或「昵称:」格式
        let myPrefixes = [myPrefixHint, "我", "本人", "Me", "me"].filter { !$0.isEmpty }
        let hasSpeakerFormat = lines.contains { line in
            myPrefixes.contains { line.hasPrefix("\($0)：") || line.hasPrefix("\($0):") }
                || line.hasPrefix("对方：") || line.hasPrefix("对方:")
        }

        for line in lines {
            // 跳过时间戳行（例如 2026-12-27 22:10 / 22:15）
            if line.range(of: #"^\d{2,4}[-/年]\d{1,2}[-/月]\d{1,2}"#, options: .regularExpression) != nil { continue }
            if line.range(of: #"^\d{1,2}:\d{2}(:\d{2})?$"#, options: .regularExpression) != nil { continue }
            if line.hasPrefix("[图片]") || line.hasPrefix("[语音]") || line.hasPrefix("[动画表情]") { continue }

            if hasSpeakerFormat {
                if let matched = myPrefixes.first(where: { line.hasPrefix("\($0)：") || line.hasPrefix("\($0):") }) {
                    let body = String(line.dropFirst(matched.count + 1)).trimmingCharacters(in: .whitespacesAndNewlines)
                    if body.count >= 2 && body.count <= 90 {
                        samples.append(GoutouToneDNASample(
                            scenario: "历史对话",
                            incoming: lastOpponent,
                            userReply: body,
                            source: .batchImport
                        ))
                    }
                    lastOpponent = ""
                } else if line.hasPrefix("对方：") || line.hasPrefix("对方:") {
                    lastOpponent = String(line.dropFirst(3)).trimmingCharacters(in: .whitespacesAndNewlines)
                } else if let colonIdx = line.firstIndex(where: { $0 == "：" || $0 == ":" }) {
                    let speaker = String(line[..<colonIdx]).trimmingCharacters(in: .whitespaces)
                    let body = String(line[line.index(after: colonIdx)...]).trimmingCharacters(in: .whitespaces)
                    if !speaker.isEmpty && speaker.count <= 14 {
                        lastOpponent = body
                    }
                }
            } else {
                // 纯「我发过的原话」每行一句批量导入
                if line.count >= 2 && line.count <= 90 {
                    samples.append(GoutouToneDNASample(
                        scenario: "原话导入",
                        incoming: "",
                        userReply: line,
                        source: .batchImport
                    ))
                }
            }
        }
        return samples
    }

    /// 合并新语料（自动去重、限流至 600 条）并重新运行统计学口癖建模！
    mutating func ingest(_ newSamples: [GoutouToneDNASample]) -> Int {
        var existingSet = Set(corpus.map { $0.userReply.trimmingCharacters(in: .whitespacesAndNewlines) })
        var added = 0
        for s in newSamples {
            let clean = s.userReply.trimmingCharacters(in: .whitespacesAndNewlines)
            guard clean.count >= 2, clean.count <= 90 else { continue }
            guard !clean.hasPrefix("GOUTOU-AI/") else { continue }
            guard !existingSet.contains(clean) else { continue }
            existingSet.insert(clean)
            var copy = s
            copy.userReply = clean
            corpus.append(copy)
            added += 1
        }
        if corpus.count > Self.maxCorpusCount {
            corpus = Array(corpus.suffix(Self.maxCorpusCount))
        }
        if !corpus.isEmpty {
            recomputeStatistics()
        }
        return added
    }

    /// 真正的统计学口癖建模（从全部几十～几百条语料中挖出：中位字数/P90/句末助词分布/真实高频 N-gram 口头禅/笑声与标点概率）。
    mutating func recomputeStatistics() {
        let texts = corpus.map { $0.userReply.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !texts.isEmpty else {
            isTrained = false
            return
        }

        let sortedLengths = texts.map(\.count).sorted()
        avgLength = max(5, min(40, sortedLengths[sortedLengths.count / 2]))
        p90Length = max(avgLength + 4, min(60, sortedLengths[Int(Double(sortedLengths.count - 1) * 0.9)]))

        let noPeriodCount = texts.filter { !$0.hasSuffix("。") && !$0.hasSuffix(".") }.count
        noPeriodRatio = Int((Double(noPeriodCount) / Double(texts.count) * 100.0).rounded())
        prefersNoPeriod = noPeriodRatio >= 60

        let spaceSplitCount = texts.filter { $0.contains(" ") && !$0.contains("，") }.count
        prefersSpaceSplit = Double(spaceSplitCount) / Double(texts.count) >= 0.25

        let shortCount = texts.filter { $0.count <= 14 }.count
        prefersMultiBubble = Double(shortCount) / Double(texts.count) >= 0.45

        let joined = texts.joined(separator: "\n")
        let laughCandidates = ["哈哈哈哈", "笑死", "哈哈哈", "哈哈", "hh", "233", "噗", "乐死"]
        let laughFreqs = laughCandidates.map { token -> (String, Int) in
            let count = texts.filter { $0.lowercased().contains(token) }.count
            return (token, count)
        }.filter { $0.1 > 0 }.sorted { $0.1 > $1.1 }
        laughStyle = laughFreqs.first?.0 ?? "哈哈"

        let emojiCount = joined.unicodeScalars.filter { $0.properties.isEmojiPresentation }.count
        let emojiRatio = Double(emojiCount) / Double(texts.count)
        if emojiRatio < 0.08 { emojiLevel = "几乎不用" }
        else if emojiRatio < 0.38 { emojiLevel = "低频克制" }
        else if emojiRatio < 0.90 { emojiLevel = "自然点缀" }
        else { emojiLevel = "丰富活泼" }

        // 1. 统计句尾助词分布
        let endingChars: Set<Character> = ["呀", "啊", "啦", "吧", "呢", "嘛", "呗", "捏", "哦", "哈", "哒", "咯", "喔", "嘞"]
        var endCounts: [String: Int] = [:]
        for t in texts {
            let trimmed = t.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
            if let last = trimmed.last, endingChars.contains(last) {
                endCounts[String(last), default: 0] += 1
            }
        }
        topEndings = endCounts
            .sorted { $0.value > $1.value }
            .prefix(5)
            .map { key, val in
                let pct = max(1, Int((Double(val) / Double(texts.count) * 100.0).rounded()))
                return "\(key)(\(pct)%)"
            }

        // 2. 自动 N-gram 挖掘真实高频 2~3 字个人口头禅（而非仅靠写死列表！）
        let stopNgrams: Set<String> = [
            "的是", "不是", "可以", "这个", "那个", "什么", "怎么", "一个", "没有", "我们", "你们", "他们",
            "自己", "就是", "还是", "觉得", "时候", "因为", "所以", "如果", "虽然", "但是", "现在", "今天", "明天"
        ]
        var ngramCounts: [String: Int] = [:]
        for t in texts {
            let chars = Array(t.filter { !$0.isWhitespace && !$0.isPunctuation })
            guard chars.count >= 2 else { continue }
            var seenInLine = Set<String>()
            for i in 0..<(chars.count - 1) {
                let bi = String(chars[i...i + 1])
                if !stopNgrams.contains(bi) && !seenInLine.contains(bi) {
                    seenInLine.insert(bi)
                    ngramCounts[bi, default: 0] += 1
                }
            }
        }
        let minFreq = texts.count >= 30 ? 3 : 2
        let mined = ngramCounts
            .filter { $0.value >= minFreq }
            .sorted { $0.value > $1.value }
            .prefix(12)
            .map(\.key)
        catchphrases = mined

        let lengthTag = avgLength <= 11 ? "极简短句派" : (avgLength <= 20 ? "松弛中短句" : "细腻表达型")
        let punctTag = prefersNoPeriod ? "省句号(\(noPeriodRatio)%)" : "标点工整"
        personaSummary = "基于 \(texts.count) 条真实语料 · \(lengthTag)(中位\(avgLength)字) · \(punctTag) · 笑声「\(laughStyle)」· Emoji \(emojiLevel)"
        isTrained = true
        updatedAt = Date()
    }

    /// 核心：从几百条真实个人语料库中，按当前聊天的语境/关键词动态召回最贴合的 Top-K 本人原话作为 Few-Shot 范本！
    func retrieveRelevantSamples(for context: String, limit: Int = 8) -> [GoutouToneDNASample] {
        guard !corpus.isEmpty else { return [] }
        let queryChars = Set(context.filter { !$0.isWhitespace && !$0.isPunctuation })

        // 按字符重叠 + 是否有上下文配对（incoming 非空优先级高）打分
        let scored = corpus.map { sample -> (GoutouToneDNASample, Int) in
            var score = sample.incoming.isEmpty ? 1 : 4
            if !queryChars.isEmpty {
                let sampleChars = Set((sample.incoming + sample.userReply + sample.scenario).filter { !$0.isWhitespace && !$0.isPunctuation })
                score += queryChars.intersection(sampleChars).count * 2
            }
            return (sample, score)
        }

        let topMatched = scored
            .sorted { $0.1 > $1.1 }
            .prefix(max(1, limit - 2))
            .map(\.0)

        // 再混入 2 条最近沉淀的新鲜原话，保证紧跟用户最新口癖
        var result = Array(topMatched)
        var seen = Set(result.map(\.userReply))
        for recent in corpus.reversed() where result.count < limit {
            if !seen.contains(recent.userReply) {
                seen.insert(recent.userReply)
                result.append(recent)
            }
        }
        return result
    }

    /// 从当前微信截图的右侧「我发过的绿色气泡」实时镜像本人真实口吻（哪怕用户从未做过任何训练，也能当场复刻说话节奏与直率度！）
    static func liveVoiceMirrorBlock(fromMyRecentMessages myLines: [String]) -> String {
        let cleaned = myLines
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.count >= 2 && $0.count <= 60 }
        guard !cleaned.isEmpty else { return "" }
        let avg = max(3, cleaned.map(\.count).reduce(0, +) / cleaned.count)
        let usesEmoji = cleaned.contains { s in s.unicodeScalars.contains { $0.properties.isEmojiPresentation } }
        let usesTilde = cleaned.contains { $0.contains("～") || $0.contains("~") }
        let usesExclaim = cleaned.contains { $0.contains("！") || $0.contains("!") }
        let samples = cleaned.suffix(5).map { "「\($0)」" }.joined(separator: " / ")
        return """
        【本屏对话中「我」亲口发过的真实原话镜像（最高优先级！生成的回复必须像同一个人下一秒打出来的）】
        - 本人刚发过：\(samples)
        - 实时风格锁定：单句约 \(avg) 字左右；\(usesEmoji ? "可极轻点缀表情" : "本段本人几乎不用表情，回复禁止加 Emoji")；\(usesTilde ? "允许少量波浪号" : "严禁加「～」波浪号")；\(usesExclaim ? "克制感叹号" : "严禁滥用「！」")；语气直率松弛程度必须与上面本人原话无缝一致！
        """
    }

    /// 注入给大模型的「强力去 AI 味真人法典 + 统计口癖特征 + 动态 Few-Shot 原话克隆」指令块！
    func promptInjectionBlock(forContext context: String = "", multiBubbleEnabled: Bool) -> String {
        var lines: [String] = []
        lines.append("【绝对铁律 · 零 AI 味真人微信口语规范（无论是否训练口癖都必须严格遵守！）】")
        lines.append("- 严禁 AI 客服腔/心理咨询师腔/网文男主腔/情感博主腔：禁止出现「确实不容易」「辛苦啦早点休息呀」「听起来好治愈」「感同身受」「你值得」「要不要考虑一下」「其实我觉得」「不过没关系」「这波直接拉满」等塑料套话！")
        lines.append("- 严禁机械对称排比、总结升华、说教讲道理、动辄「哈哈哈哈」开头、满屏「！」「～」「呢/呀/哦」讨好后缀！")
        lines.append("- 真人微信打字铁律：单泡控制在 4~16 字的短口语，像真人单手随手打的微信；句末不加句号「。」；自然省略主语，松弛带一点情绪张力与态度。")
        if isEnabled && isTrained && !corpus.isEmpty {
            lines.append("【用户本人 Tone DNA 统计口癖指纹】")
            lines.append("- 统计画像：\(personaSummary)")
            lines.append("- 句长约束：中位约 \(avgLength) 字，单泡绝不超过 \(p90Length) 字")
            lines.append("- 标点习惯：\(prefersNoPeriod ? "句末不要加句号「。」" : "自然标点")；\(prefersSpaceSplit ? "句内偏好用空格替代逗号" : "自然口语断句")")
            lines.append("- 笑声与表情：笑声优先用「\(laughStyle)」，Emoji 浓度「\(emojiLevel)」")
            if !topEndings.isEmpty {
                lines.append("- 常用句尾语气词分布：\(topEndings.joined(separator: "、"))")
            }
            if !catchphrases.isEmpty {
                lines.append("- 统计挖掘出的本人高频口头禅（适度自然带出，不要每句硬塞）：\(catchphrases.prefix(10).joined(separator: "、"))")
            }
            if !aiStyleNotes.isEmpty {
                lines.append("- 深度风格要点：\(aiStyleNotes)")
            }
        }
        if !forbiddenWords.isEmpty {
            lines.append("- 严禁出现以下禁用词：\(forbiddenWords.joined(separator: "、"))")
        }
        if multiBubbleEnabled {
            lines.append("- 【短句连发模式已开】：需要多句表达时，按真人微信习惯用 ` || ` 拆成 2 句极短气泡（单泡 ≤12 字，例：`刚到家啊 || 回来打算玩几天`），也可以单条极简短句不硬拆。")
        }
        if isEnabled {
            let chosenSamples = retrieveRelevantSamples(for: context, limit: 8)
            if !chosenSamples.isEmpty {
                lines.append("- 【从用户 \(corpus.count) 条真实语料中动态召回的最贴近语境原话（深度复刻说话节奏与用词）】：")
                for s in chosenSamples {
                    if s.incoming.isEmpty {
                        lines.append("  • 本人原话：「\(s.userReply)」")
                    } else {
                        lines.append("  • 对方：「\(s.incoming)」→ 本人：「\(s.userReply)」")
                    }
                }
            }
        }
        return lines.joined(separator: "\n")
    }

    /// 把一条 AI 生成的回复（支持 `||` 或长句）拆分为真人微信多气泡连发数组。
    static func splitIntoBubbles(_ reply: String, enabled: Bool) -> [String] {
        let trimmed = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        if trimmed.contains("||") {
            let parts = trimmed
                .components(separatedBy: "||")
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
            if parts.count >= 2 { return Array(parts.prefix(3)) }
        }
        guard enabled, trimmed.count >= 20 else { return [trimmed] }

        let seps = CharacterSet(charactersIn: "，。？！；,!?\n")
        let rawPieces = trimmed.components(separatedBy: seps)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        guard rawPieces.count >= 2 else { return [trimmed] }

        var bubbles: [String] = []
        var buffer = ""
        for piece in rawPieces {
            if buffer.isEmpty {
                buffer = piece
            } else if buffer.count + piece.count <= 14 {
                buffer += " " + piece
            } else {
                bubbles.append(buffer)
                buffer = piece
            }
        }
        if !buffer.isEmpty { bubbles.append(buffer) }
        return bubbles.count >= 2 ? Array(bubbles.prefix(3)) : [trimmed]
    }
}

// MARK: - 2. 亲密度刻度（0–100°）+ 16 组精细微人设库 + MBTI 16 型攻防指南

enum GoutouIntimacyScale {
    static func label(for value: Int) -> String {
        switch value {
        case ..<25: return "初识克制 (\(value)°)"
        case 25..<50: return "轻松破冰 (\(value)°)"
        case 50..<75: return "暧昧升温 (\(value)°)"
        default: return "热恋直球 (\(value)°)"
        }
    }

    static func instruction(for value: Int) -> String {
        switch value {
        case ..<25:
            return "亲密度 \(value)/100（初识克制阶段）：礼貌松弛、不越界、不开过火玩笑，用低压力细节建立好感。"
        case 25..<50:
            return "亲密度 \(value)/100（破冰熟络阶段）：自然幽默、适度分享生活、给轻松钩子，逐步测试对方反馈。"
        case 50..<75:
            return "亲密度 \(value)/100（暧昧升温阶段）：带轻度拉扯与真诚欣赏、制造专属感与具体低压力邀约，不油腻不讨好。"
        default:
            return "亲密度 \(value)/100（热恋高亲密阶段）：温暖偏爱、坦诚直接表达想念与关心，情绪价值拉满且保持自我节奏。"
        }
    }
}

struct GoutouMicroPersona: Identifiable, Equatable {
    let id: String
    let name: String
    let category: String
    let instruction: String
}

enum GoutouMicroPersonaCatalog {
    static let all: [GoutouMicroPersona] = [
        GoutouMicroPersona(id: "relaxed_eq", name: "松弛高情商", category: "主力", instruction: "松弛自然、情绪稳定、像相处很久的默契好友，绝不端着也不跪舔"),
        GoutouMicroPersona(id: "dry_humor", name: "冷幽默反差", category: "恋爱", instruction: "轻描淡写的反差冷幽默，四两拨千斤化解严肃，克制好笑不油腻"),
        GoutouMicroPersona(id: "hk_tease", name: "港风微拉扯", category: "恋爱", instruction: "带点漫不经心的调侃与进退拉扯，夸人藏半句，留足想象空间"),
        GoutouMicroPersona(id: "warm_direct", name: "温柔直球", category: "恋爱", instruction: "大大方方表达真诚欣赏和喜欢，温和坚定、不扭捏不玩套路"),
        GoutouMicroPersona(id: "tsundere", name: "嘴硬心软", category: "恋爱", instruction: "表面轻微吐槽调侃，落脚点全是实打实的偏爱和照顾"),
        GoutouMicroPersona(id: "high_iq", name: "高智感克制", category: "恋爱", instruction: "言简意赅、视角独到、逻辑清爽，有掌控感与分寸感"),
        GoutouMicroPersona(id: "sweet_spoil", name: "偏爱治愈系", category: "恋爱", instruction: "细腻温柔、第一时间站在对方这边接住情绪，给足安全感"),
        GoutouMicroPersona(id: "anti_cringe", name: "反矫情直给", category: "恋爱", instruction: "不兜圈子、不写小作文、直接戳破尴尬并用轻松语气化解"),
        GoutouMicroPersona(id: "social_ice", name: "社恐破冰王", category: "社交", instruction: "低压力现场取材开场，只提一个好接的小点，绝不查户口"),
        GoutouMicroPersona(id: "banter", name: "互怼损友", category: "社交", instruction: "轻松接梗互怼，嘴上不饶人但绝不戳痛处，越聊越上头"),
        GoutouMicroPersona(id: "boundary", name: "体面护边界", category: "边界", instruction: "态度温和但立场坚定，不解释不内疚，优雅拒绝不合理要求"),
        GoutouMicroPersona(id: "calm_repair", name: "冷静灭火器", category: "边界", instruction: "吵架时先降温停火、先认可感受再谈事实，绝不翻旧账"),
        GoutouMicroPersona(id: "work_pro", name: "高情商职场", category: "职场", instruction: "结论先行、留有余地、既推进事情又给足对方台阶"),
        GoutouMicroPersona(id: "boss_sync", name: "向上管理", category: "职场", instruction: "汇报带备选方案与时间节点，展现可靠与主动思考"),
        GoutouMicroPersona(id: "polite_deflect", name: "优雅推活", category: "职场", instruction: "先肯定需求价值，再透明展示当前排期让对方定优先级"),
        GoutouMicroPersona(id: "client_win", name: "客户破冰", category: "职场", instruction: "专业亲和、适度赞美细节、自然推进合作共识"),
    ]

    static func instruction(for nameOrID: String) -> String {
        if let hit = all.first(where: { $0.name == nameOrID || $0.id == nameOrID }) {
            return "\(hit.name)：\(hit.instruction)"
        }
        return nameOrID
    }
}

enum GoutouMBTIGuide {
    static let allTypes = [
        "未知", "INFP", "INFJ", "ENFP", "ENTP", "INTJ", "INTP", "ENFJ", "ENTJ",
        "ISFJ", "ISTJ", "ESFJ", "ESTJ", "ISFP", "ISTP", "ESFP", "ESTP"
    ]

    static func strategy(for mbti: String) -> String {
        switch mbti.uppercased() {
        case "INFP": return "对方是 INFP：极看重真诚与情绪共鸣，忌敷衍和功利说教，多共情细节与内心感受。"
        case "INFJ": return "对方是 INFJ：洞察力强、讨厌虚伪套路，少用油腻情话，聊深度观点并保持言行一致。"
        case "ENFP": return "对方是 ENFP：喜欢新鲜感与正向回应，接住 TA 的跳跃脑洞，保持热情轻快节奏。"
        case "ENTP": return "对方是 ENTP：爱智力交锋与幽默反差，别太玻璃心，适当机智反驳会大幅加分。"
        case "INTJ": return "对方是 INTJ：讨厌废话和情绪勒索，直给重点、尊重独立空间，展现靠谱和主见。"
        case "INTP": return "对方是 INTP：回消息慢不等于冷淡，聊有趣话题/知识切口，给低压力回应空间。"
        case "ENFJ": return "对方是 ENFJ：习惯照顾别人情绪，别只单方面索取，主动认可 TA 的付出并回馈温暖。"
        case "ENTJ": return "对方是 ENTJ：慕强且重效率，沟通利落不拖泥带水，邀约直接给清晰时间方案。"
        case "ISFJ": return "对方是 ISFJ：细腻重细节与安全感，记得 TA 说过的小事、兑现承诺最打动人。"
        case "ISTJ": return "对方是 ISTJ：务实守信，少画大饼多落具体行动，节奏稳步推进不要忽冷忽热。"
        case "ESFJ": return "对方是 ESFJ：重视仪式感与热情反馈，回复别太冷冰冰，多给明确肯定与夸奖。"
        case "ESTJ": return "对方是 ESTJ：爽快直接讲规则，别阴阳怪气猜来猜去，有话直说更受尊重。"
        case "ISFP": return "对方是 ISFP：重氛围感与审美体验，少施压多分享好看好吃的画面，相处舒服第一。"
        case "ISTP": return "对方是 ISTP：话少慢热重边界，别连环催消息，用轻松幽默和共同活动拉近距离。"
        case "ESFP": return "对方是 ESFP：爱热闹与即时快乐，语气活泼有画面感，约会直接抛好玩的具体项目。"
        case "ESTP": return "对方是 ESTP：爱刺激和痛快节奏，互动干脆俏皮、带点挑战感，别写长篇感伤小作文。"
        default: return ""
        }
    }
}
