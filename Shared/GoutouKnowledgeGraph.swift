import Foundation

// MARK: - 1. 人物关系知识图谱引擎（把零散记忆结构化为 6 大星图节点簇，纯端侧零网络）

struct GoutouGraphNode: Identifiable, Equatable {
    let id: String
    let cluster: Cluster
    let label: String
    let detail: String
    let weight: Int          // 1~5 决定星图节点半径
    let openerSuggestion: String

    enum Cluster: String, CaseIterable, Identifiable {
        case preference = "喜好偏好"
        case minefield = "雷区红线"
        case sharedMeme = "共同记忆"
        case milestone = "重要日程"
        case socialCircle = "社交圈子"
        case personality = "性格特征"

        var id: String { rawValue }

        var hexColor: UInt32 {
            switch self {
            case .preference: return 0x07C160
            case .minefield: return 0xEF4444
            case .sharedMeme: return 0xF59E0B
            case .milestone: return 0x6366F1
            case .socialCircle: return 0x0EA5E9
            case .personality: return 0xEC4899
            }
        }
    }
}

struct GoutouRelationshipGraph: Equatable {
    let personName: String
    let nodes: [GoutouGraphNode]
    let densityScore: Int   // 图谱丰满度 0~100
    let blindSpots: [String] // 尚未了解的关键盲区（提醒用户聊天时自然探知）
}

enum GoutouKnowledgeGraphBuilder {

    private static let mineWords = ["讨厌", "过敏", "雷区", "忌讳", "不喜欢", "反感", "害怕", "忌口", "不吃", "别提"]
    private static let socialWords = ["闺蜜", "朋友", "父母", "爸妈", "同事", "老板", "猫", "狗", "宠物", "室友", "妹妹", "哥哥"]
    private static let dateWords = ["生日", "面试", "考试", "周年", "纪念", "出差", "旅行", "搬家", "下周", "周末", "月"]
    private static let personalityWords = ["mbti", "慢热", "敏感", "傲娇", "直球", "内向", "外向", "纠结", "独立", "黏人", "幽默", "理性"]

    static func build(
        personName: String,
        memories: [(content: String, category: String, importance: Int)]
    ) -> GoutouRelationshipGraph {
        var nodes: [GoutouGraphNode] = []

        for (idx, mem) in memories.prefix(24).enumerated() {
            let text = mem.content.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { continue }

            let cluster: GoutouGraphNode.Cluster
            if mineWords.contains(where: { text.contains($0) }) {
                cluster = .minefield
            } else if dateWords.contains(where: { text.contains($0) }) || mem.category == "事件" {
                cluster = .milestone
            } else if socialWords.contains(where: { text.contains($0) }) {
                cluster = .socialCircle
            } else if personalityWords.contains(where: { text.lowercased().contains($0) }) || mem.category == "沟通" {
                cluster = .personality
            } else if mem.category == "关系" {
                cluster = .sharedMeme
            } else {
                cluster = .preference
            }

            let shortLabel = text.count > 10 ? String(text.prefix(10)) + "…" : text
            let opener: String
            switch cluster {
            case .preference:
                opener = "刚好刷到和你提过的「\(shortLabel)」相关的好东西，第一反应就想到你哈哈"
            case .minefield:
                opener = "⚠️ 雷区护航：聊天与约会请主动避开「\(text)」"
            case .sharedMeme:
                opener = "刚突然想起咱们之前那茬「\(shortLabel)」，现在想起来还是觉得好笑"
            case .milestone:
                opener = "我可记着「\(shortLabel)」这事呢，最近进展得顺不顺利呀"
            case .socialCircle:
                opener = "对了，你之前提过的「\(shortLabel)」最近怎么样啦"
            case .personality:
                opener = "顺着 TA 的特点（\(shortLabel)）保持松弛同频互动"
            }

            nodes.append(GoutouGraphNode(
                id: "node-\(idx)-\(shortLabel)",
                cluster: cluster,
                label: shortLabel,
                detail: text,
                weight: min(5, max(1, mem.importance)),
                openerSuggestion: opener
            ))
        }

        let presentClusters = Set(nodes.map(\.cluster))
        var blindSpots: [String] = []
        if !presentClusters.contains(.preference) { blindSpots.append("还不清楚 TA 的饮食/兴趣偏好（可聊美食/周末放松）") }
        if !presentClusters.contains(.minefield) { blindSpots.append("尚未摸清 TA 的忌口或沟通雷区") }
        if !presentClusters.contains(.milestone) { blindSpots.append("暂无生日/关键日程锚点，记下来能制造极大惊喜") }
        if !presentClusters.contains(.personality) { blindSpots.append("缺少性格与沟通节奏画像（建议记录 MBTI）") }

        let density = min(100, nodes.count * 7 + presentClusters.count * 6)
        return GoutouRelationshipGraph(
            personName: personName,
            nodes: nodes,
            densityScore: density,
            blindSpots: blindSpots
        )
    }
}
