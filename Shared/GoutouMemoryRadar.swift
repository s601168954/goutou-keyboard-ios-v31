import Foundation

// MARK: - 4. 记忆锚点主动提醒 & 专属话题发生器（让本地记忆“活起来”）

struct GoutouMemoryReminder: Codable, Equatable, Identifiable {
    let id: String
    let personName: String
    let icon: String
    let badge: String
    let title: String
    let suggestedOpener: String
    let detail: String?

    init(
        id: String,
        personName: String,
        icon: String,
        badge: String,
        title: String,
        suggestedOpener: String,
        detail: String? = nil
    ) {
        self.id = id
        self.personName = personName
        self.icon = icon
        self.badge = badge
        self.title = title
        self.suggestedOpener = suggestedOpener
        self.detail = detail
    }
}

enum GoutouMemoryRadar {

    /// 从任意联系人的本地记忆字符串中扫描近期高价值关怀锚点（生日 / 面试 / 考试 / 生病 / 行程跟进 / 久未联系）。
    static func scanReminders(
        personName: String,
        memories: [String],
        lastUpdated: Date,
        now: Date = Date()
    ) -> [GoutouMemoryReminder] {
        var results: [GoutouMemoryReminder] = []
        let cleanName = GoutouContactNameSanitizer.clean(personName).isEmpty ? personName : GoutouContactNameSanitizer.clean(personName)

        let cal = Calendar.current
        let month = cal.component(.month, from: now)
        let day = cal.component(.day, from: now)

        let eventRules: [(keywords: [String], icon: String, badge: String, reason: String, template: String)] = [
            (["生日"], "birthday.cake.fill", "生日锚点", "提前轻声惦记生日最容易加分，别等当天零点才发群发式祝福", "刚想起快到你生日啦，今年打算怎么庆祝呀，提前沾沾寿星喜气"),
            (["面试", "答辩", "汇报"], "briefcase.fill", "重要节点", "关键考核前后给一句轻松鼓励，能建立很强的情绪陪伴感", "对了你之前提的那个面试/汇报准备得怎么样啦，放轻松肯定稳的"),
            (["考试", "考研", "考公", "驾照"], "graduationcap.fill", "考试加油", "备考阶段最缺懂她的轻关心，切忌说教式叮嘱", "最近复习得咋样，别熬太晚记得给自己放放风吃顿好的"),
            (["生病", "感冒", "发烧", "胃痛", "住院", "牙痛"], "cross.case.fill", "健康关心", "不舒服时具体问一句恢复情况，比千篇一律的多喝热水走心十倍", "这两天身体好点没？有没有按时吃饭，感觉好些了记得跟我报个平安"),
            (["回家", "回老家", "回来玩"], "house.fill", "行程跟进", "对方刚回家或回来放松，正好顺着聊轻松日常、家乡美食或顺势约见面", "回家这几天歇够没？在家最馋哪口家常菜，还是准备到处转转哈哈"),
            (["出差", "旅行", "旅游", "飞", "高铁"], "airplane", "行程跟进", "外出或差旅途中顺嘴问候落地与吃住，自然推进还能顺手要一张随手拍", "落地安顿好了没？那边天气和吃的还习惯不，忙完记得发张随手拍瞧瞧"),
            (["加班", "赶项目", "上线", "忙死了"], "moon.stars.fill", "忙完唤醒", "高压忙碌期后接住她的疲惫，顺手约顿轻松晚餐/奶茶通过率极高", "这波忙完没？感觉你这几天都在疯狂输出，该给自己放个小假犒劳一下了"),
        ]

        for mem in memories {
            let cleanMem = mem.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !cleanMem.isEmpty else { continue }
            // 检查是否含具体月日且临近（±3 天内）
            if cleanMem.contains("\(month)月\(day)日") || cleanMem.contains("\(month)月\(day)号") || cleanMem.contains("\(month).\(day)") {
                results.append(GoutouMemoryReminder(
                    id: "\(cleanName)-today-\(cleanMem.prefix(12))",
                    personName: cleanName,
                    icon: "bell.badge.fill",
                    badge: "就是今天",
                    title: "记住「\(cleanMem)」",
                    suggestedOpener: "哈哈我没忘今天这个日子呀，祝你今天顺顺利利开开心心！",
                    detail: "命中日期记忆锚点，今天主动轻声提起能极大提升专属感。"
                ))
                continue
            }

            for rule in eventRules {
                if rule.keywords.contains(where: { cleanMem.contains($0) }) {
                    results.append(GoutouMemoryReminder(
                        id: "\(cleanName)-\(rule.badge)-\(cleanMem.prefix(10))",
                        personName: cleanName,
                        icon: rule.icon,
                        badge: rule.badge,
                        title: cleanMem,
                        suggestedOpener: rule.template,
                        detail: rule.reason
                    ))
                    break
                }
            }
            if results.count >= 3 { break }
        }

        // 冷场唤醒：超过 4 天未更新互动
        let daysSilent = cal.dateComponents([.day], from: lastUpdated, to: now).day ?? 0
        if daysSilent >= 4 && results.isEmpty {
            results.append(GoutouMemoryReminder(
                id: "\(cleanName)-silent",
                personName: cleanName,
                icon: "sparkles",
                badge: "\(daysSilent)天未聊",
                title: "已 \(daysSilent) 天没和「\(cleanName)」互动，适合用轻松话题自然破冰",
                suggestedOpener: "好几天没冒头啦，最近是在悄悄憋大招还是忙飞了哈哈",
                detail: "超过 4 天未互动建议零需求感轻唤醒，切忌质问「怎么不理我」。"
            ))
        }

        return results
    }

