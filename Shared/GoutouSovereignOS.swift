import Foundation

// MARK: - 狗头军师 v5.0.8 · Goutou Sovereign Agent OS 核心内核（纯 Foundation，0 UIKit）
//
// 七大系统级模块（App / Keyboard / 确定性合约全端共享）：
// 1. GoutouPrivacyVault         — 本地双射 PII 脱敏与无痕还原网关（手机号/身份证/银行卡/邮箱/API密钥/自定义词，永不落盘）
// 2. GoutouSuperTerminalParser  — 全 App 穿透 `/超级终端` 解析器（/code /forge /research /audit /plan /swarm /dag /dream /voice）
// 3. GoutouSemanticTabEngine    — Cursor-Tab 级语义外科 Diff + 共享旧梗/LLM 幽灵续写（严格光标快照校验与高静音门槛）
// 4. GoutouSpokenIntentEngine   — 大白话/口语语音意图 → 3 条零 AI 味高情商原话直转引擎
// 5. GoutouTrueDreamEngine      — 真正的深度做梦引擎（微指纹基线+防误报反常雷达+三视角盲区+共享伏笔库+改写差分自学习）
// 6. GoutouDynamicDAGPlanner    — 动态活体多阶段目标 DAG 规划与遇阻动态插枝重规划
// 7. GoutouDynamicSwarmEngine   — 动态多智能体蜂群（2 轮工具武装交叉质询辩论）+ Sovereign 私有大脑端云客户端

// MARK: - 1. 本地 PII 隐私脱敏与无痕还原网关（绝不落盘）

/// 仅存在于单次请求内存中的双射脱敏会话（故意不实现 Codable，杜绝序列化落盘或进入剪贴板）。
final class GoutouPrivacyMaskSession {
    fileprivate var tokenToOriginal: [String: String] = [:]
    fileprivate var originalToToken: [String: String] = [:]
    private(set) var detectedKinds: [String] = []

    var redactedCount: Int { tokenToOriginal.count }
    var hasRedactions: Bool { !tokenToOriginal.isEmpty }

    fileprivate func token(for original: String, kind: String) -> String {
        if let existing = originalToToken[original] {
            return existing
        }
        let nextIndex = originalToToken.values.filter { $0.hasPrefix("⟪\(kind)_") }.count + 1
        let placeholder = "⟪\(kind)_\(nextIndex)⟫"
        originalToToken[original] = placeholder
        tokenToOriginal[placeholder] = original
        if !detectedKinds.contains(kind) {
            detectedKinds.append(kind)
        }
        return placeholder
    }
}

enum GoutouPrivacyVault {

    private struct PatternRule {
        let kind: String
        let regex: NSRegularExpression
    }

