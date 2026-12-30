import Accelerate
import Foundation

// MARK: - 8 维离线关系情绪雷达结果

struct EmotionRadarDimension: Identifiable {
    let id: String
    let label: String
    let score: Double   // 0.0 ... 1.0
    let hint: String
}

struct OfflineChatDiagnosis {
    let dimensions: [EmotionRadarDimension]
    let overallWarmth: Int
    let myWordCount: Int
    let otherWordCount: Int
    let myQuestionCount: Int
    let otherQuestionCount: Int
    let headline: String
    let tacticalAdvice: String
    let matchedPhrases: [HighEQPhrase]
    let recalledMemories: [VaultMemoryItem]
}

// MARK: - 离线 40,000 词 × 512 维中文语义向量引擎（零拷贝 mmap + Accelerate 加速）

final class GoutouSemanticEngine {

    static let shared = GoutouSemanticEngine()

    private let vocabData: Data?
    private let shards: [Data]
    let vocabCount: Int
    let dimension: Int
    private let shardSize: Int
    private let vocabPayloadOffset: Int

    var isAvailable: Bool { vocabCount > 0 && !shards.isEmpty }
    var totalBinaryBytes: Int {
        (vocabData?.count ?? 0) + shards.reduce(0) { $0 + $1.count }
    }

    private init() {
        let vURL = Bundle.main.url(forResource: "goutou_semantic_vocab", withExtension: "bin")
            ?? Bundle.main.url(forResource: "goutou_semantic_vocab", withExtension: "bin", subdirectory: "Semantic")

        if let vURL,
           let vd = try? Data(contentsOf: vURL, options: .mappedIfSafe),
           vd.count >= 20,
           String(data: vd.subdata(in: 0..<4), encoding: .ascii) == "GTSV" {
            let count = Int(Self.readU32(vd, at: 8))
            let dim = Int(Self.readU32(vd, at: 12))
            let perShard = Int(Self.readU32(vd, at: 16))

            var loadedShards: [Data] = []
            for idx in 1...8 {
                let name = "goutou_semantic_p\(idx)"
                let u = Bundle.main.url(forResource: name, withExtension: "bin")
                    ?? Bundle.main.url(forResource: name, withExtension: "bin", subdirectory: "Semantic")
                if let u, let d = try? Data(contentsOf: u, options: .mappedIfSafe) {
                    loadedShards.append(d)
                } else {
                    break
                }
            }

            if !loadedShards.isEmpty && perShard > 0 {
                self.vocabData = vd
                self.shards = loadedShards
                self.vocabCount = count
                self.dimension = dim
                self.shardSize = perShard
                self.vocabPayloadOffset = 20 + count * 6
            } else {
                self.vocabData = nil
                self.shards = []
                self.vocabCount = 0
                self.dimension = 512
                self.shardSize = 0
                self.vocabPayloadOffset = 0
            }
        } else {
            self.vocabData = nil
            self.shards = []
            self.vocabCount = 0
            self.dimension = 512
            self.shardSize = 0
            self.vocabPayloadOffset = 0
        }
    }