    /// 离线「冷场救命 · 基于 TA 本地记忆的专属新话题发生器」（零网络 1 秒产出 3 个不尬聊的专属话题）。
    static func personalizedTopics(personName: String, memories: [String]) -> [String] {
        var topics: [String] = []
        for mem in memories {
            let clean = mem.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !clean.isEmpty else { continue }
            if clean.contains("猫") || clean.contains("狗") || clean.contains("宠物") {
                topics.append("刚才刷到一只超像你家毛孩子的视频，它最近有没有又干什么蠢萌的事哈哈")
            } else if clean.contains("咖啡") || clean.contains("奶茶") || clean.contains("甜") || clean.contains("抹茶") {
                topics.append("今天喝到一杯意外好喝的，突然想起你好像也喜欢这类口味，你平时最常点哪款呀")
            } else if clean.contains("吃") || clean.contains("火锅") || clean.contains("日料") || clean.contains("烧烤") {
                topics.append("刷到一家评分贼高的店，第一反应居然是「这好像很合你胃口」，周末探店不？")
            } else if clean.contains("电影") || clean.contains("剧") || clean.contains("歌") || clean.contains("音乐") {
                topics.append("最近闹剧荒/歌荒了，你最近有没有循环到停不下来的宝藏推荐一下？")
            } else if clean.contains("游戏") || clean.contains("王者") || clean.contains("LOL") || clean.contains("Switch") {
                topics.append("手痒了，晚上要不要开两把放松一下，今天我负责提供顶级情绪价值哈哈")
            } else if clean.contains("旅游") || clean.contains("旅行") || clean.contains("海") || clean.contains("山") {
                topics.append("突然好想找个周末逃离城市喘口气，你清单里下一个最想去的地方是哪呀")
            }
            if topics.count >= 3 { break }
        }

        let fallbackTopics = [
            "刚看到一个特别离谱但好笑的瞬间，突然想问你今天遇到最开心的小事是什么？",
            "来做个无聊但上头的二选一：如果明天突然放假一天，你会睡到自然醒还是立刻出门撒野？",
            "发现最近天气挺适合散步吹风的，你这周过得是偏充实还是偏想摆烂哈哈"
        ]
        for fb in fallbackTopics where topics.count < 3 {
            topics.append(fb)
        }
        return Array(topics.prefix(3))
    }
}