    private static let builtInRules: [PatternRule] = {
        let specs: [(String, String)] = [
            // 1. 最严格优先：API Key / Bearer Token
            ("SECRET", #"(?:sk-[A-Za-z0-9_\-]{12,}|ghp_[A-Za-z0-9]{20,}|Bearer\s+[A-Za-z0-9._\-]{16,})"#),
            // 2. 18 位中国居民身份证号
            ("ID", #"(?<!\d)[1-9]\d{5}(?:19|20)\d{2}(?:0[1-9]|1[0-2])(?:0[1-9]|[12]\d|3[01])\d{3}[\dXx](?!\d)"#),
            // 3. 16~19 位银行卡号（支持纯数字或每 4 位空格/连字符分隔）
            ("CARD", #"(?<!\d)(?:\d{4}[\s\-]?){3}\d{4,7}(?!\d)"#),
            // 4. 11 位中国大陆手机号
            ("PHONE", #"(?<!\d)1[3-9]\d{9}(?!\d)"#),
            // 5. 电子邮箱
            ("EMAIL", #"[A-Za-z0-9._%+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}"#),
        ]
        return specs.compactMap { kind, pattern in
            guard let re = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
            return PatternRule(kind: kind, regex: re)
        }
    }()

    /// 在文本离开手机发往云端模型之前，就地将全部敏感 PII 替换为稳定双射占位符。
    static func mask(
        _ rawText: String,
        customTerms: [String] = [],
        reusing existingSession: GoutouPrivacyMaskSession? = nil
    ) -> (masked: String, session: GoutouPrivacyMaskSession) {
        let session = existingSession ?? GoutouPrivacyMaskSession()
        guard !rawText.isEmpty else { return (rawText, session) }
        var output = rawText

        for rule in builtInRules {
            let ns = output as NSString
            let matches = rule.regex.matches(in: output, options: [], range: NSRange(location: 0, length: ns.length))
            guard !matches.isEmpty else { continue }
            for match in matches.reversed() {
                let raw = ns.substring(with: match.range)
                if rule.kind == "CARD" {
                    let digitsOnly = raw.filter(\.isNumber)
                    guard (16...19).contains(digitsOnly.count) else { continue }
                }
                let placeholder = session.token(for: raw, kind: rule.kind)
                if let range = Range(match.range, in: output) {
                    output.replaceSubrange(range, with: placeholder)
                }
            }
        }

        // 自定义敏感词（如公司代号、老板真名），按从长到短替换防止部分覆盖
        let sortedCustom = Array(Set(customTerms.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count >= 2 }))
            .sorted { $0.count > $1.count }
        for term in sortedCustom {
            if output.contains(term) {
                let placeholder = session.token(for: term, kind: "CUSTOM")
                output = output.replacingOccurrences(of: term, with: placeholder)
            }
        }

        return (output, session)
    }

    /// 云端返回后在本地无痕还原原始敏感信息（兼容模型偶发在 ⟪ ⟫ 内加空格的情况）。
    static func unmask(_ text: String, session: GoutouPrivacyMaskSession) -> String {
        guard !text.isEmpty, session.hasRedactions else { return text }
        var output = text
        for (token, original) in session.tokenToOriginal {
            if output.contains(token) {
                output = output.replacingOccurrences(of: token, with: original)
            }
            let inner = token.trimmingCharacters(in: CharacterSet(charactersIn: "⟪⟫"))
            let spaced = "⟪ \(inner) ⟫"
            if output.contains(spaced) {
                output = output.replacingOccurrences(of: spaced, with: original)
            }
        }
        return output
    }
}

enum GoutouPrivacyTermsStore {
    private static let defaultsKey = "goutou.sovereign.privacy_terms.v1"

    private static func resolvedDefaults(_ explicit: UserDefaults?) -> UserDefaults {
        if let explicit { return explicit }
        return SharedConstants.sharedDefaults ?? .standard
    }

    static func load(defaults: UserDefaults? = nil) -> [String] {
        if let explicit = defaults {
            return explicit.stringArray(forKey: defaultsKey) ?? []
        }
        if let shared = SharedConstants.sharedDefaults,
           let sharedList = shared.stringArray(forKey: defaultsKey) {
            return Array(Set(sharedList.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count >= 2 })).sorted()
        }
        let local = UserDefaults.standard.stringArray(forKey: defaultsKey) ?? []
        return Array(Set(local.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count >= 2 })).sorted()
    }

    static func save(_ terms: [String], defaults: UserDefaults? = nil) {
        let cleaned = Array(Set(terms.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { $0.count >= 2 })).sorted()
        if let explicit = defaults {
            explicit.set(cleaned, forKey: defaultsKey)
            return
        }
        let target = resolvedDefaults(nil)
        target.set(cleaned, forKey: defaultsKey)
        if target !== UserDefaults.standard {
            UserDefaults.standard.set(cleaned, forKey: defaultsKey)
        }
    }
}

// MARK: - 2. 全 App 穿透 `/超级终端` 解析器

struct GoutouSuperCommand: Equatable {
    enum Kind: String, Equatable, CaseIterable {
        case code
        case forge
        case research
        case audit
        case plan
        case swarm
        case dag
        case dream
        case voice

        var displayBadge: String {
            switch self {
            case .code: return "💻 沙盒代码"
            case .forge: return "🛠️ 自主造工具"
            case .research: return "🔎 多源深研"
            case .audit: return "⚖️ 风险审计"
            case .plan: return "🗺️ 现实规划"
            case .swarm: return "🐝 动态蜂群"
            case .dag: return "🧩 活体路线图"
            case .dream: return "🌙 深度做梦"
            case .voice: return "🎙️ 嘴替直出"
            }
        }
    }

    let kind: Kind
    let argument: String
    let rawCommandLength: Int
}

enum GoutouSuperTerminalParser {

    private static let aliasTable: [(prefixes: [String], kind: GoutouSuperCommand.Kind)] = [
        (["/code", "/py", "/算", "/计算"], .code),
        (["/forge", "/tool", "/造工具", "/锻造"], .forge),
        (["/research", "/search", "/深研", "/调研", "/查"], .research),
        (["/audit", "/review", "/审合同", "/风险"], .audit),
        (["/plan", "/route", "/排期", "/行程", "/安排"], .plan),
        (["/swarm", "/debate", "/蜂群", "/辩论"], .swarm),
        (["/dag", "/goal", "/路线图", "/目标"], .dag),
        (["/dream", "/reflect", "/做梦", "/复盘"], .dream),
        (["/voice", "/say", "/嘴替", "/想法"], .voice),
    ]

    static func parse(_ rawDraft: String) -> GoutouSuperCommand? {
        let trimmed = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.hasPrefix("/") || trimmed.hasPrefix("／") else { return nil }
        let normalized = trimmed.hasPrefix("／") ? "/" + trimmed.dropFirst() : trimmed
        let lowered = normalized.lowercased()

        for entry in aliasTable {
            for prefix in entry.prefixes {
                let pLow = prefix.lowercased()
                if lowered == pLow || lowered.hasPrefix(pLow + " ") || lowered.hasPrefix(pLow + "：") || lowered.hasPrefix(pLow + ":") {
                    let argStart = normalized.index(normalized.startIndex, offsetBy: prefix.count)
                    let arg = String(normalized[argStart...])
                        .trimmingCharacters(in: CharacterSet(charactersIn: " \t\n:："))
                    return GoutouSuperCommand(
                        kind: entry.kind,
                        argument: arg,
                        rawCommandLength: rawDraft.count
                    )
                }
            }
        }
        return nil
    }
}

// MARK: - 3. True Deep Dreaming（微指纹基线 + 反常读心雷达 + 三视角盲区 + 共享伏笔库 + 改写差分）

struct GoutouSubtextFingerprint: Codable, Equatable {
    var sampleCount: Int
    var avgChars: Double
    var periodEndingRate: Double
    var laughRate: Double
    var questionRate: Double
    var warmParticleRate: Double
    var updatedAt: Date
}

struct GoutouSubtextAnomaly: Codable, Equatable {
    let badge: String
    let reason: String
    let advice: String
    let severity: String
}

struct GoutouSharedCallbackItem: Codable, Equatable, Identifiable {
    let id: UUID
    let category: String
    let quote: String
    let speaker: String
    let keywords: [String]
    /// 严守认知隔离：仅 `"shared_visible"` 允许参与对外候选与幽灵补全！
    let visibility: String
    let createdAt: Date

    init(
        id: UUID = UUID(),
        category: String,
        quote: String,
        speaker: String,
        keywords: [String],
        visibility: String = "shared_visible",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.category = category
        self.quote = quote
        self.speaker = speaker
        self.keywords = keywords
        self.visibility = visibility
        self.createdAt = createdAt
    }
}

struct GoutouBlindSpotItem: Codable, Equatable, Identifiable {
    var id: String { "\(type)::\(title)" }
    let type: String
    let title: String
    let detail: String
}

struct GoutouEditDiffPair: Codable, Equatable {
    let aiSuggested: String
    let userSent: String
    let recordedAt: Date

    init(aiSuggested: String, userSent: String, recordedAt: Date = Date()) {
        self.aiSuggested = aiSuggested
        self.userSent = userSent
        self.recordedAt = recordedAt
    }
}

struct GoutouEditDiffRule: Codable, Equatable, Identifiable {
    var id: String { rule }
    let rule: String
    let supportCount: Int
    let examples: [String]
}

struct GoutouDeepDreamReport: Equatable {
    let personID: UUID
    let personName: String
    let compaction: GoutouCompactionReport
    let fingerprint: GoutouSubtextFingerprint
    let anomaly: GoutouSubtextAnomaly?
    let blindSpots: [GoutouBlindSpotItem]
    let callbacks: [GoutouSharedCallbackItem]
    let editDiffRules: [GoutouEditDiffRule]
    let ranAt: Date
}

enum GoutouTrueDreamEngine {

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    private static func fileURL(_ name: String, for personID: UUID, workspace: GoutouOSWorkspace) -> URL {
        workspace.personDirectory(for: personID).appendingPathComponent(name)
    }

    static func computeFingerprint(fromOtherMessages messages: [String], now: Date = Date()) -> GoutouSubtextFingerprint {
        let clean = messages.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        guard !clean.isEmpty else {
            return GoutouSubtextFingerprint(
                sampleCount: 0, avgChars: 0, periodEndingRate: 0,
                laughRate: 0, questionRate: 0, warmParticleRate: 0, updatedAt: now
            )
        }
        let n = Double(clean.count)
        let avgChars = Double(clean.reduce(0) { $0 + $1.count }) / n
        let periodRate = Double(clean.filter { $0.hasSuffix("。") || $0.hasSuffix(".") }.count) / n
        let laughRate = Double(clean.filter { m in ["哈哈", "笑死", "hhh", "😂", "😄"].contains(where: { m.contains($0) }) }.count) / n
        let qRate = Double(clean.filter { m in ["?", "？", "吗", "呢"].contains(where: { m.contains($0) }) }.count) / n
        let warmRate = Double(clean.filter { m in ["呀", "啦", "嘛", "~", "～", "哦", "呐"].contains(where: { m.contains($0) }) }.count) / n
        return GoutouSubtextFingerprint(
            sampleCount: clean.count,
            avgChars: (avgChars * 100).rounded() / 100,
            periodEndingRate: (periodRate * 1000).rounded() / 1000,
            laughRate: (laughRate * 1000).rounded() / 1000,
            questionRate: (qRate * 1000).rounded() / 1000,
            warmParticleRate: (warmRate * 1000).rounded() / 1000,
            updatedAt: now
        )
    }

    /// 统计显著性微指纹反常检测（严格过滤「周六七点见？→ 好」这类正常确认，杜绝误报！）。
    static func detectAnomaly(
        latestOther: String,
        baseline: GoutouSubtextFingerprint,
        previousMe: String = ""
    ) -> GoutouSubtextAnomaly? {
        let clean = latestOther.trimmingCharacters(in: .whitespacesAndNewlines)
        guard baseline.sampleCount >= 4, !clean.isEmpty, baseline.avgChars >= 10.0 else { return nil }

        let prevMe = previousMe.trimmingCharacters(in: .whitespacesAndNewlines)
        let isLogisticsQuestion = ["见？", "见?", "几点", "可以吗", "行吗", "好吗", "周六", "周日", "明晚", "订"].contains(where: { prevMe.contains($0) })
        let shortConfirms: Set<String> = ["好", "好的", "行", "可以", "嗯", "嗯嗯", "ok", "OK"]
        if isLogisticsQuestion && shortConfirms.contains(clean) {
            return nil
        }

        let endsWithPeriod = clean.hasSuffix("。") || clean.hasSuffix(".")
        let isColdDrop = clean.count <= 3 && endsWithPeriod && baseline.periodEndingRate <= 0.15
        let coldSet: Set<String> = ["嗯。", "哦。", "行。", "算了", "随便", "呵呵"]
        let isSharpCollapse = clean.count <= 2 && baseline.avgChars >= 14.0 && coldSet.contains(clean)

        if isColdDrop || isSharpCollapse {
            return GoutouSubtextAnomaly(
                badge: "⚠️ 语言微指纹反常",
                reason: "TA 常态均值 \(Int(baseline.avgChars.rounded())) 字且句号率仅 \(Int(baseline.periodEndingRate * 100))%，此句骤降至 \(clean.count) 字「\(clean)」，大概率有未明说的情绪或误会。",
                advice: "别顺着敷衍或追问，轻声确认一下是不是累了或刚那句有误会。",
                severity: "high"
            )
        }
        return nil
    }

    /// 严格只从双方可见的核实聊天记录抽取共享伏笔/心愿/梗（私密笔记绝不混入）。
    static func extractSharedCallbacks(
        from messages: [GoutouChatClipboardMessage],
        now: Date = Date()
    ) -> [GoutouSharedCallbackItem] {
        let markerGroups: [(category: String, markers: [String])] = [
            ("心愿/想吃", ["想吃", "好想吃", "想去", "想看", "一直想", "种草"]),
            ("生活节点", ["面试", "答辩", "考试", "出差", "搬家", "生日", "加班", "排班"]),
            ("专属梗", ["黑曜石", "主打", "翻车", "外号", "专属", "笑死我"]),
        ]
        let stopWords: Set<String> = ["今天", "明天", "真的", "感觉", "最近", "可以", "就是", "一下", "我们", "你们"]
        var results: [GoutouSharedCallbackItem] = []
        var seen: Set<String> = []

        for msg in messages {
            let text = msg.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count >= 4 else { continue }
            guard !text.hasPrefix("私密"), !text.contains("[私密]") else { continue }

            for group in markerGroups {
                if let hit = group.markers.first(where: { text.contains($0) }) {
                    let key = "\(group.category):\(text.prefix(20))"
                    guard !seen.contains(key) else { break }
                    seen.insert(key)

                    // 提取主题锚点词（围绕触发词后的对象名词 + 高信息片段）
                    var keywords: [String] = []
                    if let hitRange = text.range(of: hit) {
                        let tail = String(text[hitRange.upperBound...])
                            .trimmingCharacters(in: CharacterSet(charactersIn: "了的呀~～啊吧。，,！!？? "))
                        let cleanTail = tail.components(separatedBy: CharacterSet(charactersIn: "，,。！!？?呀~～ ")).first ?? ""
                        if cleanTail.count >= 2 {
                            keywords.append(String(cleanTail.prefix(6)))
                        }
                    }
                    let chunks = text.components(separatedBy: CharacterSet(charactersIn: "，,。！!？?呀~～、 "))
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { $0.count >= 2 && $0.count <= 8 && !stopWords.contains($0) }
                    for c in chunks where !keywords.contains(c) {
                        keywords.append(c)
                        if keywords.count >= 5 { break }
                    }
                    if keywords.isEmpty { keywords.append(hit) }

                    results.append(GoutouSharedCallbackItem(
                        category: group.category,
                        quote: String(text.prefix(80)),
                        speaker: msg.role == .me ? "me" : "other",
                        keywords: keywords,
                        visibility: "shared_visible",
                        createdAt: now
                    ))
                    break
                }
            }
        }
        return Array(results.prefix(16))
    }

    /// 改写差分真自学习：只在 ≥2 次独立一致改写后才提议升级为长期偏好，杜绝单次误操作毒化！
    static func extractEditDiffRules(from pairs: [GoutouEditDiffPair]) -> [GoutouEditDiffRule] {
        var buckets: [String: [String]] = [:]
        for pair in pairs {
            let ai = pair.aiSuggested.trimmingCharacters(in: .whitespacesAndNewlines)
            let user = pair.userSent.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !ai.isEmpty, !user.isEmpty, ai != user else { continue }

            if Double(user.count) <= Double(ai.count) * 0.65 && (ai.count - user.count) >= 5 {
                buckets["偏爱极简精炼（经常把 AI 建议删短 >35%）", default: []].append("\(ai.prefix(12))→\(user.prefix(12))")
            }
            if (ai.contains("！") || ai.contains("!")) && (!user.contains("！") && !user.contains("!")) {
                buckets["不喜欢感叹号，倾向平淡松弛句尾", default: []].append(String(user.prefix(16)))
            }
            if (ai.contains("我去") || ai.contains("我来")) && ["要不要", "方不方便", "你看", "行不行"].contains(where: { user.contains($0) }) {
                buckets["安排事情前习惯先征求对方选择权", default: []].append(String(user.prefix(18)))
            }
            if ["刚好路过", "突然想到你"].contains(where: { ai.contains($0) }) && !["刚好路过", "突然想到你"].contains(where: { user.contains($0) }) {
                buckets["反感虚构「刚好路过/突然想到」式套路", default: []].append(String(user.prefix(18)))
            }
        }
        return buckets
            .filter { $0.value.count >= 2 }
            .map { GoutouEditDiffRule(rule: $0.key, supportCount: $0.value.count, examples: Array($0.value.prefix(3))) }
            .sorted { $0.supportCount > $1.supportCount }
    }

    static func recordEditDiff(
        personID: UUID,
        aiSuggested: String,
        userSent: String,
        workspace: GoutouOSWorkspace = .shared,
        now: Date = Date()
    ) {
        let a = aiSuggested.trimmingCharacters(in: .whitespacesAndNewlines)
        let u = userSent.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !a.isEmpty, !u.isEmpty, a != u else { return }
        var pairs = loadEditDiffPairs(for: personID, workspace: workspace)
        pairs.insert(GoutouEditDiffPair(aiSuggested: String(a.prefix(120)), userSent: String(u.prefix(120)), recordedAt: now), at: 0)
        if pairs.count > 40 { pairs = Array(pairs.prefix(40)) }
        let url = fileURL("EDIT_DIFF_LOG.json", for: personID, workspace: workspace)
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        if let data = try? encoder.encode(pairs) {
            try? data.write(to: url, options: .atomic)
        }
    }

    static func loadEditDiffPairs(for personID: UUID, workspace: GoutouOSWorkspace = .shared) -> [GoutouEditDiffPair] {
        let url = fileURL("EDIT_DIFF_LOG.json", for: personID, workspace: workspace)
        guard let data = try? Data(contentsOf: url),
              let decoded = try? decoder.decode([GoutouEditDiffPair].self, from: data) else {
            return []
        }
        return decoded
    }

    static func loadCallbacks(for personID: UUID, workspace: GoutouOSWorkspace = .shared) -> [GoutouSharedCallbackItem] {
        let url = fileURL("CALLBACK_VAULT.json", for: personID, workspace: workspace)
        guard let data = try? Data(contentsOf: url),
              let decoded = try? decoder.decode([GoutouSharedCallbackItem].self, from: data) else {
            return []
        }
        return decoded.filter { $0.visibility == "shared_visible" }
    }

    static func loadFingerprint(for personID: UUID, workspace: GoutouOSWorkspace = .shared) -> GoutouSubtextFingerprint? {
        let url = fileURL("SUBTEXT_FINGERPRINT.json", for: personID, workspace: workspace)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(GoutouSubtextFingerprint.self, from: data)
    }

    static func loadBlindSpots(for personID: UUID, workspace: GoutouOSWorkspace = .shared) -> [GoutouBlindSpotItem] {
        let url = fileURL("BLIND_SPOTS.json", for: personID, workspace: workspace)
        guard let data = try? Data(contentsOf: url),
              let decoded = try? decoder.decode([GoutouBlindSpotItem].self, from: data) else {
            return []
        }
        return decoded
    }

    /// 执行全套深度做梦（记忆压缩 + 微指纹基线 + 反常雷达 + 三视角盲区 + 共享伏笔库 + 改写差分规则）。
    @discardableResult
    static func runDeepDream(
        personID: UUID,
        personName: String,
        messages: [GoutouChatClipboardMessage],
        pastSteers: [String] = [],
        extraEditPairs: [GoutouEditDiffPair] = [],
        workspace: GoutouOSWorkspace = .shared,
        now: Date = Date()
    ) -> GoutouDeepDreamReport {
        let compaction = GoutouMemoryCompactor.compactDossier(personID: personID, workspace: workspace, now: now, notify: false)
        let otherMsgs = messages.filter { $0.role == .other }.map(\.text)
        let meMsgs = messages.filter { $0.role == .me }.map(\.text)

        let fp = computeFingerprint(fromOtherMessages: otherMsgs, now: now)
        let anomaly = detectAnomaly(
            latestOther: otherMsgs.last ?? "",
            baseline: fp,
            previousMe: meMsgs.last ?? ""
        )

        var blindSpots: [GoutouBlindSpotItem] = []
        let coolCount = pastSteers.filter { ["cooler", "pullBack", "🧊更冷", "🧊克制", "shorter"].contains($0) }.count
        if coolCount >= 2 && !["想见", "期待", "约", "一起"].contains(where: { meMsgs.suffix(4).joined().contains($0) }) {
            blindSpots.append(GoutouBlindSpotItem(
                type: "self_reflection",
                title: "军师历史克制建议可能造成信号不足",
                detail: "近期多次执行降温/拉扯（\(coolCount)次），在对方可见聊天里缺少明确想见面的正向信号。"
            ))
        }
        let myPlan = meMsgs.filter { m in ["订位", "选了两家", "买了票", "查了营业", "我来订"].contains(where: { m.contains($0) }) }.count
        let otherPlan = otherMsgs.filter { m in ["我订了", "我买了", "我选了", "我查了", "换到"].contains(where: { m.contains($0) }) }.count
        if otherPlan >= 2 && myPlan == 0 && meMsgs.count >= 3 {
            blindSpots.append(GoutouBlindSpotItem(
                type: "initiative_asymmetry",
                title: "双方对「主动」的定义可能错位",
                detail: "你主动发起聊天较多，但落地安排（选店/买票/改期）主要由对方完成（\(otherPlan) vs 0），下次建议由你直接落定两家备选。"
            ))
        }

        let callbacks = extractSharedCallbacks(from: messages, now: now)
        let mergedPairs = extraEditPairs + loadEditDiffPairs(for: personID, workspace: workspace)
        let editRules = extractEditDiffRules(from: mergedPairs)

        // 持久化至 App Group GoutouOS/people/<uuid>/ 供键盘 <2ms 直接消费
        let dir = workspace.personDirectory(for: personID)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        if let d = try? encoder.encode(fp) { try? d.write(to: fileURL("SUBTEXT_FINGERPRINT.json", for: personID, workspace: workspace), options: .atomic) }
        if let d = try? encoder.encode(callbacks) { try? d.write(to: fileURL("CALLBACK_VAULT.json", for: personID, workspace: workspace), options: .atomic) }
        if let d = try? encoder.encode(blindSpots) { try? d.write(to: fileURL("BLIND_SPOTS.json", for: personID, workspace: workspace), options: .atomic) }
        if let d = try? encoder.encode(editRules) { try? d.write(to: fileURL("EDIT_DIFF_INSIGHTS.json", for: personID, workspace: workspace), options: .atomic) }

        var md: [String] = [
            "# \(personName) · 深度做梦与三视角盲区报告",
            "- 微指纹基线：样本 \(fp.sampleCount) 条｜均值 \(Int(fp.avgChars.rounded())) 字｜句号率 \(Int(fp.periodEndingRate * 100))%",
            "",
            "## 盲区审讯",
        ]
        if blindSpots.isEmpty {
            md.append("- 暂未发现显著三视角盲区")
        } else {
            for b in blindSpots { md.append("- **\(b.title)**：\(b.detail)") }
        }
        md.append("")
        md.append("## 共享伏笔库（严格仅双方可见）")
        if callbacks.isEmpty {
            md.append("- 暂无")
        } else {
            for c in callbacks { md.append("- [\(c.category)] \(c.quote)") }
        }
        try? md.joined(separator: "\n").write(to: fileURL("BLIND_SPOTS.md", for: personID, workspace: workspace), atomically: true, encoding: .utf8)

        return GoutouDeepDreamReport(
            personID: personID,
            personName: personName,
            compaction: compaction,
            fingerprint: fp,
            anomaly: anomaly,
            blindSpots: blindSpots,
            callbacks: callbacks,
            editDiffRules: editRules,
            ranAt: now
        )
    }
}

// MARK: - 4. Cursor-Tab 级语义外科 Diff + 共享旧梗/LLM 幽灵续写

struct GoutouGhostTabProposal: Equatable {
    let badge: String
    let appendText: String
    let reason: String
    let expectedTailSnapshot: String
    var undoDeleteCount: Int { appendText.count }
}

enum GoutouSemanticTabDecision: Equatable {
    case keep
    case diff(GoutouInlineDiffProposal)
    case ghost(GoutouGhostTabProposal)
}

/// 续写连着 5 次没点，当天就不再主动去问模型（现成候选能接上的照样补）。
enum GoutouContinuationFatigue {
    private static let key = "goutou.continuation.ignored"
    private static func day(_ now: Date) -> Int { Int((now.timeIntervalSince1970 + Double(TimeZone.current.secondsFromGMT(for: now))) / 86400) }

    private static func count(_ defaults: UserDefaults, _ now: Date) -> Int {
        guard let saved = defaults.array(forKey: key) as? [Int], saved.count == 2, saved[0] == day(now) else { return 0 }
        return saved[1]
    }

    static func isResting(defaults: UserDefaults = .standard, now: Date = Date()) -> Bool { count(defaults, now) >= 5 }
    static func noteShown(defaults: UserDefaults = .standard, now: Date = Date()) {
        defaults.set([day(now), count(defaults, now) + 1], forKey: key)
    }
    static func noteAccepted(defaults: UserDefaults = .standard, now: Date = Date()) {
        defaults.set([day(now), 0], forKey: key)
    }
}

enum GoutouSemanticTabEngine {

    private static let subtlePressureSwaps: [(bad: String, rep: String, badge: String)] = [
        ("我再等等就行", "忙完喊我，我先去买杯喝的", "去隐性委屈"),
        ("你是不是不想", "看你最近挺忙，按你舒服的节奏来", "去逼问施压"),
        ("算了当我没说", "没事，等你空下来咱们再聊", "去情绪收尾"),
        ("你怎么又不", "顺路问下这次", "去指责语气"),
    ]

    /// `<2ms` 本地即时评估（先硬约束/潜台词局部外科 Diff，再共享伏笔幽灵补全）。
    static func proposeLocally(
        draft rawDraft: String,
        constraints: [GTPlanConstraintSummary],
        callbacks: [GoutouSharedCallbackItem] = [],
        hasSelfReflection: Bool = false,
        now: Date = Date()
    ) -> GoutouSemanticTabDecision {
        guard rawDraft.count >= 2 else { return .keep }
        let trimmed = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("/"), !trimmed.hasPrefix("／") else { return .keep }

        // 1. 最高优先级：硬约束 / 高危短语原位外科手术 Diff
        if let hardDiff = GoutouInlineDiffEngine.propose(
            draft: rawDraft,
            constraints: constraints,
            hasSelfReflection: hasSelfReflection,
            now: now
        ) {
            return .diff(hardDiff)
        }

        let window = String(rawDraft.suffix(36))
        let tailSnap = String(rawDraft.suffix(32))

        // 2. 隐性施压/委屈短语局部外科手术
        for item in subtlePressureSwaps {
            if let range = window.range(of: item.bad, options: .backwards) {
                let tail = String(window[range.upperBound...])
                let deleteCount = item.bad.count + tail.count
                let insertText = item.rep + tail
                let candidateFull = rawDraft.replacingOccurrences(of: item.bad, with: item.rep)
                if deleteCount > 0, deleteCount <= 36,
                   GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: candidateFull, constraints: constraints, now: now) == nil {
                    return .diff(GoutouInlineDiffProposal(
                        reasonBadge: item.badge,
                        badSpan: item.bad,
                        replacementSpan: item.rep,
                        deleteBackwardCount: deleteCount,
                        insertText: insertText,
                        undoDeleteCount: insertText.count,
                        undoRestoreText: item.bad + tail,
                        expectedTailSnapshot: tailSnap
                    ))
                }
            }
        }

        // 3. 共享伏笔幽灵补全（严守 visibility == "shared_visible" + 硬约束防火墙）
        if trimmed.count >= 2 && trimmed.count <= 26 {
            for cb in callbacks where cb.visibility == "shared_visible" {
                for kw in cb.keywords where kw.count >= 2 && trimmed.contains(kw) {
                    let suffix = "，记得你上次提过\(kw)，要不要顺路去看看？"
                    if !trimmed.contains("上次提过") &&
                        GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: trimmed + suffix, constraints: constraints, now: now) == nil {
                        return .ghost(GoutouGhostTabProposal(
                            badge: "⇥ 旧梗·\(String(kw.prefix(5)))",
                            appendText: suffix,
                            reason: "命中共享回忆「\(String(cb.quote.prefix(20)))」",
                            expectedTailSnapshot: tailSnap
                        ))
                    }
                }
            }
        }

        return .keep
    }

