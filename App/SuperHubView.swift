import SwiftUI

/// 军师全能指挥中心（v4.0.5）：
/// 把全部 15+ 项地表最强军师工具按 4 大象限清晰收纳，随时一秒直达，绝不凌乱。
struct SuperHubView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    var body: some View {
        List {
            Section("🐶 超级智能体总指挥部") {
                hubRow(icon: "brain.head.profile", color: Color(hex: 0x07C160), title: "狗头超级智能体 · 对话总参谋", subtitle: "ReAct 自主调用 9 项本地工具 + 多模态看图：调档 / 对抗模拟 / 联网 / 写记忆 / 推键盘") {
                    AgentCommanderView(initialMode: .chat)
                }
                hubRow(icon: "antenna.radiowaves.left.and.right", color: Color(hex: 0x0EA5E9), title: "全盘关系主动巡检 & 定时战术任务", subtitle: "扫描全部联系人，自动统筹今天该撩谁、晾谁、发什么朋友圈诱饵") {
                    AgentCommanderView(initialMode: .patrol)
                }
                hubRow(icon: "waveform.and.mic", color: Color(hex: 0x6366F1), title: "语音嘴替提词室 & 本地 PII 脱敏网关", subtitle: "随口说大白话 1 秒变微信原话直推键盘 · 管理自定义敏感词绝不发云端") {
                    VoiceIntentStudioView()
                }
                hubRow(icon: "terminal.fill", color: Color(hex: 0x10B981), title: "Goutou Code · 智能体大脑 IDE", subtitle: "检视/撤回人物活体 DOSSIER · 编辑 SELF/TASTE · 目标 DAG · 深度做梦") {
                    AgentWorkspaceIDEView()
                }
            }

            Section("🧠 核心大脑 · 口癖与知识图谱") {
                hubRow(icon: "waveform.and.person.filled", color: Color(hex: 0x07C160), title: "Tone DNA 大语料口癖克隆", subtitle: "\(vault.toneDNA.maturityLevel.level) · 4 大供血通道彻底去 AI 味") {
                    ToneDNATrainerView()
                }
                hubRow(icon: "circle.hexagongrid.fill", color: Color(hex: 0x6366F1), title: "人物关系知识图谱星图", subtitle: "6 大节点簇可视化 + 盲区侦测 + 一键话题切入") {
                    KnowledgeGraphView()
                }
                hubRow(icon: "wand.and.stars.inverse", color: Color.goutouAmber, title: "无限自定义技能工坊", subtitle: "12 套进阶插件 + 无限自建专属 Skill 与斜杠短令") {
                    SkillStudioView()
                }
                hubRow(icon: "books.vertical.fill", color: Color(hex: 0xD97706), title: "军师典籍 (73 篇高手实战 Skill)", subtitle: "30 篇全网严选高手实战招式与正反对话 + 43 篇完整典籍 + 自定义秘籍") {
                    SkillLibraryView()
                }
            }

            Section("⚔️ 博弈推演 · 照妖镜与防翻车") {
                hubRow(icon: "point.3.connected.trianglepath.dotted", color: Color(hex: 0x0EA5E9), title: "博弈论 3 步先手预测树", subtitle: "推演「你发 → TA反应概率 → 第3步反手杀招」") {
                    GameTheoryPlannerView()
                }
                hubRow(icon: "person.2.wave.2.fill", color: Color(hex: 0x8B5CF6), title: "AI 数字分身预演沙盘", subtitle: "1:1 克隆 TA 试聊预演，心动/防御双表实时跳动") {
                    DigitalTwinChatView()
                }
                hubRow(icon: "waveform.path.ecg.rectangle.fill", color: Color(hex: 0xEF4444), title: "双人关系心电图 & X 光照妖镜", subtitle: "量化投入天平 K 线 / 1ms 识破画饼养鱼与 PUA") {
                    RelationshipECGView()
                }
                hubRow(icon: "cross.case.fill", color: .red, title: "关系危机 72 小时急救中心", subtitle: "吵架/已读不回/社死/冷淡 30 秒止血 + 72h 急救SOP") {
                    CrisisERView()
                }
                hubRow(icon: "text.magnifyingglass", color: Color(hex: 0xF59E0B), title: "微信黑话与微表情破译词典", subtitle: "离线破译「改天/洗澡/嗯/[微笑]/原则上可以」") {
                    SubtextDictView()
                }
            }

            Section("💘 实战破冰 · 朋友圈 / 群聊 / 线下 / 语音") {
                hubRow(icon: "camera.viewfinder", color: Color(hex: 0xEC4899), title: "朋友圈 / 照片视觉破冰", subtitle: "本机识图出神评 + 借图自然私聊开场白") {
                    MomentIcebreakerView()
                }
                hubRow(icon: "person.3.sequence.fill", color: Color(hex: 0x14B8A6), title: "群聊高情商生存大师", subtitle: "暗恋群/职场群/家族群 冒泡判决 + 端水神回复") {
                    GroupChatMasterView()
                }
                hubRow(icon: "heart.text.square.fill", color: Color(hex: 0xF43F5E), title: "约会现场急救暗袋", subtitle: "离线抽话题卡 + 买单/冷场救急 + 回家黄金售后") {
                    DateEmergencyKitView()
                }
                hubRow(icon: "waveform.circle.fill", color: Color(hex: 0x6366F1), title: "语音消息提词导演", subtitle: "6～12 秒呼吸感停顿语音稿 + 内建试读计时") {
                    VoiceScriptDirectorView()
                }
                hubRow(icon: "photo.on.rectangle.angled", color: .blue, title: "聊天截图 OCR 识别存记忆", subtitle: "自动裁剪键盘区 · 提取对话并更新 TA 记忆") {
                    ChatOCRView()
                }
            }

            Section("🏆 复盘成长 · Boss 道场与 Pro 词库") {
                hubRow(icon: "flame.circle.fill", color: Color.goutouAmber, title: "高难 Boss 实战闯关道场", subtitle: "6 大地狱级社交 Boss 实时过招练段位") {
                    EQBossArenaView()
                }
                hubRow(icon: "chart.bar.xaxis", color: Color(hex: 0x07C160), title: "每周情商成长战报", subtitle: "6 维能力雷达 + 全联系人关系温度排行") {
                    WeeklyEQReportView()
                }
                hubRow(icon: "character.book.closed.fill", color: Color(hex: 0x0EA5E9), title: "30 万 Pro 词库 & 机械音效", subtitle: "零拷贝词库 / Bigram 联想 / 模糊音 / 6 套音效") {
                    LexiconCenterView()
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("军师超级兵器库 (19合1)")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func hubRow<Dest: View>(
        icon: String,
        color: Color,
        title: String,
        subtitle: String,
        @ViewBuilder destination: () -> Dest
    ) -> some View {
        NavigationLink(destination: destination) {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(color.opacity(0.16))
                        .frame(width: 36, height: 36)
                    Image(systemName: icon)
                        .font(.body.weight(.semibold))
                        .foregroundStyle(color)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold))
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
                }
            }
            .padding(.vertical, 3)
        }
    }
}