    private static func readU32(_ data: Data, at offset: Int) -> UInt32 {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> UInt32 in
            let b0 = UInt32(raw[offset])
            let b1 = UInt32(raw[offset + 1]) << 8
            let b2 = UInt32(raw[offset + 2]) << 16
            let b3 = UInt32(raw[offset + 3]) << 24
            return b0 | b1 | b2 | b3
        }
    }

    private static func readU16(_ data: Data, at offset: Int) -> UInt16 {
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) -> UInt16 in
            let b0 = UInt16(raw[offset])
            let b1 = UInt16(raw[offset + 1]) << 8
            return b0 | b1
        }
    }

    private func wordAt(_ index: Int) -> String {
        guard let vd = vocabData, index >= 0 && index < vocabCount else { return "" }
        let idxOff = 20 + index * 6
        let rel = Int(Self.readU32(vd, at: idxOff))
        let len = Int(Self.readU16(vd, at: idxOff + 4))
        let start = vocabPayloadOffset + rel
        guard start + len <= vd.count else { return "" }
        return String(data: vd[start..<(start + len)], encoding: .utf8) ?? ""
    }

    private func findIndex(of word: String) -> Int? {
        guard vocabCount > 0 else { return nil }
        var lo = 0
        var hi = vocabCount
        while lo < hi {
            let mid = (lo + hi) >> 1
            let midW = wordAt(mid)
            if midW == word { return mid }
            if midW < word { lo = mid + 1 } else { hi = mid }
        }
        return nil
    }

    private func addVector(at index: Int, weight: Float, into acc: inout [Float]) {
        guard shardSize > 0 else { return }
        let shardIdx = index / shardSize
        guard shardIdx >= 0 && shardIdx < shards.count else { return }
        let shard = shards[shardIdx]
        let localIdx = index % shardSize
        let byteOffset = localIdx * dimension * 2
        let byteEnd = byteOffset + dimension * 2
        guard byteOffset >= 0 && byteEnd <= shard.count else { return }

        let scale = weight / 32767.0
        shard.withUnsafeBytes { raw in
            let ptr = raw.baseAddress!.advanced(by: byteOffset).assumingMemoryBound(to: Int16.self)
            for i in 0..<dimension {
                acc[i] += Float(Int16(littleEndian: ptr[i])) * scale
            }
        }
    }

    /// 将任意中文句子通过最大正向词匹配 + 单字回退编码为 512 维单位语义向量。
    func embed(_ text: String) -> [Float] {
        var acc = [Float](repeating: 0, count: dimension)
        guard isAvailable else { return acc }

        let chars = Array(text.filter { !$0.isWhitespace && !$0.isNewline })
        guard !chars.isEmpty else { return acc }

        var i = 0
        var hits = 0
        while i < chars.count {
            var matched = false
            let maxLen = min(4, chars.count - i)
            var len = maxLen
            while len >= 1 {
                let sub = String(chars[i..<(i + len)])
                if let idx = findIndex(of: sub) {
                    let weight: Float = len >= 2 ? 1.35 : 0.85
                    addVector(at: idx, weight: weight, into: &acc)
                    hits += 1
                    i += len
                    matched = true
                    break
                }
                len -= 1
            }
            if !matched { i += 1 }
        }

        if hits > 0 {
            var sumSq: Float = 0
            vDSP_svesq(acc, 1, &sumSq, vDSP_Length(dimension))
            let norm = sqrt(sumSq)
            if norm > 1e-6 {
                var inv = 1.0 / norm
                vDSP_vsmul(acc, 1, &inv, &acc, 1, vDSP_Length(dimension))
            }
        }
        return acc
    }

    func cosine(_ a: [Float], _ b: [Float]) -> Float {
        guard a.count == dimension, b.count == dimension else { return 0 }
        var dot: Float = 0
        vDSP_dotpr(a, 1, b, 1, &dot, vDSP_Length(dimension))
        return dot
    }

    func similarity(between lhs: String, and rhs: String) -> Float {
        let va = embed(lhs)
        let vb = embed(rhs)
        return cosine(va, vb)
    }

    /// 离线语义召回某位联系人的最相关记忆（如聊到“火锅”自动浮出“她不吃辣”）。
    func rankMemories(_ memories: [VaultMemoryItem], forQuery query: String, limit: Int = 8) -> [VaultMemoryItem] {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !memories.isEmpty else { return Array(memories.prefix(limit)) }
        let qVec = embed(clean)
        let scored = memories.map { item -> (Float, VaultMemoryItem) in
            let sim = cosine(qVec, embed(item.content))
            let lexicalBoost: Float = item.content.localizedCaseInsensitiveContains(clean) ? 0.35 : 0
            let pinBoost: Float = item.isPinned ? 0.08 : 0
            let impBoost: Float = Float(item.importance) * 0.02
            return (sim + lexicalBoost + pinBoost + impBoost, item)
        }
        return scored
            .sorted { $0.0 > $1.0 }
            .prefix(limit)
            .map(\.1)
    }

    /// 离线语义话术检索：输入对方刚发的话，断网也能按语义相似度排序找最贴切的高情商回复！
    func rankPhrases(_ phrases: [HighEQPhrase], forIncoming text: String, limit: Int = 12) -> [HighEQPhrase] {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return Array(phrases.prefix(limit)) }
        let qVec = embed(clean)
        let scored = phrases.map { item -> (Float, HighEQPhrase) in
            let simScene = cosine(qVec, embed(item.scene + " " + item.tip))
            let simReply = cosine(qVec, embed(item.reply))
            let exactBoost: Float = (item.scene.contains(clean) || item.reply.contains(clean) || item.tip.contains(clean)) ? 0.45 : 0
            return (simScene * 0.72 + simReply * 0.28 + exactBoost, item)
        }
        return scored
            .sorted { $0.0 > $1.0 }
            .prefix(limit)
            .map(\.1)
    }

    /// v5.0.5：基于 10.4 万词 512 维离线语义向量，从安全放行的「双方共享经历」中跨周择优召回最相关旧梗。
    /// 严格设最低阈值（默认 0.52），不相关时宁可返回 nil 绝不生硬硬扯旧梗！
    func bestSharedCallback(
        from candidates: [GoutouSharedExperienceCandidate],
        forQuery query: String,
        minScore: Float = 0.52
    ) -> GoutouSharedExperienceCandidate? {
        let clean = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !candidates.isEmpty else { return nil }

        if isAvailable {
            let qVec = embed(clean)
            var best: (Float, GoutouSharedExperienceCandidate)? = nil
            for item in candidates {
                let sim = cosine(qVec, embed(item.summary))
                if sim >= minScore, (best == nil || sim > best!.0) {
                    best = (sim, item)
                }
            }
            if let hit = best { return hit.1 }
        }

        // 离线向量文件缺失时的保守双字重叠兜底（阈值 >= 0.25）
        func bigrams(_ s: String) -> Set<String> {
            let chars = Array(s.filter { !$0.isWhitespace && !$0.isNewline })
            guard chars.count >= 2 else { return [] }
            var set = Set<String>()
            for i in 0..<(chars.count - 1) {
                set.insert(String(chars[i...(i + 1)]))
            }
            return set
        }
        let qBigrams = bigrams(clean)
        guard !qBigrams.isEmpty else { return nil }
        var bestLex: (Float, GoutouSharedExperienceCandidate)? = nil
        for item in candidates {
            let cBigrams = bigrams(item.summary)
            guard !cBigrams.isEmpty else { continue }
            let overlap = Float(qBigrams.intersection(cBigrams).count)
            let denom = Float(min(qBigrams.count, cBigrams.count))
            let ratio = denom > 0 ? (overlap / denom) : 0
            if ratio >= 0.25, (bestLex == nil || ratio > bestLex!.0) {
                bestLex = (ratio, item)
            }
        }
        return bestLex?.1
    }

    // MARK: - 8 维离线关系情绪雷达诊断

    func diagnoseOffline(
        rawTranscript: String,
        person: VaultPerson?
    ) -> OfflineChatDiagnosis {
        let lines = rawTranscript
            .split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        var myText = ""
        var otherText = ""
        var myQ = 0
        var otherQ = 0

        for line in lines {
            let isMe = line.hasPrefix("我:") || line.hasPrefix("我：") || line.hasPrefix("自己:") || line.hasPrefix("自己：")
            let isOther = line.hasPrefix("对方:") || line.hasPrefix("对方：") || line.hasPrefix("她:") || line.hasPrefix("她：") || line.hasPrefix("他:") || line.hasPrefix("他：")
            let body: String
            if let colon = line.firstIndex(where: { $0 == ":" || $0 == "：" }), (isMe || isOther) {
                body = String(line[line.index(after: colon)...]).trimmingCharacters(in: .whitespaces)
            } else {
                body = line
            }
            let qCount = body.filter { $0 == "?" || $0 == "？" || $0 == "吗" || $0 == "呢" }.count
            if isMe {
                myText += " " + body
                myQ += qCount > 0 ? 1 : 0
            } else {
                otherText += " " + body
                otherQ += qCount > 0 ? 1 : 0
            }
        }
        if otherText.isEmpty { otherText = rawTranscript }

        let targetVec = embed(otherText)

        func axisScore(anchor: String, base: Double, weight: Double = 0.55) -> Double {
            let sim = Double(cosine(targetVec, embed(anchor)))
            let mapped = base + sim * weight
            return min(0.96, max(0.16, mapped))
        }

        let warmth = axisScore(anchor: "开心 喜欢 想你 哈哈 太棒了 期待 一起 好的呀 超喜欢", base: 0.48, weight: 0.65)
        let flirt = axisScore(anchor: "想你 晚霞 梦见 心动 脸红 偏爱 秘密 悄悄话 抱抱", base: 0.36, weight: 0.72)
        let probe = axisScore(anchor: "是不是 觉得我怎么样 你对每个人都这样吗 为什么 真的假的 试探", base: 0.38, weight: 0.62)
        let cold = axisScore(anchor: "嗯 哦 好吧 行吧 随便 算了 忙呢 晚点再说 无所谓", base: 0.34, weight: 0.68)
        let anger = axisScore(anchor: "生气 烦死了 委屈 失望 讨厌 吵架 无语 算了 不想说", base: 0.25, weight: 0.72)
        let invite = axisScore(anchor: "周末 有空 一起 吃饭 喝咖啡 看电影 散步 见面 约", base: 0.40, weight: 0.68)
        let trust = axisScore(anchor: "报备 到家 放心 信任 认真 分享 日常 照片 告诉你", base: 0.46, weight: 0.62)

        let myCount = myText.filter { !$0.isWhitespace }.count
        let otherCount = otherText.filter { !$0.isWhitespace }.count
        let balance = (myCount + otherCount) > 0
            ? 1.0 - min(0.7, abs(Double(otherCount - myCount) / Double(max(1, myCount + otherCount))))
            : 0.65

        let initiative = min(0.95, max(0.20, 0.50 + Double(otherCount - myCount) / Double(max(40, myCount + otherCount)) * 0.4 + Double(otherQ) * 0.08))
        let stability = min(0.95, max(0.22, 1.0 - anger * 0.65 - cold * 0.25))
        let quality = min(0.95, max(0.20, balance * 0.55 + warmth * 0.45 - cold * 0.2))

        let dims: [EmotionRadarDimension] = [
            EmotionRadarDimension(id: "warmth", label: "热情度", score: warmth, hint: warmth > 0.65 ? "对方反馈积极" : "情绪偏平缓"),
            EmotionRadarDimension(id: "flirt", label: "暧昧度", score: flirt, hint: flirt > 0.58 ? "存在明显拉近信号" : "偏常规互动"),
            EmotionRadarDimension(id: "initiative", label: "主动权", score: initiative, hint: initiative > 0.55 ? "对方投入度不错" : "需防过度主动"),
            EmotionRadarDimension(id: "probe", label: "试探感", score: probe, hint: probe > 0.55 ? "含潜在试探/测试" : "表达较为直白"),
            EmotionRadarDimension(id: "stability", label: "情绪稳态", score: stability, hint: stability > 0.65 ? "氛围轻松稳定" : "有轻微抵触或波动"),
            EmotionRadarDimension(id: "window", label: "推进窗口", score: invite, hint: invite > 0.58 ? "适合自然轻邀约" : "先铺垫共鸣再邀约"),
            EmotionRadarDimension(id: "trust", label: "安全感", score: trust, hint: trust > 0.58 ? "愿意分享日常细节" : "仍在建立熟悉度"),
            EmotionRadarDimension(id: "quality", label: "回应质量", score: quality, hint: quality > 0.62 ? "双向互动均衡" : "字数节奏略不均"),
        ]

        let overall = Int(round((warmth * 0.26 + flirt * 0.14 + initiative * 0.14 + stability * 0.16 + invite * 0.12 + trust * 0.10 + quality * 0.08) * 100))

        let headline: String
        let advice: String
        if anger > 0.55 {
            headline = "对方情绪有明显抵触或委屈，切忌硬讲道理"
            advice = "先接住情绪、给台阶降温，把「人」和「事」拆开；等对方语气回暖后再轻聊具体安排。"
        } else if cold > 0.58 {
            headline = "回复偏短偏淡，当前不宜连续追问"
            advice = "用幽默轻点破或抛出低压力二选一新话题，保持松弛感与体面节奏，绝不连发三条长文。"
        } else if invite > 0.58 && warmth > 0.58 {
            headline = "窗口已打开！氛围正好适合顺势轻邀约"
            advice = "别问「有没有空」，直接用「周末下午喝杯东西 or 顺路吃个饭」二选一锁定见面，顺便给足安全感。"
        } else if flirt > 0.56 {
            headline = "互动带暧昧张力，适合轻推拉放大心动"
            advice = "接住对方抛来的小信号，用细节赞美 + 轻微留白回应，保持「喜欢你但我不急」的高价值感。"
        } else {
            headline = "整体交流平稳自然，可借共同细节加深记忆点"
            advice = "抓住对方话里的具体名词做延伸，多用感受分享代替查户口式提问，悄悄拉高专属感。"
        }

        let matched = rankPhrases(GoutouPhraseLibrary.allPhrases, forIncoming: otherText, limit: 4)
        let recalled = person.map { rankMemories($0.activeMemories, forQuery: rawTranscript, limit: 5) } ?? []

        return OfflineChatDiagnosis(
            dimensions: dims,
            overallWarmth: min(98, max(25, overall)),
            myWordCount: myCount,
            otherWordCount: otherCount,
            myQuestionCount: myQ,
            otherQuestionCount: otherQ,
            headline: headline,
            tacticalAdvice: advice,
            matchedPhrases: matched,
            recalledMemories: recalled
        )
    }
}