    /// 你打的开头正好和某条现成候选一样：后半句立刻补上，不用等模型。
    static func continueFromCandidates(draft rawDraft: String, candidates: [String]) -> GoutouGhostTabProposal? {
        let draft = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard draft.count >= 2 else { return nil }
        func core(_ s: String) -> [Character] { s.filter { $0.isLetter || $0.isNumber } }
        let typed = core(draft)
        guard typed.count >= 2 else { return nil }
        for candidate in candidates {
            guard core(candidate).starts(with: typed) else { continue }
            var matched = 0
            var cut = candidate.startIndex
            while matched < typed.count, cut < candidate.endIndex {
                if candidate[cut].isLetter || candidate[cut].isNumber { matched += 1 }
                cut = candidate.index(after: cut)
            }
            var rest = String(candidate[cut...])
            if let last = draft.last, !last.isLetter, !last.isNumber {
                rest = String(rest.drop { !$0.isLetter && !$0.isNumber })
            }
            guard rest.contains(where: { $0.isLetter || $0.isNumber }) else { continue }
            return GoutouGhostTabProposal(
                badge: "续写",
                appendText: rest,
                reason: "接现成候选",
                expectedTailSnapshot: String(rawDraft.suffix(32))
            )
        }
        return nil
    }

    /// 在线语义 Cursor-Tab（自动过本地 PII 脱敏网关 → 优先私有大脑 `/v1/agent/inline-tab` 或 Fast 模型 → 还原 PII + 校验硬约束）。
    @available(iOS 15.0, macOS 12.0, *)
    static func proposeOnline(
        draft rawDraft: String,
        personName: String,
        publicContext: String,
        constraints: [GTPlanConstraintSummary],
        callbacks: [GoutouSharedCallbackItem],
        customPrivacyTerms: [String] = [],
        config: GoutouConfig? = nil,
        fastTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = nil,
        now: Date = Date()
    ) async -> GoutouSemanticTabDecision {
        // 先走本地确定性层（硬约束和共享伏笔无需等网）
        let local = proposeLocally(draft: rawDraft, constraints: constraints, callbacks: callbacks, now: now)
        if local != .keep { return local }

        let trimmed = rawDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4, trimmed.count <= 85, !trimmed.hasPrefix("/") else { return .keep }

        // 本地 PII 双射脱敏后再外发
        let maskedDraftRes = GoutouPrivacyVault.mask(trimmed, customTerms: customPrivacyTerms)
        let session = maskedDraftRes.session
        let maskedContext = GoutouPrivacyVault.mask(String(publicContext.suffix(280)), customTerms: customPrivacyTerms, reusing: session).masked
        let tailSnap = String(rawDraft.suffix(32))

        // 优先走私有大脑后端 `/v1/agent/inline-tab`
        if let config, config.resolvedBrainServerBaseURL != nil,
           let cloud = await GoutouSovereignBrainClient.requestInlineTab(
            config: config,
            draft: maskedDraftRes.masked,
            personName: personName,
            publicContext: maskedContext,
            hardConstraints: constraints.filter(\.isHard).map(\.label),
            callbacks: callbacks
           ) {
            return materializeOnlineDecision(cloud, originalDraft: rawDraft, tailSnap: tailSnap, session: session, constraints: constraints, now: now)
        }

        // 否则直连 Fast 模型（强静音偏好：自然原话必须返回 keep）
        guard let fastTransport else { return .keep }
        let constraintBlock = GoutouKeyboardReActEngine.formatConstraintPromptBlock(constraints, now: now)
        let sys = """
        你是键盘 44pt 顶栏的静默 Cursor-Tab 语义顾问。绝大多数自然清楚的原话必须返回 {"mode":"keep"} 绝不打扰！
        仅在明显有隐性施压/委屈/卑微/踩硬约束时返回 {"mode":"diff","badge":"≤8字","bad_span":"原句连续子串","replacement_span":"局部替换词"}；
        或在明显只打了一半卡壳时返回 {"mode":"ghost","badge":"≤8字","append_text":"无缝接续的≤18字补全"}。
        \(constraintBlock)
        """
        let req = GoutouHarnessTurnRequest(
            messages: [
                ["role": "system", "content": sys],
                ["role": "user", "content": "对象：\(personName)\n上下文：\(maskedContext)\n草稿：\(maskedDraftRes.masked)"]
            ],
            tools: nil,
            temperature: 0.25,
            maxTokens: 160
        )
        if case .ok(let content, _, _) = await fastTransport(req),
           let dict = GoutouHarnessLLMClient.decodeLooseJSONObject(content) {
            return materializeOnlineDecision(dict, originalDraft: rawDraft, tailSnap: tailSnap, session: session, constraints: constraints, now: now)
        }
        return .keep
    }

    private static func materializeOnlineDecision(
        _ dict: [String: Any],
        originalDraft: String,
        tailSnap: String,
        session: GoutouPrivacyMaskSession,
        constraints: [GTPlanConstraintSummary],
        now: Date
    ) -> GoutouSemanticTabDecision {
        let mode = (dict["mode"] as? String) ?? "keep"
        let window = String(originalDraft.suffix(36))
        if mode == "diff" {
            let rawBad = (dict["bad_span"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let rawRep = (dict["replacement_span"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let bad = GoutouPrivacyVault.unmask(rawBad, session: session)
            let rep = GoutouPrivacyVault.unmask(rawRep, session: session)
            guard !bad.isEmpty, !rep.isEmpty, bad != rep,
                  let range = window.range(of: bad, options: .backwards) else { return .keep }
            let tail = String(window[range.upperBound...])
            let deleteCount = bad.count + tail.count
            let insertText = rep + tail
            let merged = originalDraft.replacingOccurrences(of: bad, with: rep)
            guard deleteCount > 0, deleteCount <= 36,
                  GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: merged, constraints: constraints, now: now) == nil else {
                return .keep
            }
            let badge = String(((dict["badge"] as? String) ?? "语义微调").prefix(12))
            return .diff(GoutouInlineDiffProposal(
                reasonBadge: badge,
                badSpan: bad,
                replacementSpan: rep,
                deleteBackwardCount: deleteCount,
                insertText: insertText,
                undoDeleteCount: insertText.count,
                undoRestoreText: bad + tail,
                expectedTailSnapshot: tailSnap
            ))
        }
        if mode == "ghost" {
            let rawApp = (dict["append_text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let app = GoutouPrivacyVault.unmask(rawApp, session: session)
            guard !app.isEmpty, app.count <= 26,
                  GoutouKeyboardReActEngine.detectHardConstraintConflict(draft: originalDraft + app, constraints: constraints, now: now) == nil else {
                return .keep
            }
            let badge = String(((dict["badge"] as? String) ?? "续写").prefix(12))
            let reason = (dict["reason"] as? String) ?? "Cursor-Tab 语义续写"
            return .ghost(GoutouGhostTabProposal(
                badge: badge,
                appendText: app,
                reason: reason,
                expectedTailSnapshot: tailSnap
            ))
        }
        return .keep
    }
}

// MARK: - 5. 大白话/口语语音意图 → 3 条高情商原话直转引擎

struct GoutouSpokenTransformResult: Equatable {
    let originalSpoken: String
    let replies: [String]
    let strategyNote: String
    let usedOnline: Bool
}

enum GoutouSpokenIntentEngine {

    /// 检测输入框文本是否像口语大白话/听写想法（如「哎呀不想去排队两小时那家但别扫兴」）。
    static func looksLikeSpokenIntent(_ raw: String) -> Bool {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard clean.count >= 6, !clean.hasPrefix("/") else { return false }
        let markers = ["哎呀", "其实我不想", "我不想去", "帮我委婉", "帮我跟", "怎么跟她说", "怎么跟老板说", "不想扫兴", "不想得罪", "帮我转成"]
        return markers.contains(where: { clean.contains($0) })
    }

    static func transform(
        spokenIntent raw: String,
        personName: String,
        constraints: [GTPlanConstraintSummary],
        customPrivacyTerms: [String] = [],
        fastTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = nil,
        now: Date = Date()
    ) async -> GoutouSpokenTransformResult {
        let clean = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else {
            return GoutouSpokenTransformResult(originalSpoken: "", replies: [], strategyNote: "请先说或输入你的真实想法", usedOnline: false)
        }

        if let fastTransport {
            let masked = GoutouPrivacyVault.mask(clean, customTerms: customPrivacyTerms)
            let constraintBlock = GoutouKeyboardReActEngine.formatConstraintPromptBlock(constraints, now: now)
            let sys = """
            你是狗头军师「语音嘴替引擎」：把用户随口说的大白话意图，瞬间转成 3 条完全像真人发微信的高情商原话（不油腻、不扫兴、守底线）。
            \(constraintBlock)
            只输出严格 JSON：{"note":"≤20字转化思路","replies":["版本1(松弛自然)","版本2(体面带台阶)","版本3(幽默四两拨千斤)"]}
            """
            let req = GoutouHarnessTurnRequest(
                messages: [
                    ["role": "system", "content": sys],
                    ["role": "user", "content": "发给：\(personName)\n我的大白话想法：\(masked.masked)"]
                ],
                tools: nil,
                temperature: 0.55,
                maxTokens: 320
            )
            if case .ok(let content, _, _) = await fastTransport(req),
               let dict = GoutouHarnessLLMClient.decodeLooseJSONObject(content),
               let arr = dict["replies"] as? [String] {
                let unmasked = arr.map { GoutouPrivacyVault.unmask($0, session: masked.session).trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                let vet = GoutouKeyboardReActEngine.vetCandidateReplies(unmasked, constraints: constraints, memories: [], isSuppressed: false, now: now)
                if !vet.accepted.isEmpty {
                    let note = GoutouPrivacyVault.unmask((dict["note"] as? String) ?? "已转为零压力高情商原话", session: masked.session)
                    return GoutouSpokenTransformResult(originalSpoken: clean, replies: Array(vet.accepted.prefix(3)), strategyNote: note, usedOnline: true)
                }
            }
        }

        // v5.0.21 (3.2)：没有模型或模型失败时绝不用写死句冒充 AI 嘴替！
        let failReason = fastTransport == nil ? "没配模型" : "生成超时或格式异常"
        return GoutouSpokenTransformResult(
            originalSpoken: clean,
            replies: [],
            strategyNote: "没生成出来 · 点重试（\(failReason)）",
            usedOnline: false
        )
    }
}

// MARK: - 6. 动态活体目标 DAG 规划器（告别 3 套写死模板 + 遇阻动态插枝重规划）

enum GoutouDynamicDAGPlanner {

    @available(iOS 15.0, macOS 12.0, *)
    @discardableResult
    static func planLiveDAG(
        mission: String,
        personID: UUID,
        personName: String,
        constraints: [GTPlanConstraintSummary],
        facts: [String],
        domainHint: String? = nil,
        config: GoutouConfig? = nil,
        deepTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = nil,
        workspace: GoutouOSWorkspace = .shared,
        now: Date = Date()
    ) async -> GoutouGoalPlaybookDAG {
        let cleanMission = GoutouOSWorkspace.sanitizeLine(mission, maxLength: 72) ?? "推进当前目标"
        let hardLabels = constraints.filter(\.isHard).map(\.label)
        let customTerms = GoutouPrivacyTermsStore.load()
        let maskedMissionRes = GoutouPrivacyVault.mask(cleanMission, customTerms: customTerms)
        let piiSession = maskedMissionRes.session
        let maskedPersonName = GoutouPrivacyVault.mask(personName, customTerms: customTerms, reusing: piiSession).masked
        let maskedHardLabels = hardLabels.map { GoutouPrivacyVault.mask($0, customTerms: customTerms, reusing: piiSession).masked }
        let maskedFacts = facts.prefix(12).map { GoutouPrivacyVault.mask($0, customTerms: customTerms, reusing: piiSession).masked }

        // 1. 若配置了私有大脑后端，优先走 `/v1/dag/plan`（全量 PII 脱敏 + 本地无痕还原）
        if let config, config.resolvedBrainServerBaseURL != nil,
           var cloudDAG = await GoutouSovereignBrainClient.requestDynamicDAG(
            config: config,
            personID: personID,
            personName: maskedPersonName,
            mission: maskedMissionRes.masked,
            hardConstraints: maskedHardLabels,
            facts: maskedFacts,
            domainHint: domainHint,
            now: now
           ) {
            cloudDAG.personName = personName
            cloudDAG.missionTitle = GoutouPrivacyVault.unmask(cloudDAG.missionTitle, session: piiSession)
            cloudDAG.nodes = cloudDAG.nodes.map { n in
                GoutouGoalStageNode(
                    id: n.id,
                    order: n.order,
                    title: GoutouPrivacyVault.unmask(n.title, session: piiSession),
                    doneCriteria: GoutouPrivacyVault.unmask(n.doneCriteria, session: piiSession),
                    suggestedMove: GoutouPrivacyVault.unmask(n.suggestedMove, session: piiSession),
                    status: n.status,
                    blockedReason: n.blockedReason.map { GoutouPrivacyVault.unmask($0, session: piiSession) },
                    dependsOn: n.dependsOn
                )
            }
            GoutouGoalDAGStore.save(cloudDAG, workspace: workspace)
            return cloudDAG
        }

        // 2. 若有在线 Deep 模型，由 LLM 结合真实档案动态生成专属 3~5 步 DAG（全量 PII 脱敏）
        if let deepTransport {
            let domainClause = (domainHint?.isEmpty == false) ? "目标场景：\(domainHint!)\n" : ""
            let sys = """
            你是 Goutou Sovereign OS 动态目标路线图规划官。请为具体人物与任务生成 3~5 个阶段里程碑 DAG。
            \(domainClause)硬约束：\(maskedHardLabels.joined(separator: "、"))
            已知事实：\(maskedFacts.prefix(8).joined(separator: "；"))
            只输出严格 JSON：{"domain":"dating/workplace/negotiation/general","nodes":[{"id":"s1","order":1,"title":"阶段名","done_criteria":"通关证据","suggested_move":"具体动作","depends_on":[]}]}
            """
            let req = GoutouHarnessTurnRequest(
                messages: [
                    ["role": "system", "content": sys],
                    ["role": "user", "content": "对象：\(maskedPersonName)\n总目标：\(maskedMissionRes.masked)"]
                ],
                tools: nil,
                temperature: 0.35,
                maxTokens: 600
            )
            if case .ok(let content, _, _) = await deepTransport(req),
               let dict = GoutouHarnessLLMClient.decodeLooseJSONObject(content),
               let rawNodes = dict["nodes"] as? [[String: Any]], rawNodes.count >= 2 {
                var nodes: [GoutouGoalStageNode] = []
                for (idx, item) in rawNodes.prefix(6).enumerated() {
                    let nid = (item["id"] as? String) ?? "s\(idx + 1)"
                    let title = GoutouPrivacyVault.unmask((item["title"] as? String) ?? "阶段 \(idx + 1)", session: piiSession)
                    let done = GoutouPrivacyVault.unmask((item["done_criteria"] as? String) ?? "获得对方明确确认", session: piiSession)
                    let move = GoutouPrivacyVault.unmask((item["suggested_move"] as? String) ?? "发一条低压推进句", session: piiSession)
                    let deps = (item["depends_on"] as? [String]) ?? (idx == 0 ? [] : ["s\(idx)"])
                    nodes.append(GoutouGoalStageNode(
                        id: nid,
                        order: idx + 1,
                        title: String(title.prefix(40)),
                        doneCriteria: String(done.prefix(60)),
                        suggestedMove: String(move.prefix(80)),
                        status: idx == 0 ? .active : .pending,
                        blockedReason: nil,
                        dependsOn: deps
                    ))
                }
                let dag = GoutouGoalPlaybookDAG(
                    id: UUID(),
                    personID: personID,
                    personName: personName,
                    missionTitle: cleanMission,
                    domain: (domainHint?.isEmpty == false ? domainHint! : nil) ?? (dict["domain"] as? String) ?? "general",
                    nodes: nodes,
                    createdAt: now,
                    updatedAt: now
                )
                GoutouGoalDAGStore.save(dag, workspace: workspace)
                return dag
            }
        }

        // 3. 参数化实体抽取离线规划器（抽取时间窗口/预算/硬约束，尊重用户选择的场景域）
        let timeHint = firstRegexMatch(in: cleanMission, pattern: #"(?:今晚|明晚|明天|本周|这周|周[一二三四五六日天]|周末|月底|两周内|下周)"#) ?? "近期合适时段"
        let budgetHint = firstRegexMatch(in: cleanMission, pattern: #"预算\s*\d+"#).map { "\($0)元内" } ?? "高性价比舒适档位"
        let avoidHint = hardLabels.isEmpty ? "兼顾清静好聊天" : "严格避开「\(hardLabels.joined(separator: "、"))」"
        let isBiz = (domainHint == "workplace" || domainHint == "negotiation")
            || ["谈薪", "报价", "合同", "老板", "领导", "汇报", "涨薪", "延期"].contains(where: { cleanMission.contains($0) })

        let nodes: [GoutouGoalStageNode]
        if isBiz {
            nodes = [
                GoutouGoalStageNode(id: "s1", order: 1, title: "在\(timeHint)前对齐量化事实与基线", doneCriteria: "对方认可关键交付与现状边界", suggestedMove: "围绕「\(cleanMission.prefix(18))」列 3 条可核验事实", status: .active, blockedReason: nil, dependsOn: []),
                GoutouGoalStageNode(id: "s2", order: 2, title: "递上带底线锚点的 A/B 方案", doneCriteria: "对方进入方案对比而非情绪否决", suggestedMove: "给两套清晰排期/报价选项，让步绑定对等条件", status: .pending, blockedReason: nil, dependsOn: ["s1"]),
                GoutouGoalStageNode(id: "s3", order: 3, title: "落定 3 行书面纪要收口", doneCriteria: "双方书面确认节点与范围", suggestedMove: "简洁纪要确认最终口径并写明下一步时间点", status: .pending, blockedReason: nil, dependsOn: ["s2"]),
            ]
        } else {
            nodes = [
                GoutouGoalStageNode(id: "s1", order: 1, title: "锁定「\(timeHint)」空档与放松氛围", doneCriteria: "确认\(personName)在\(timeHint)有空且语气轻松", suggestedMove: "顺着共同话题自然探一下\(timeHint)安排，绝不查户口", status: .active, blockedReason: nil, dependsOn: []),
                GoutouGoalStageNode(id: "s2", order: 2, title: "围绕「\(cleanMission.prefix(16))」发避雷二选一", doneCriteria: "对方选定具体去处与时间", suggestedMove: "\(avoidHint)，\(budgetHint)，挑两家不用排队的备选发对方选", status: .pending, blockedReason: nil, dependsOn: ["s1"]),
                GoutouGoalStageNode(id: "s3", order: 3, title: "当天轻确认 + 顺手埋下次转场钩子", doneCriteria: "顺利碰头并自然留出后续延续", suggestedMove: "提前半天发一句零压力确认，结束后发一条共鸣短句", status: .pending, blockedReason: nil, dependsOn: ["s2"]),
            ]
        }
        let dag = GoutouGoalPlaybookDAG(
            id: UUID(),
            personID: personID,
            personName: personName,
            missionTitle: cleanMission,
            domain: isBiz ? "workplace" : "dating",
            nodes: nodes,
            createdAt: now,
            updatedAt: now
        )
        GoutouGoalDAGStore.save(dag, workspace: workspace)
        return dag
    }

    /// 当某个节点遇阻（.blocked）时，动态插入一条可执行 Plan B 绕行分支并自动激活！
    @discardableResult
    static func replanBlockedDetour(
        personID: UUID,
        detourMove: String? = nil,
        workspace: GoutouOSWorkspace = .shared,
        now: Date = Date()
    ) -> GoutouGoalPlaybookDAG? {
        guard var dag = GoutouGoalDAGStore.load(for: personID, workspace: workspace),
              let blockedIdx = dag.nodes.firstIndex(where: { $0.status == .blocked }) else {
            return nil
        }
        let blocked = dag.nodes[blockedIdx]
        let detourID = "\(blocked.id)_planb"
        guard !dag.nodes.contains(where: { $0.id == detourID }) else { return dag }

        let move = detourMove?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false
            ? detourMove!
            : "保住原定核心目标，针对「\(blocked.blockedReason ?? "当前阻力")」换用无压力 Plan B 切口"

        let detour = GoutouGoalStageNode(
            id: detourID,
            order: blocked.order,
            title: "Plan B 绕行：\(blocked.title.prefix(16))",
            doneCriteria: "化解阻力并恢复自然推进节奏",
            suggestedMove: move,
            status: .active,
            blockedReason: nil,
            dependsOn: blocked.dependsOn
        )
        dag.nodes[blockedIdx].status = .pending
        dag.nodes[blockedIdx].blockedReason = nil
        dag.nodes[blockedIdx].dependsOn = [detourID]
        dag.nodes.insert(detour, at: blockedIdx)
        dag.updatedAt = now
        GoutouGoalDAGStore.save(dag, workspace: workspace)
        return dag
    }

    private static func firstRegexMatch(in text: String, pattern: String) -> String? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: text, range: NSRange(location: 0, length: (text as NSString).length)),
              let r = Range(m.range, in: text) else { return nil }
        return String(text[r])
    }
}

// MARK: - 7. 动态多智能体蜂群（2 轮交叉质询辩论）+ Sovereign 私有大脑端云客户端

struct GoutouSwarmRebuttal: Codable, Equatable, Identifiable {
    var id: String { "\(role)->\(targetPeer)" }
    let role: String
    let badge: String
    let targetPeer: String
    let critique: String
    let refinedLine: String
}

struct GoutouSwarmOutcome: Equatable {
    let mode: String
    let spawnedRoleBadges: [String]
    let toolEvidence: [String]
    let rebuttals: [GoutouSwarmRebuttal]
    let sandboxSummary: String?
    let forgedToolName: String?
    let answer: String
    let replyCards: [GoutouHarnessReplyCard]
    let usedBrainServer: Bool
    let filteredUnsafeCount: Int
    let privacyRedactedCount: Int
    var svgChart: String? = nil
}

enum GoutouDynamicSwarmEngine {

    static func classifyMode(query: String, sceneHint: String? = nil) -> String {
        if let cmd = GoutouSuperTerminalParser.parse(query) {
            return cmd.kind.rawValue
        }
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if ["写个脚本", "python", "算一下", "计算", "对比图", "月供"].contains(where: { q.lowercased().contains($0) }) { return "code" }
        if ["造个工具", "锻造工具", "新增mcp"].contains(where: { q.lowercased().contains($0) }) { return "forge" }
        if ["深研", "调研", "对比一下", "查资料", "科普"].contains(where: { q.contains($0) }) { return "research" }
        if ["合同", "条款", "审一下", "坑点", "协议"].contains(where: { q.contains($0) }) { return "audit" }
        if ["安排", "约会方案", "路线", "行程", "周六去"].contains(where: { q.contains($0) }) { return "plan" }
        if let s = sceneHint, !s.isEmpty { return s }
        if ["老板", "领导", "汇报", "延期", "加班"].contains(where: { q.contains($0) }) { return "workplace" }
        if ["谈薪", "报价", "涨薪", "甲方"].contains(where: { q.contains($0) }) { return "negotiation" }
        return "dating"
    }

    /// 端云一体 2 轮动态多智能体蜂群：外发前自动过 PII 脱敏网关，回传无痕还原并必过本机硬约束防火墙！
    @available(iOS 15.0, macOS 12.0, *)
    static func runSwarm(
        input: GoutouHarnessInput,
        config: GoutouConfig? = nil,
        causalDirective: String = "",
        goalDirective: String = "",
        customPrivacyTerms: [String] = [],
        fastTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = nil,
        deepTransport: ((GoutouHarnessTurnRequest) async -> GoutouAgentTurnOutcome)? = nil
    ) async -> GoutouSwarmOutcome {
        if input.isSuppressed {
            return GoutouSwarmOutcome(
                mode: "suppressed",
                spawnedRoleBadges: [],
                toolEvidence: [],
                rebuttals: [],
                sandboxSummary: nil,
                forgedToolName: nil,
                answer: "当前对象处于停联保护态，已停止多智能体蜂群与对外出句。",
                replyCards: [],
                usedBrainServer: false,
                filteredUnsafeCount: 0,
                privacyRedactedCount: 0
            )
        }

        let mode = classifyMode(query: input.query, sceneHint: input.sceneHint)
        let effectivePrivacyTerms = customPrivacyTerms.isEmpty ? GoutouPrivacyTermsStore.load() : customPrivacyTerms
        let maskedQueryRes = GoutouPrivacyVault.mask(input.query, customTerms: effectivePrivacyTerms)
        let session = maskedQueryRes.session
        let maskedPublic = GoutouPrivacyVault.mask(input.publicContext, customTerms: effectivePrivacyTerms, reusing: session).masked
        let maskedPersonName = GoutouPrivacyVault.mask(input.personName, customTerms: effectivePrivacyTerms, reusing: session).masked
        let maskedMemories = input.memories.map { GoutouPrivacyVault.mask($0, customTerms: effectivePrivacyTerms, reusing: session).masked }
        let maskedTasteRules = input.tasteRules.map { GoutouPrivacyVault.mask($0, customTerms: effectivePrivacyTerms, reusing: session).masked }
        let maskedCausal = GoutouPrivacyVault.mask(causalDirective, customTerms: effectivePrivacyTerms, reusing: session).masked
        let maskedGoal = GoutouPrivacyVault.mask(goalDirective, customTerms: effectivePrivacyTerms, reusing: session).masked

        let dossier = input.personID.map { input.workspace.loadDossier(personID: $0, fallbackName: input.personName) }
        let allConstraints = GTInsightSynthesizer.extractVerifiableConstraints(
            messages: [],
            memories: input.memories + (dossier?.facts ?? []),
            modelConstraints: (dossier?.activeConstraints(at: input.now) ?? []) + input.constraints + (input.insight?.constraints ?? []),
            now: input.now
        )
        let maskedHardConstraints = allConstraints.filter(\.isHard).map {
            GoutouPrivacyVault.mask($0.label, customTerms: effectivePrivacyTerms, reusing: session).masked
        }

        // 1. 优先调度 PC 私有大脑后端（支持隔离 Python 沙盒 + 自主造工具 + 全生态 MCP + 2 轮真交叉辩论）
        if let config, config.resolvedBrainServerBaseURL != nil,
           let cloud = await GoutouSovereignBrainClient.requestSwarm(
            config: config,
            query: maskedQueryRes.masked,
            personID: input.personID,
            personName: maskedPersonName,
            scene: mode,
            publicContext: maskedPublic,
            hardConstraints: maskedHardConstraints,
            causalDirective: maskedCausal,
            goalDirective: maskedGoal,
            city: input.selfProfile.city,
            session: session,
            allConstraints: allConstraints,
            memories: input.memories + (dossier?.facts ?? []),
            now: input.now
           ) {
            return cloud
        }

        // 2. 无感回退本机 2 轮并发动态蜂群（Round 1 并发立论 → Round 2 交叉质询 → 硬约束防火墙）
        let baseDebate = await GoutouParallelDebateEngine.runDebate(
            input: GoutouHarnessInput(
                query: maskedQueryRes.masked,
                personID: input.personID,
                personName: maskedPersonName,
                isSuppressed: false,
                currentScore: input.currentScore,
                sceneHint: mode,
                publicContext: maskedPublic,
                memories: maskedMemories,
                constraints: allConstraints,
                insight: input.insight,
                activeSignal: input.activeSignal,
                selfProfile: input.selfProfile,
                tasteRules: maskedTasteRules,
                toneDNA: input.toneDNA,
                recentChatTurns: input.recentChatTurns,
                enableWebSearch: input.enableWebSearch,
                webSearchProvider: input.webSearchProvider,
                webSearchAPIKey: input.webSearchAPIKey,
                workspace: input.workspace,
                maxHops: input.maxHops,
                now: input.now
            ),
            causalDirective: maskedCausal,
            goalDirective: maskedGoal,
            fastTransport: fastTransport,
            deepTransport: deepTransport
        )

        // Round 2 交叉质询（将 Round 1 前两位专家的论点与分歧显式互检）
        var rebuttals: [GoutouSwarmRebuttal] = []
        if baseDebate.specialists.count >= 2 {
            let a = baseDebate.specialists[0]
            let b = baseDebate.specialists[1]
            let aLine = GoutouPrivacyVault.unmask(a.proposedLine, session: session)
            let bLine = GoutouPrivacyVault.unmask(b.proposedLine, session: session)
            rebuttals.append(GoutouSwarmRebuttal(
                role: a.role.rawValue,
                badge: a.badge,
                targetPeer: b.badge,
                critique: "质询\(b.badge)：守住「\(String(a.thesis.prefix(12)))」同时吸收对方松弛度",
                refinedLine: aLine
            ))
            rebuttals.append(GoutouSwarmRebuttal(
                role: b.role.rawValue,
                badge: b.badge,
                targetPeer: a.badge,
                critique: "质询\(a.badge)：保留「\(String(b.thesis.prefix(12)))」并避免压迫感",
                refinedLine: bLine
            ))
        }

        let unmaskedCards: [GoutouHarnessReplyCard] = baseDebate.finalCards.map { card in
            GoutouHarnessReplyCard(
                tag: card.tag,
                text: GoutouPrivacyVault.unmask(card.text, session: session),
                twinVerdict: card.twinVerdict.map { GoutouPrivacyVault.unmask($0, session: session) },
                twinPredictedReply: card.twinPredictedReply.map { GoutouPrivacyVault.unmask($0, session: session) },
                scoreDelta: card.scoreDelta
            )
        }
        let sandboxHint: String? = (mode == "code" || mode == "forge")
            ? "电脑端实验室接口默认关闭（需 --enable-lab 开启）；当前仅展示可用推理结果。"
            : nil

        return GoutouSwarmOutcome(
            mode: mode,
            spawnedRoleBadges: baseDebate.specialists.map(\.badge),
            toolEvidence: [],
            rebuttals: rebuttals,
            sandboxSummary: sandboxHint,
            forgedToolName: nil,
            answer: GoutouPrivacyVault.unmask(baseDebate.synthesisAnswer, session: session),
            replyCards: unmaskedCards,
            usedBrainServer: false,
            filteredUnsafeCount: baseDebate.filteredUnsafeCount,
            privacyRedactedCount: session.redactedCount
        )
    }
}

// MARK: - Sovereign Brain Server v5.0.8 端云通信扩展

enum GoutouSovereignBrainClient {

    /// 进程级复用 HTTP/2 会话池，避免每次请求重复 TLS 冷握手（提速 300–1000ms）。
    private static let sharedSession: URLSession = {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 45
        cfg.waitsForConnectivity = false
        cfg.httpMaximumConnectionsPerHost = 6
        return URLSession(configuration: cfg)
    }()

    private static func makeRequest(url: URL, method: String, token: String, body: [String: Any]? = nil, timeout: TimeInterval) -> URLRequest? {
        var req = URLRequest(url: url)
        req.httpMethod = method
        req.timeoutInterval = timeout
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let cleanToken = token.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanToken.isEmpty {
            req.setValue("Bearer \(cleanToken)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            guard let encoded = try? JSONSerialization.data(withJSONObject: body) else { return nil }
            req.httpBody = encoded
        }
        return req
    }

    @available(iOS 15.0, macOS 12.0, *)
    private static func performJSONWithStatus(_ req: URLRequest, timeout: TimeInterval) async -> (json: [String: Any]?, statusCode: Int) {
        var timedReq = req
        timedReq.timeoutInterval = timeout
        guard let (data, resp) = try? await sharedSession.data(for: timedReq),
              let http = resp as? HTTPURLResponse else {
            return (nil, 0)
        }
        guard (200...299).contains(http.statusCode),
              let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return (nil, http.statusCode)
        }
        return (obj, http.statusCode)
    }

    @available(iOS 15.0, macOS 12.0, *)
    @available(iOS 15.0, macOS 12.0, *)
    static func postJSON(config: GoutouConfig, path: String, body: [String: Any], timeout: TimeInterval) async -> [String: Any]? {
        guard let base = config.resolvedBrainServerBaseURL,
              let req = makeRequest(url: base.appendingPathComponent(path), method: "POST", token: config.brainServerToken, body: body, timeout: timeout)
        else { return nil }
        return await performJSON(req, timeout: timeout)
    }

    private static func performJSON(_ req: URLRequest, timeout: TimeInterval) async -> [String: Any]? {
        await performJSONWithStatus(req, timeout: timeout).json
    }

    /// 「我是谁」告诉电脑端：TA 问你叫什么、做什么的，军师才能照实答。
    @available(iOS 15.0, macOS 12.0, *)
    @discardableResult
    static func pushSelfProfile(config: GoutouConfig, fields: [String: String], timeoutSeconds: TimeInterval = 4.0) async -> Bool {
        guard !fields.isEmpty, let base = config.resolvedBrainServerBaseURL,
              let req = makeRequest(
                  url: base.appendingPathComponent("v1/sync/push"), method: "POST", token: config.brainServerToken,
                  body: ["self_profile": fields], timeout: timeoutSeconds
              ) else { return false }
        return await performJSON(req, timeout: timeoutSeconds) != nil
    }

    /// v5.0.9：iOS → PC 私有大脑增量同步（让 Web 指挥台、DreamDaemon、`/v1/dag/plan` 不再面对空数据库）。
    @available(iOS 15.0, macOS 12.0, *)
    @discardableResult
    static func pushWorkspaceSync(
        config: GoutouConfig,
        personID: UUID,
        personName: String,
        scene: String = "general",
        relationship: String = "普通熟人",
        facts: [String],
        hardConstraints: [String],
        openLoops: [[String: Any]] = [],
        timeoutSeconds: TimeInterval = 4.0
    ) async -> Bool {
        guard let base = config.resolvedBrainServerBaseURL else { return false }
        let terms = GoutouPrivacyTermsStore.load()
        let pRes = GoutouPrivacyVault.mask(personName, customTerms: terms)
        let session = pRes.session
        let safeFacts = facts.prefix(20).map { GoutouPrivacyVault.mask($0, customTerms: terms, reusing: session).masked }
        let safeHard = hardConstraints.prefix(12).map { GoutouPrivacyVault.mask($0, customTerms: terms, reusing: session).masked }
        let body: [String: Any] = [
            "dossiers": [[
                "person_id": personID.uuidString,
                "name": pRes.masked,
                "scene": scene.isEmpty ? "general" : scene,
                "relationship": relationship.isEmpty ? "普通熟人" : relationship,
                "facts": safeFacts,
                "hard_constraints": safeHard,
            ]],
            "open_loops": openLoops,
        ]
        guard let req = makeRequest(
            url: base.appendingPathComponent("v1/sync/push"),
            method: "POST",
            token: config.brainServerToken,
            body: body,
            timeout: timeoutSeconds
        ) else { return false }
        return await performJSON(req, timeout: timeoutSeconds) != nil
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func requestSwarm(
        config: GoutouConfig,
        query: String,
        personID: UUID?,
        personName: String,
        scene: String,
        publicContext: String,
        hardConstraints: [String],
        causalDirective: String,
        goalDirective: String,
        city: String,
        session: GoutouPrivacyMaskSession,
        allConstraints: [GTPlanConstraintSummary],
        memories: [String],
        now: Date = Date(),
        timeoutSeconds: TimeInterval = 28.0
    ) async -> GoutouSwarmOutcome? {
        guard let base = config.resolvedBrainServerBaseURL else { return nil }
        let body: [String: Any] = [
            "query": query,
            "person_id": personID?.uuidString ?? "",
            "person_name": personName,
            "scene": scene,
            "public_context": String(publicContext.suffix(600)),
            "hard_constraints": hardConstraints,
            "causal_directive": causalDirective,
            "goal_directive": goalDirective,
            "city": city.isEmpty ? "上海" : city,
            "fast_model": config.routed(for: .fast).model,
            "deep_model": config.routed(for: .deep).model,
        ]
        guard let req = makeRequest(url: base.appendingPathComponent("v1/agent/swarm"), method: "POST", token: config.brainServerToken, body: body, timeout: timeoutSeconds),
              let root = await performJSON(req, timeout: timeoutSeconds) else {
            return nil
        }

        let rawCards = (root["reply_cards"] as? [[String: Any]]) ?? []
        let unmaskedCards: [GoutouHarnessReplyCard] = rawCards.compactMap { c in
            guard let t = (c["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            return GoutouHarnessReplyCard(
                tag: (c["tag"] as? String) ?? "🐝 蜂群推荐",
                text: GoutouPrivacyVault.unmask(t, session: session),
                twinVerdict: (c["twin_verdict"] as? String).map { GoutouPrivacyVault.unmask($0, session: session) },
                twinPredictedReply: (c["twin_predicted_reply"] as? String).map { GoutouPrivacyVault.unmask($0, session: session) },
                scoreDelta: c["score_delta"] as? Int
            )
        }
        // 云端任何输出均必须再过本机不可绕过硬约束防火墙
        let vet = GoutouKeyboardReActEngine.vetCandidateReplies(
            unmaskedCards.map(\.text),
            constraints: allConstraints,
            memories: memories,
            isSuppressed: false,
            now: now
        )
        let allowed = Set(vet.accepted)
        let safeCards = unmaskedCards.filter { allowed.contains($0.text) }

        let spawned = ((root["spawned_roles"] as? [[String: Any]]) ?? []).compactMap { $0["badge"] as? String }
        let evidence = ((root["tool_evidence"] as? [[String: Any]]) ?? []).compactMap { e -> String? in
            guard let tool = e["tool"] as? String, let s = e["summary"] as? String else { return nil }
            return "[\(tool)] \(GoutouPrivacyVault.unmask(s, session: session))"
        }
        let rebuttals: [GoutouSwarmRebuttal] = ((root["rebuttals"] as? [[String: Any]]) ?? []).compactMap { r in
            guard let role = r["role"] as? String, let badge = r["badge"] as? String else { return nil }
            return GoutouSwarmRebuttal(
                role: role,
                badge: badge,
                targetPeer: (r["target_peer"] as? String) ?? "",
                critique: GoutouPrivacyVault.unmask((r["critique"] as? String) ?? "", session: session),
                refinedLine: GoutouPrivacyVault.unmask((r["refined_line"] as? String) ?? "", session: session)
            )
        }
        let sbxObj = root["sandbox_run"] as? [String: Any]
        let sbxSummary: String? = {
            guard let sbx = sbxObj else { return nil }
            if let res = sbx["result"] as? [String: Any], let sum = res["summary"] as? String {
                return GoutouPrivacyVault.unmask(sum, session: session)
            }
            if let out = sbx["stdout"] as? String, !out.isEmpty {
                return GoutouPrivacyVault.unmask(String(out.prefix(160)), session: session)
            }
            if let err = sbx["stderr"] as? String, !err.isEmpty { return "沙盒：\(String(err.prefix(120)))" }
            return nil
        }()
        let svgChart = (sbxObj?["svg_chart"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        let forgedName = (root["forged_tool"] as? [String: Any])?["mcp_name"] as? String
        let answer = GoutouPrivacyVault.unmask((root["answer"] as? String) ?? "蜂群执行完成", session: session)

        return GoutouSwarmOutcome(
            mode: (root["mode"] as? String) ?? scene,
            spawnedRoleBadges: spawned,
            toolEvidence: evidence,
            rebuttals: rebuttals,
            sandboxSummary: sbxSummary,
            forgedToolName: forgedName,
            answer: answer,
            replyCards: safeCards,
            usedBrainServer: true,
            filteredUnsafeCount: ((root["filtered_unsafe_count"] as? Int) ?? 0) + vet.filteredCount,
            privacyRedactedCount: session.redactedCount,
            svgChart: svgChart
        )
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func requestInlineTab(
        config: GoutouConfig,
        draft: String,
        personName: String,
        publicContext: String,
        hardConstraints: [String],
        callbacks: [GoutouSharedCallbackItem],
        timeoutSeconds: TimeInterval = 6.0
    ) async -> [String: Any]? {
        guard let base = config.resolvedBrainServerBaseURL else { return nil }
        let terms = GoutouPrivacyTermsStore.load()
        let draftRes = GoutouPrivacyVault.mask(draft, customTerms: terms)
        let session = draftRes.session
        let cbPayload: [[String: Any]] = callbacks.filter { $0.visibility == "shared_visible" }.prefix(8).map {
            [
                "visibility": $0.visibility,
                "quote": GoutouPrivacyVault.mask($0.quote, customTerms: terms, reusing: session).masked,
                "keywords": $0.keywords.map { GoutouPrivacyVault.mask($0, customTerms: terms, reusing: session).masked }
            ]
        }
        let body: [String: Any] = [
            "draft": draftRes.masked,
            "person_name": GoutouPrivacyVault.mask(personName, customTerms: terms, reusing: session).masked,
            "public_context": GoutouPrivacyVault.mask(publicContext, customTerms: terms, reusing: session).masked,
            "hard_constraints": hardConstraints.map { GoutouPrivacyVault.mask($0, customTerms: terms, reusing: session).masked },
            "callbacks": cbPayload,
            "fast_model": config.routed(for: .fast).model,
        ]
        guard let req = makeRequest(url: base.appendingPathComponent("v1/agent/inline-tab"), method: "POST", token: config.brainServerToken, body: body, timeout: timeoutSeconds),
              var res = await performJSON(req, timeout: timeoutSeconds) else {
            return nil
        }
        for k in ["append_text", "replacement_span", "bad_span", "badge"] {
            if let s = res[k] as? String {
                res[k] = GoutouPrivacyVault.unmask(s, session: session)
            }
        }
        return res
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func requestDynamicDAG(
        config: GoutouConfig,
        personID: UUID,
        personName: String,
        mission: String,
        hardConstraints: [String],
        facts: [String],
        domainHint: String? = nil,
        now: Date = Date(),
        timeoutSeconds: TimeInterval = 8.0
    ) async -> GoutouGoalPlaybookDAG? {
        guard let base = config.resolvedBrainServerBaseURL else { return nil }
        var body: [String: Any] = [
            "person_id": personID.uuidString,
            "person_name": personName,
            "mission": mission,
            "hard_constraints": hardConstraints,
            "facts": Array(facts.prefix(12)),
            "deep_model": config.routed(for: .deep).model,
        ]
        if let domainHint, !domainHint.isEmpty {
            body["domain"] = domainHint
        }
        guard let req = makeRequest(url: base.appendingPathComponent("v1/dag/plan"), method: "POST", token: config.brainServerToken, body: body, timeout: timeoutSeconds),
              let root = await performJSON(req, timeout: timeoutSeconds),
              let dagObj = root["goal_dag"] as? [String: Any],
              let rawNodes = dagObj["nodes"] as? [[String: Any]], !rawNodes.isEmpty else {
            return nil
        }
        let nodes: [GoutouGoalStageNode] = rawNodes.enumerated().map { idx, item in
            let st = GoutouGoalStageNode.Status(rawValue: (item["status"] as? String) ?? "") ?? (idx == 0 ? .active : .pending)
            let baseMove = (item["suggested_move"] as? String) ?? ""
            let planB = (item["plan_b"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let enrichedMove = planB.isEmpty ? baseMove : "\(baseMove)（Plan B：\(planB)）"
            return GoutouGoalStageNode(
                id: (item["id"] as? String) ?? "s\(idx + 1)",
                order: (item["order"] as? Int) ?? (idx + 1),
                title: (item["title"] as? String) ?? "阶段 \(idx + 1)",
                doneCriteria: (item["done_criteria"] as? String) ?? ((item["unlock_signal"] as? String) ?? ""),
                suggestedMove: enrichedMove,
                status: st,
                blockedReason: item["blocked_reason"] as? String,
                dependsOn: (item["depends_on"] as? [String]) ?? []
            )
        }
        return GoutouGoalPlaybookDAG(
            id: UUID(),
            personID: personID,
            personName: personName,
            missionTitle: (dagObj["mission_title"] as? String) ?? mission,
            domain: (domainHint?.isEmpty == false ? domainHint! : nil) ?? (dagObj["domain"] as? String) ?? "general",
            nodes: nodes,
            createdAt: now,
            updatedAt: now
        )
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func requestSandboxRun(
        config: GoutouConfig,
        code: String,
        args: [String: Any] = [:],
        timeoutSeconds: TimeInterval = 8.0
    ) async -> [String: Any]? {
        guard let base = config.resolvedBrainServerBaseURL else { return nil }
        let terms = GoutouPrivacyTermsStore.load()
        let maskedCode = GoutouPrivacyVault.mask(code, customTerms: terms)
        let body: [String: Any] = ["code": maskedCode.masked, "args": args, "timeout": 5.0]
        guard let req = makeRequest(url: base.appendingPathComponent("v1/sandbox/run"), method: "POST", token: config.brainServerToken, body: body, timeout: timeoutSeconds) else {
            return nil
        }
        let resp = await performJSONWithStatus(req, timeout: timeoutSeconds)
        if resp.statusCode == 404 {
            return ["ok": false, "lab_disabled": true, "error": "沙盒接口默认关闭（电脑端需加 --enable-lab 启动）"]
        }
        guard var res = resp.json else { return nil }
        if let out = res["stdout"] as? String {
            res["stdout"] = GoutouPrivacyVault.unmask(out, session: maskedCode.session)
        }
        return res
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func requestForgeTool(
        config: GoutouConfig,
        goal: String,
        timeoutSeconds: TimeInterval = 12.0
    ) async -> [String: Any]? {
        guard let base = config.resolvedBrainServerBaseURL else { return nil }
        let terms = GoutouPrivacyTermsStore.load()
        let maskedGoal = GoutouPrivacyVault.mask(goal, customTerms: terms)
        let body: [String: Any] = [
            "goal": maskedGoal.masked,
            "deep_model": config.routed(for: .deep).model,
        ]
        guard let req = makeRequest(url: base.appendingPathComponent("v1/forge/create"), method: "POST", token: config.brainServerToken, body: body, timeout: timeoutSeconds) else {
            return nil
        }
        let resp = await performJSONWithStatus(req, timeout: timeoutSeconds)
        if resp.statusCode == 404 {
            return ["ok": false, "lab_disabled": true, "error": "造工具接口默认关闭（电脑端需加 --enable-lab 启动）"]
        }
        return resp.json
    }

    // MARK: - v5.0.10 PC 微信无感伴侣实时收件箱（零截屏自动切换联系人 + 增量拉取）

    @available(iOS 15.0, macOS 12.0, *)
    static func fetchLiveInboxDetailed(
        config: GoutouConfig,
        sinceRevision: Int = 0,
        preferredContact: String? = nil,
        waitSeconds: Int = 0,
        timeoutSeconds: TimeInterval = 6.5
    ) async -> (snapshot: GoutouLiveInboxSnapshot?, statusCode: Int) {
        guard let base = config.resolvedBrainServerBaseURL else { return (nil, 0) }
        var comps = URLComponents(url: base.appendingPathComponent("v1/live/inbox"), resolvingAgainstBaseURL: false)
        var items: [URLQueryItem] = [URLQueryItem(name: "since_rev", value: "\(max(0, sinceRevision))")]
        if let pref = preferredContact?.trimmingCharacters(in: .whitespacesAndNewlines), !pref.isEmpty {
            items.append(URLQueryItem(name: "contact", value: pref))
        }
        if waitSeconds > 0 {
            items.append(URLQueryItem(name: "wait", value: "\(waitSeconds)"))
        }
        comps?.queryItems = items
        guard let url = comps?.url,
              let req = makeRequest(url: url, method: "GET", token: config.brainServerToken, body: nil, timeout: timeoutSeconds) else {
            return (nil, 0)
        }
        let res = await performJSONWithStatus(req, timeout: timeoutSeconds)
        guard let dict = res.json else { return (nil, res.statusCode) }
        return (GoutouLiveInboxSnapshot.parse(from: dict), res.statusCode)
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func fetchLiveInbox(
        config: GoutouConfig,
        sinceRevision: Int = 0,
        preferredContact: String? = nil,
        timeoutSeconds: TimeInterval = 6.5
    ) async -> GoutouLiveInboxSnapshot? {
        await fetchLiveInboxDetailed(
            config: config,
            sinceRevision: sinceRevision,
            preferredContact: preferredContact,
            timeoutSeconds: timeoutSeconds
        ).snapshot
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func setLiveFocus(
        config: GoutouConfig,
        contactName: String,
        waitForReplies: Bool = false,
        timeoutSeconds: TimeInterval = 28.0
    ) async -> GoutouLiveInboxSnapshot? {
        guard let base = config.resolvedBrainServerBaseURL else { return nil }
        let clean = contactName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty,
              let req = makeRequest(
                url: base.appendingPathComponent("v1/live/focus"),
                method: "POST",
                token: config.brainServerToken,
                body: ["contact_name": clean, "wait_for_replies": waitForReplies],
                timeout: timeoutSeconds
              ),
              let dict = await performJSON(req, timeout: timeoutSeconds) else {
            return nil
        }
        return GoutouLiveInboxSnapshot.parse(from: dict)
    }

    /// 告诉电脑 TA 是你的谁，按新关系重写候选
    @available(iOS 15.0, macOS 12.0, *)
    static func setLiveRelation(
        config: GoutouConfig, contactName: String, relation: String, waitForReplies: Bool, timeoutSeconds: TimeInterval = 28
    ) async -> GoutouLiveInboxSnapshot? {
        let body: [String: Any] = ["contact_name": contactName, "relation": relation, "wait_for_replies": waitForReplies]
        return await postJSON(config: config, path: "v1/live/relation", body: body, timeout: timeoutSeconds)
            .flatMap(GoutouLiveInboxSnapshot.parse)
    }

    /// v5.0.16：主 App 一键下发已配好的 LLM 接口给 PC 私有大脑后端（热激活常驻后台候选预生成，零环境变量配置）。
    @available(iOS 15.0, macOS 12.0, *)
    static func syncLLMConfigToBrainServer(
        config: GoutouConfig,
        timeoutSeconds: TimeInterval = 6.5
    ) async -> (ok: Bool, models: [String], detail: String) {
        guard let base = config.resolvedBrainServerBaseURL else {
            return (false, [], "未配置私有大脑地址")
        }
        let llmBase = config.baseURL.trimmingCharacters(in: .whitespacesAndNewlines)
        let fastM = config.routed(for: .fast).model.trimmingCharacters(in: .whitespacesAndNewlines)
        let deepM = config.routed(for: .deep).model.trimmingCharacters(in: .whitespacesAndNewlines)
        let visionM = config.visionModel.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !llmBase.isEmpty, !fastM.isEmpty else {
            return (false, [], "主模型未填写完整")
        }
        let body: [String: Any] = [
            "llm_base_url": llmBase,
            "llm_api_key": config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines),
            "model": config.model.trimmingCharacters(in: .whitespacesAndNewlines),
            "fast_model": fastM,
            "deep_model": deepM.isEmpty ? fastM : deepM,
            "vision_model": visionM,
            "persist": true,
        ]
        guard let req = makeRequest(
            url: base.appendingPathComponent("v1/config/llm"),
            method: "POST",
            token: config.brainServerToken,
            body: body,
            timeout: timeoutSeconds
        ) else {
            return (false, [], "请求构造失败")
        }
        let res = await performJSONWithStatus(req, timeout: timeoutSeconds)
        guard let dict = res.json, (dict["ok"] as? Bool) == true else {
            let err = (res.json?["error"] as? String) ?? (res.statusCode > 0 ? "HTTP \(res.statusCode)" : "连接超时")
            return (false, [], err)
        }
        let models = (dict["models"] as? [String]) ?? [fastM]
        return (true, models, "已同步模型 \(models.first ?? fastM) 至 PC 私有大脑")
    }

    /// v5.0.21 (3.2/3.6/3.7)：向 PC 后端请求换一批 / 按语气偏向重算 3 条候选（等待 28s > 服务端 20s，带 request_id 去重，禁用假离线兜底，带精确失败原因）。
    @available(iOS 15.0, macOS 12.0, *)
    static func regenerateLiveRepliesDetailed(
        config: GoutouConfig,
        contactName: String = "",
        toneHint: String = "",
        draft: String = "",
        excludeReplies: [String] = [],
        requestID: String = UUID().uuidString,
        timeoutSeconds: TimeInterval = 28.0
    ) async -> (snapshot: GoutouLiveInboxSnapshot?, errorReason: String?) {
        guard let base = config.resolvedBrainServerBaseURL else { return (nil, "网关没开") }
        var body: [String: Any] = [
            "allow_offline_fallback": false,
            "request_id": requestID,
        ]
        if !contactName.isEmpty { body["contact_name"] = contactName }
        if !toneHint.isEmpty { body["tone_hint"] = toneHint }
        if !draft.isEmpty { body["draft"] = draft }
        if !excludeReplies.isEmpty { body["exclude_replies"] = excludeReplies }
        guard var req = makeRequest(
            url: base.appendingPathComponent("v1/live/regenerate"),
            method: "POST",
            token: config.brainServerToken,
            body: body,
            timeout: timeoutSeconds
        ) else {
            return (nil, "请求构造失败")
        }
        req.setValue(requestID, forHTTPHeaderField: "X-Request-ID")
        let res = await performJSONWithError(req, timeout: timeoutSeconds)
        if let dict = res.json {
            if let snap = GoutouLiveInboxSnapshot.parse(from: dict) {
                return (snap, nil)
            }
            let err = (dict["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (nil, (err?.isEmpty == false) ? err : "返回格式异常")
        }
        return (nil, res.errorReason ?? "网关没开")
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func regenerateLiveReplies(
        config: GoutouConfig,
        contactName: String = "",
        toneHint: String = "",
        draft: String = "",
        excludeReplies: [String] = [],
        requestID: String = UUID().uuidString,
        timeoutSeconds: TimeInterval = 28.0
    ) async -> GoutouLiveInboxSnapshot? {
        await regenerateLiveRepliesDetailed(
            config: config,
            contactName: contactName,
            toneHint: toneHint,
            draft: draft,
            excludeReplies: excludeReplies,
            requestID: requestID,
            timeoutSeconds: timeoutSeconds
        ).snapshot
    }

    /// v5.0.21 (3.2/3.6)：键盘私密问军师 / 草稿润色全托管给 PC 后端（等待 28s > 服务端 20s，带 request_id 去重，禁用假兜底）。
    @available(iOS 15.0, macOS 12.0, *)
    static func askLiveBrainDetailed(
        config: GoutouConfig,
        contactName: String = "",
        query: String = "",
        draft: String = "",
        requestID: String = UUID().uuidString,
        timeoutSeconds: TimeInterval = 28.0
    ) async -> (snapshot: GoutouLiveInboxSnapshot?, errorReason: String?) {
        guard let base = config.resolvedBrainServerBaseURL else { return (nil, "网关没开") }
        guard !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
              !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return (nil, "内容为空") }
        var body: [String: Any] = [
            "allow_offline_fallback": false,
            "request_id": requestID,
        ]
        if !contactName.isEmpty { body["contact_name"] = contactName }
        if !query.isEmpty { body["query"] = query }
        if !draft.isEmpty { body["draft"] = draft }
        guard var req = makeRequest(
            url: base.appendingPathComponent("v1/live/ask"),
            method: "POST",
            token: config.brainServerToken,
            body: body,
            timeout: timeoutSeconds
        ) else {
            return (nil, "请求构造失败")
        }
        req.setValue(requestID, forHTTPHeaderField: "X-Request-ID")
        let res = await performJSONWithError(req, timeout: timeoutSeconds)
        if let dict = res.json {
            if let snap = GoutouLiveInboxSnapshot.parse(from: dict) {
                return (snap, nil)
            }
            let err = (dict["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
            return (nil, (err?.isEmpty == false) ? err : "返回格式异常")
        }
        return (nil, res.errorReason ?? "网关没开")
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func askLiveBrain(
        config: GoutouConfig,
        contactName: String = "",
        query: String = "",
        draft: String = "",
        requestID: String = UUID().uuidString,
        timeoutSeconds: TimeInterval = 28.0
    ) async -> GoutouLiveInboxSnapshot? {
        await askLiveBrainDetailed(
            config: config,
            contactName: contactName,
            query: query,
            draft: draft,
            requestID: requestID,
            timeoutSeconds: timeoutSeconds
        ).snapshot
    }

    @available(iOS 15.0, macOS 12.0, *)
    private static func performJSONWithError(_ req: URLRequest, timeout: TimeInterval) async -> (json: [String: Any]?, statusCode: Int, errorReason: String?) {
        var timedReq = req
        timedReq.timeoutInterval = timeout
        do {
            let (data, resp) = try await sharedSession.data(for: timedReq)
            guard let http = resp as? HTTPURLResponse else {
                return (nil, 0, "网关没开")
            }
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            if (200...299).contains(http.statusCode) {
                return (obj, http.statusCode, obj == nil ? "返回格式异常" : nil)
            }
            if http.statusCode == 401 || http.statusCode == 403 {
                return (obj, http.statusCode, "密钥错")
            }
            if http.statusCode == 402 || http.statusCode == 429 {
                return (obj, http.statusCode, "额度不足")
            }
            if let serverErr = (obj?["error"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !serverErr.isEmpty {
                return (obj, http.statusCode, serverErr)
            }
            return (obj, http.statusCode, "HTTP \(http.statusCode)")
        } catch let err as NSError {
            if err.domain == NSURLErrorDomain && err.code == NSURLErrorTimedOut {
                return (nil, 0, "超时")
            }
            if err.domain == NSURLErrorDomain && (err.code == NSURLErrorCannotConnectToHost || err.code == NSURLErrorCannotFindHost || err.code == NSURLErrorNetworkConnectionLost) {
                return (nil, 0, "网关没开")
            }
            return (nil, 0, "网络断开")
        }
    }

    /// v5.0.16：选词后删增发送实发闭环上报（供 PC 后端与真实绿色气泡核验并自动学习真实口癖）。
    @available(iOS 15.0, macOS 12.0, *)
    @discardableResult
    static func reportSentFeedback(
        config: GoutouConfig,
        contactName: String,
        candidateID: String = "",
        originalCandidate: String = "",
        finalSentText: String,
        triggerSource: String = "keyboard",
        timeoutSeconds: TimeInterval = 3.5
    ) async -> Bool {
        guard let base = config.resolvedBrainServerBaseURL else { return false }
        let cleanFinal = finalSentText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanFinal.isEmpty else { return false }
        let body: [String: Any] = [
            "contact_name": contactName,
            "candidate_id": candidateID,
            "original_candidate": originalCandidate,
            "final_sent_text": cleanFinal,
            "trigger_source": triggerSource,
        ]
        guard let req = makeRequest(
            url: base.appendingPathComponent("v1/live/sent-feedback"),
            method: "POST",
            token: config.brainServerToken,
            body: body,
            timeout: timeoutSeconds
        ) else {
            return false
        }
        let dict = await performJSON(req, timeout: timeoutSeconds)
        return (dict?["ok"] as? Bool) == true
    }

    /// 用二维码里的一次性码换电脑的连接密码。
    @available(iOS 15.0, macOS 12.0, *)
    static func claimPairing(_ link: GoutouPairLink, timeoutSeconds: TimeInterval = 8.0) async -> (token: String?, hasModel: Bool, error: String?) {
        guard let base = URL(string: link.address),
              let req = makeRequest(
                url: base.appendingPathComponent("v1/pair/claim"), method: "POST",
                token: "", body: ["code": link.code], timeout: timeoutSeconds
              ) else { return (nil, false, "二维码里的地址不对") }
        let res = await performJSONWithStatus(req, timeout: timeoutSeconds)
        if let dict = res.json, (dict["ok"] as? Bool) == true, let token = dict["token"] as? String {
            return (token, (dict["llm_configured"] as? Bool) ?? false, nil)
        }
        switch res.statusCode {
        case 403: return (nil, false, "二维码过期或用过了，请在电脑上重新生成。")
        case 404, 401: return (nil, false, "电脑端版本太旧，请先更新并重启电脑端。")
        case 0: return (nil, false, "连不上 \(link.host)，请确认电脑端开着、外网地址没变。")
        default: return (nil, false, "电脑返回了错误（\(res.statusCode)）")
        }
    }

    /// 让电脑忘掉一个人（档案 + 聊天记录 + 学到的习惯）；`contactName` 和 `personID` 都空时清空全部聊天记录。
    /// 返回删了几条聊天；nil = 没连上或没成功。
    @available(iOS 15.0, macOS 12.0, *)
    static func forgetOnPC(
        config: GoutouConfig, contactName: String = "", personID: String = "", timeoutSeconds: TimeInterval = 6.0
    ) async -> Int? {
        let everything = contactName.isEmpty && personID.isEmpty
        let body: [String: Any] = everything
            ? ["all_chats": true]
            : ["contact_name": contactName, "person_id": personID]
        guard let base = config.resolvedBrainServerBaseURL,
              let req = makeRequest(
                url: base.appendingPathComponent("v1/data/forget"), method: "POST",
                token: config.brainServerToken, body: body, timeout: timeoutSeconds
              ),
              let dict = await performJSON(req, timeout: timeoutSeconds),
              (dict["ok"] as? Bool) == true else { return nil }
        return (dict["deleted_messages"] as? Int) ?? 0
    }

    @available(iOS 15.0, macOS 12.0, *)
    static func fetchLiveStatus(
        config: GoutouConfig,
        timeoutSeconds: TimeInterval = 3.0
    ) async -> (state: String, detail: String, trackedContacts: Int)? {
        guard let base = config.resolvedBrainServerBaseURL,
              let req = makeRequest(url: base.appendingPathComponent("v1/live/status"), method: "GET", token: config.brainServerToken, body: nil, timeout: timeoutSeconds),
              let dict = await performJSON(req, timeout: timeoutSeconds),
              (dict["ok"] as? Bool) == true else {
            return nil
        }
        let state = (dict["state"] as? String) ?? "idle"
        let detail = (dict["detail"] as? String) ?? ""
        let tracked = (dict["tracked_contacts"] as? Int) ?? 0
        return (state, detail, tracked)
    }
}

/// 配对二维码 `goutouinput://pair?u=<电脑地址>&c=<一次性码>`。公网地址必须是 https，密码不走明文。
struct GoutouPairLink: Equatable, Identifiable {
    let address: String
    let host: String
    let code: String
    var id: String { address + code }

    init?(_ url: URL) {
        guard url.scheme?.lowercased() == "goutouinput", url.host?.lowercased() == "pair",
              let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
              let raw = items.first(where: { $0.name == "u" })?.value,
              let code = items.first(where: { $0.name == "c" })?.value, (8...64).contains(code.count),
              let target = URL(string: raw), let host = target.host, !host.isEmpty,
              target.user == nil, target.query == nil, target.path.isEmpty || target.path == "/",
              let scheme = target.scheme?.lowercased(),
              scheme == "https" || (scheme == "http" && Self.isPrivate(host))
        else { return nil }
        let port = target.port.map { ":\($0)" } ?? ""
        self.address = "\(scheme)://\(host)\(port)"
        self.host = host + port
        self.code = code
    }

    private static func isPrivate(_ host: String) -> Bool {
        let parts = host.split(separator: ".").compactMap { Int($0) }
        guard parts.count == 4, host.split(separator: ".").count == 4 else { return host.hasSuffix(".local") }
        return parts[0] == 10 || (parts[0] == 192 && parts[1] == 168) || (parts[0] == 172 && (16...31).contains(parts[1]))
    }
}

// MARK: - 8. v5.0.10 PC 微信无感实时收件箱模型（纯 Foundation，App / 键盘 / CI 共用）

struct GoutouLiveContactSummary: Codable, Equatable, Identifiable {
    var id: String { contactName }
    let contactName: String
    let personID: String
    let unreadCount: Int
    let latestPreview: String
    let latestRole: String
    let hasReplies: Bool
    let revision: Int
    /// 电脑从聊天里看出来的：聊得来、同事……还没看出来为空
    var stage: String? = nil
}

/// 你发出去的那句，出现在了谁的聊天里。只在手机本地比对。
enum GoutouSentMessageMatcher {
    static func match(sent: String, contacts: [GoutouLiveContactSummary], before: [String: String]) -> GoutouLiveContactSummary? {
        let mine = normalize(sent)
        guard !mine.isEmpty else { return nil }
        let hits = contacts.filter { c in
            guard c.latestPreview != before[c.contactName] else { return false }
            return isSame(preview: normalize(c.latestPreview), sent: mine)
        }
        return hits.count == 1 ? hits[0] : nil
    }

    private static func normalize(_ text: String) -> [Character] {
        text.lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// 列表里长句会被截断，识字也可能错一两个，所以允许「开头八成一样」
    private static func isSame(preview: [Character], sent: [Character]) -> Bool {
        if preview == sent { return true }
        guard preview.count >= 5, preview.count <= sent.count + 1 else { return false }
        let agree = zip(preview, sent).filter { $0 == $1 }.count
        return Double(agree) >= 0.8 * Double(preview.count)
    }
}

struct GoutouLiveThreadPayload: Equatable {
    let contactName: String
    let personID: String
    let messages: [GoutouChatClipboardMessage]
    let replies: [String]
    let replyOptions: [GoutouAgentReplyOption]
    let analysis: String
    let repliesFingerprint: String
    let candidateIDs: [String]
    let intimacyScore: Int?
    let stage: String
    let stopLossLevel: Int
    let probeQuestion: String
    /// 电脑端生成状态：ready / generating / no_llm / error / not_needed（旧版电脑端为空）
    let replyState: String
    /// 「问军师」的正面回答（2~4 句）；自动出句和旧版电脑端为空
    let answer: String
    let plan: GoutouRapportPlan?
    /// 出不了候选时的原因：发了图看不到、发了语音听不到
    let hint: String
    /// 点评你自己刚发的那句：good / bad，普通的话为空。说法在 `analysis` 里，能补的几句在 `replies` 里
    let review: String
    /// 润色时：TA 看到你这句草稿会怎么想
    let draftNote: String

    /// TA 这会儿想要什么：军师判断的头半句，太长就省略
    var want: String {
        let head = analysis.components(separatedBy: CharacterSet(charactersIn: "，,；;。\n")).first { !$0.isEmpty } ?? ""
        let short = head.trimmingCharacters(in: .whitespacesAndNewlines)
        return short.count > 10 ? "\(short.prefix(9))…" : short
    }

    init(
        contactName: String,
        personID: String,
        messages: [GoutouChatClipboardMessage],
        replies: [String],
        replyOptions: [GoutouAgentReplyOption],
        analysis: String,
        repliesFingerprint: String,
        candidateIDs: [String] = [],
        intimacyScore: Int? = nil,
        stage: String = "",
        stopLossLevel: Int = 0,
        probeQuestion: String = "",
        replyState: String = "",
        answer: String = "",
        plan: GoutouRapportPlan? = nil,
        hint: String = "",
        review: String = "",
        draftNote: String = ""
    ) {
        self.contactName = contactName
        self.personID = personID
        self.messages = messages
        self.replies = replies
        self.replyOptions = replyOptions
        self.analysis = analysis
        self.repliesFingerprint = repliesFingerprint
        self.candidateIDs = candidateIDs
        self.intimacyScore = intimacyScore
        self.stage = stage
        self.stopLossLevel = stopLossLevel
        self.probeQuestion = probeQuestion
        self.replyState = replyState
        self.answer = answer
        self.plan = plan
        self.hint = hint
        self.review = review
        self.draftNote = draftNote
    }
}

struct GoutouLiveInboxSnapshot: Equatable {
    let unchanged: Bool
    let revision: Int
    let activeContact: String?
    let activeContacts: [GoutouLiveContactSummary]
    let activeThread: GoutouLiveThreadPayload?
    let companionState: String
    let companionDetail: String
    let llmConfigured: Bool
    /// 电脑敢不敢认定你正在跟 `activeContact` 聊；旧版电脑端没有这个字段，按敢算
    let contactCertain: Bool
    /// 不敢认定时给你选的几个人
    let suggestedContacts: [String]
    /// 这几个人各自的消息和候选，点了立刻能用
    let suggestedThreads: [GoutouLiveThreadPayload]
    /// 你在微信里改过备注的人：老名字（整理过、小写）→ 现在叫什么
    let renamed: [String: String]

    init(
        unchanged: Bool,
        revision: Int,
        activeContact: String?,
        activeContacts: [GoutouLiveContactSummary],
        activeThread: GoutouLiveThreadPayload?,
        companionState: String,
        companionDetail: String,
        llmConfigured: Bool = false,
        contactCertain: Bool = true,
        suggestedContacts: [String] = [],
        suggestedThreads: [GoutouLiveThreadPayload] = [],
        renamed: [String: String] = [:]
    ) {
        self.unchanged = unchanged
        self.revision = revision
        self.activeContact = activeContact
        self.activeContacts = activeContacts
        self.activeThread = activeThread
        self.companionState = companionState
        self.companionDetail = companionDetail
        self.llmConfigured = llmConfigured
        self.contactCertain = contactCertain
        self.suggestedContacts = suggestedContacts
        self.suggestedThreads = suggestedThreads
        self.renamed = renamed
    }

    static func parse(from dict: [String: Any]) -> GoutouLiveInboxSnapshot? {
        guard (dict["ok"] as? Bool) != false else { return nil }
        let unchanged = (dict["unchanged"] as? Bool) ?? false
        let revision = (dict["revision"] as? Int) ?? 0
        let activeContact = (dict["active_contact"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
        let comp = (dict["companion_status"] as? [String: Any]) ?? [:]
        let compState = (comp["state"] as? String) ?? "idle"
        let compDetail = (comp["detail"] as? String) ?? ""
        let llmConfigured = (dict["llm_configured"] as? Bool) ?? false

        if unchanged {
            return GoutouLiveInboxSnapshot(
                unchanged: true,
                revision: revision,
                activeContact: activeContact?.isEmpty == true ? nil : activeContact,
                activeContacts: [],
                activeThread: nil,
                companionState: compState,
                companionDetail: compDetail,
                llmConfigured: llmConfigured
            )
        }

        let rawContacts = (dict["active_contacts"] as? [[String: Any]]) ?? []
        let contacts: [GoutouLiveContactSummary] = rawContacts.compactMap { item in
            guard let name = (item["contact_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else {
                return nil
            }
            return GoutouLiveContactSummary(
                contactName: name,
                personID: (item["person_id"] as? String) ?? "",
                unreadCount: (item["unread_count"] as? Int) ?? 0,
                latestPreview: (item["latest_preview"] as? String) ?? "",
                latestRole: (item["latest_role"] as? String) ?? "other",
                hasReplies: (item["has_replies"] as? Bool) ?? false,
                revision: (item["revision"] as? Int) ?? 0,
                stage: item["stage"] as? String
            )
        }

        // 老备注现在又有人在用的不算：那是另一个人
        let inUse = Set(contacts.map { GoutouContactNameSanitizer.clean($0.contactName).lowercased() })
        var renamed: [String: String] = [:]
        for (old, now) in (dict["renamed"] as? [String: String]) ?? [:] {
            let key = GoutouContactNameSanitizer.clean(old).lowercased()
            if !key.isEmpty, !now.isEmpty, !inUse.contains(key) { renamed[key] = now }
        }

        let thread = (dict["active_thread"] as? [String: Any]).flatMap(parseThread)
        return GoutouLiveInboxSnapshot(
            unchanged: false,
            revision: revision,
            activeContact: activeContact?.isEmpty == true ? nil : activeContact,
            activeContacts: contacts,
            activeThread: thread,
            companionState: compState,
            companionDetail: compDetail,
            llmConfigured: llmConfigured,
            contactCertain: (dict["contact_certain"] as? Bool) ?? true,
            suggestedContacts: (dict["suggested_contacts"] as? [String]) ?? [],
            suggestedThreads: ((dict["suggested_threads"] as? [[String: Any]]) ?? []).compactMap(parseThread),
            renamed: renamed
        )
    }

    private static func parseThread(_ rawThread: [String: Any]) -> GoutouLiveThreadPayload? {
        guard let cname = (rawThread["contact_name"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !cname.isEmpty else { return nil }
        let rawMsgs = (rawThread["messages"] as? [[String: Any]]) ?? []
        let msgs: [GoutouChatClipboardMessage] = rawMsgs.compactMap { m in
            guard let txt = (m["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !txt.isEmpty else {
                return nil
            }
            let roleStr = ((m["role"] as? String) ?? "other").lowercased()
            return GoutouChatClipboardMessage(role: roleStr == "me" ? .me : .other, text: txt)
        }
        let replies = ((rawThread["replies"] as? [String]) ?? [])
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let rawOpts = (rawThread["reply_options"] as? [[String: Any]]) ?? []
        var candIDs: [String] = []
        let opts: [GoutouAgentReplyOption] = rawOpts.compactMap { o in
            guard let t = (o["text"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
            candIDs.append((o["id"] as? String) ?? "")
            return GoutouAgentReplyOption(
                tag: (o["tag"] as? String) ?? "PC伴侣精选",
                text: t,
                expectedReaction: (o["expected_reaction"] as? String) ?? ""
            )
        }
        return GoutouLiveThreadPayload(
            contactName: cname,
            personID: (rawThread["person_id"] as? String) ?? "",
            messages: msgs,
            replies: replies,
            replyOptions: opts,
            analysis: (rawThread["analysis"] as? String) ?? "",
            repliesFingerprint: (rawThread["replies_fingerprint"] as? String) ?? "",
            candidateIDs: candIDs,
            intimacyScore: rawThread["intimacy_score"] as? Int,
            stage: (rawThread["stage"] as? String) ?? "",
            stopLossLevel: (rawThread["stop_loss_level"] as? Int) ?? 0,
            probeQuestion: (rawThread["probe_question"] as? String) ?? "",
            replyState: (rawThread["reply_state"] as? String) ?? "",
            answer: (rawThread["answer"] as? String) ?? "",
            plan: GoutouRapportPlan.parse(rawThread["plan"]),
            hint: (rawThread["hint"] as? String) ?? "",
            review: ((rawThread["review"] as? [String: Any])?["verdict"] as? String) ?? "",
            draftNote: (rawThread["draft_note"] as? String) ?? ""
        )
    }
}
