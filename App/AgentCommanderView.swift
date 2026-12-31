import PhotosUI
import SwiftUI
import UIKit

/// 🐶 狗头军师 · 超级智能体总参谋指挥部（v5.0.0：支持多模态看图 + 9 项 ReAct 工具含联网检索）
/// - 对话总参谋（ReAct 多步自主调用 9 项工具：调档 / 写记忆 / 改方针 / 对抗预演 / 推键盘 / 定闹钟 / 查典籍 / 联网查现实 / 直接看截图照片）
/// - 全盘关系主动巡检 & 定时战术任务中心
struct AgentCommanderView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @ObservedObject private var commander = GoutouAgentCommander.shared

    enum Mode: Int, CaseIterable {
        case chat = 0
        case patrol = 1

        var title: String {
            switch self {
            case .chat: return "🧠 对话总参谋"
            case .patrol: return "🛰️ 全盘巡检 & 定时"
            }
        }
    }

    @State private var mode: Mode = .chat
    @State private var inputText: String = ""
    @State private var selectedPersonID: UUID? = nil
    @State private var toastMessage: String? = nil
    @State private var pickedPhotoItem: PhotosPickerItem? = nil
    @State private var attachedImageJPEG: Data? = nil
    @State private var attachedPreviewImage: UIImage? = nil

    private let quickCommands: [(label: String, prompt: String)] = [
        ("🛰️ 今晚联系谁", "帮我全盘扫描所有重点联系人，告诉我今晚最该联系谁、几点发、发哪句最合适，哪些人应该刻意忍住不回？"),
        ("⚔️ 对抗模拟试发", "调阅当前焦点对象的档案，先用对抗模拟测一下如果我发「周末有空一起吃个饭吗」她会怎么反应，再给我胜率更高的精修版并推到键盘！"),
        ("🎯 朋友圈诱饵", "分析当前焦点对象的近期状态与兴趣记忆，给我策划一条今晚或明晚最能反向吸引她点赞评论的朋友圈，并设为定时提醒。"),
        ("📅 3步自然约见", "结合当前焦点对象的最新聊天与记忆，给我制定一套从今晚到本周末把她自然约出来的三步牵引打法，并把第一步话术直接推到我的键盘。"),
        ("🛑 消耗与框架审计", "客观审计一下我的重点联系人里，有没有谁正在消耗我或掌握着主动权失衡？告诉我怎么立刻拉回框架或体面止损。"),
    ]

    init(initialMode: Mode = .chat) {
        _mode = State(initialValue: initialMode)
    }

    var body: some View {
        VStack(spacing: 0) {
            Picker("指挥部视图", selection: $mode) {
                ForEach(Mode.allCases, id: \.self) { m in
                    Text(m.title).tag(m)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 8)
            .background(Color.goutouGroupedBg)

            if mode == .chat {
                chatCommanderBody
            } else {
                patrolAndMissionsBody
            }
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("狗头超级智能体")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                if mode == .chat {
                    Button {
                        AppHaptics.light()
                        commander.clearConversation()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.subheadline.weight(.semibold))
                    }
                    .accessibilityLabel("重置智能体对话")
                } else {
                    Button {
                        AppHaptics.medium()
                        Task { await commander.runGlobalPatrol() }
                    } label: {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.subheadline.weight(.semibold))
                    }
                    .disabled(commander.isPatrolling)
                    .accessibilityLabel("立即全盘巡检")
                }
            }
        }
        .overlay(alignment: .top) {
            if let toast = toastMessage {
                Text(toast)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(Color(hex: 0x07C160))
                    .clipShape(Capsule())
                    .shadow(color: .black.opacity(0.14), radius: 8, y: 4)
                    .padding(.top, 56)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .onAppear {
            if selectedPersonID == nil {
                selectedPersonID = vault.activePersonID ?? vault.people.first?.id
            }
        }
    }

    // MARK: - 1. 对话总参谋（ReAct 自主工具调用）

    private var chatCommanderBody: some View {
        VStack(spacing: 0) {
            // 焦点联系人快速切换条
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    focusPill(title: "🌐 全局视角", isSelected: selectedPersonID == nil) {
                        selectedPersonID = nil
                    }
                    ForEach(vault.people.prefix(8)) { p in
                        focusPill(title: "\(p.name) \(p.latestWarmthScore)°", isSelected: selectedPersonID == p.id) {
                            selectedPersonID = p.id
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 6)
            }

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(spacing: 12) {
                        if let err = commander.errorMessage, !err.isEmpty {
                            HStack(spacing: 8) {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.orange)
                                Text(err)
                                    .font(.caption)
                                    .foregroundStyle(.primary)
                                Spacer()
                            }
                            .padding(11)
                            .background(Color.orange.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        }

                        ForEach(commander.messages) { msg in
                            messageBubble(msg)
                                .id(msg.id)
                        }

                        if commander.isThinking {
                            liveThinkingCard
                                .id("live_thinking")
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.top, 6)
                    .padding(.bottom, 16)
                }
                .onChange(of: commander.messages.count) { _ in
                    if let lastID = commander.messages.last?.id {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo(lastID, anchor: .bottom)
                        }
                    }
                }
                .onChange(of: commander.liveTraces.count) { _ in
                    if commander.isThinking {
                        withAnimation(.easeOut(duration: 0.2)) {
                            proxy.scrollTo("live_thinking", anchor: .bottom)
                        }
                    }
                }
            }

            // 快捷总参谋指令胶囊
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickCommands, id: \.label) { cmd in
                        Button {
                            AppHaptics.light()
                            submitCommand(cmd.prompt)
                        } label: {
                            Text(cmd.label)
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 11)
                                .padding(.vertical, 6)
                                .background(Color.goutouCard)
                                .foregroundStyle(.primary)
                                .clipShape(Capsule())
                                .overlay(Capsule().stroke(Color.primary.opacity(0.08), lineWidth: 0.6))
                        }
                        .disabled(commander.isThinking)
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 6)
            }

            // 若已附带聊天/朋友圈图片，在输入框上方展示可清除缩略图条
            if let preview = attachedPreviewImage {
                HStack(spacing: 10) {
                    Image(uiImage: preview)
                        .resizable()
                        .scaledToFill()
                        .frame(width: 44, height: 44)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("👁️ 已附带视觉直读图片")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color(hex: 0x07C160))
                        Text("发送指令后智能体将直接看图分析情绪、细节与表情包")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                    }
                    Spacer()
                    Button {
                        attachedImageJPEG = nil
                        attachedPreviewImage = nil
                        pickedPhotoItem = nil
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .font(.title3)
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
            }

            // 底部自然语言指令输入框（支持附带截图/朋友圈照片给多模态视觉大模型直读）
            HStack(alignment: .bottom, spacing: 8) {
                PhotosPicker(selection: $pickedPhotoItem, matching: .images) {
                    Image(systemName: attachedPreviewImage == nil ? "photo.badge.plus" : "photo.fill")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(attachedPreviewImage == nil ? Color.secondary : Color(hex: 0x07C160))
                        .frame(width: 34, height: 34)
                        .background(Color.goutouCard)
                        .clipShape(Circle())
                }
                .disabled(commander.isThinking)
                .onChange(of: pickedPhotoItem) { newItem in
                    guard let newItem else { return }
                    Task {
                        if let rawData = try? await newItem.loadTransferable(type: Data.self),
                           let uiImg = UIImage(data: rawData) {
                            let jpeg = ChatOCRService.makeVisionJPEGData(from: uiImg, keepTopFraction: 1.0, maxWidth: 960, compressionQuality: 0.78)
                            await MainActor.run {
                                attachedImageJPEG = jpeg
                                attachedPreviewImage = uiImg
                                AppHaptics.light()
                            }
                        }
                    }
                }

                TextField("下指令或传截图：帮我看图 / 模拟 / 联网查去处 / 推键盘…", text: $inputText, axis: .vertical)
                    .lineLimit(1...4)
                    .font(.subheadline)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 9)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                let canSend = (!inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || attachedImageJPEG != nil) && !commander.isThinking
                Button {
                    AppHaptics.medium()
                    let text = inputText
                    let jpeg = attachedImageJPEG
                    inputText = ""
                    attachedImageJPEG = nil
                    attachedPreviewImage = nil
                    pickedPhotoItem = nil
                    submitCommand(text, imageJPEG: jpeg)
                } label: {
                    Image(systemName: commander.isThinking ? "hourglass" : "arrow.up.circle.fill")
                        .font(.system(size: 32, weight: .semibold))
                        .foregroundStyle(canSend ? Color(hex: 0x07C160) : Color.secondary.opacity(0.45))
                }
                .disabled(!canSend)
            }
            .padding(.horizontal, 14)
            .padding(.top, 4)
            .padding(.bottom, 10)
            .background(Color.goutouGroupedBg)
        }
    }

    private func messageBubble(_ msg: GoutouAgentChatMessage) -> some View {
        let isUser = (msg.role == .user)
        return VStack(alignment: isUser ? .trailing : .leading, spacing: 8) {
            if !isUser && !msg.traces.isEmpty {
                VStack(alignment: .leading, spacing: 5) {
                    Text("⚡ 智能体自主执行轨迹（\(msg.traces.count) 步工具调用）")
                        .font(.caption2.weight(.bold))
                        .foregroundStyle(Color(hex: 0x6366F1))
                    ForEach(msg.traces) { tr in
                        HStack(alignment: .top, spacing: 7) {
                            Image(systemName: tr.icon)
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(Color(hex: 0x6366F1))
                                .frame(width: 16)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(tr.displayTitle)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text("\(tr.inputSummary) → \(tr.outputSummary)")
                                    .font(.system(size: 10.5))
                                    .foregroundStyle(.secondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                    }
                }
                .padding(10)
                .background(Color(hex: 0x6366F1).opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            HStack {
                if isUser { Spacer(minLength: 36) }
                Text(msg.content)
                    .font(.subheadline)
                    .foregroundStyle(isUser ? .white : .primary)
                    .padding(.horizontal, 13)
                    .padding(.vertical, 10)
                    .background(isUser ? Color(hex: 0x07C160) : Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .textSelection(.enabled)
                if !isUser { Spacer(minLength: 18) }
            }

            if !isUser && !msg.quickReplies.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("可直接发微信（点一下复制，点键盘图标直推微信键盘）")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                    ForEach(msg.quickReplies, id: \.self) { reply in
                        HStack(spacing: 8) {
                            Button {
                                UIPasteboard.general.string = reply
                                AppHaptics.success()
                                showToast("已复制：「\(String(reply.prefix(14)))…」")
                            } label: {
                                Text(reply)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .buttonStyle(.plain)

                            Button {
                                pushQuickReplyToKeyboard(reply)
                            } label: {
                                Image(systemName: "keyboard.badge.ellipsis")
                                    .font(.callout.weight(.semibold))
                                    .foregroundStyle(Color(hex: 0x07C160))
                                    .padding(6)
                                    .background(Color(hex: 0x07C160).opacity(0.12))
                                    .clipShape(Circle())
                            }
                            .buttonStyle(.plain)
                        }
                        .padding(.horizontal, 11)
                        .padding(.vertical, 8)
                        .background(Color.goutouCard)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12).stroke(Color(hex: 0x07C160).opacity(0.22), lineWidth: 0.7))
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: isUser ? .trailing : .leading)
    }

    private var liveThinkingCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                ProgressView()
                    .scaleEffect(0.85)
                Text(commander.liveStatusText.isEmpty ? "🧠 智能体正在深度规划与执行工具…" : commander.liveStatusText)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color(hex: 0x6366F1))
            }
            ForEach(commander.liveTraces) { tr in
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(Color(hex: 0x07C160))
                    Text("\(tr.displayTitle)：\(tr.outputSummary)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    // MARK: - 2. 全盘主动巡检 & 定时战术任务中心

    private var patrolAndMissionsBody: some View {
        ScrollView {
            VStack(spacing: 16) {
                if let err = commander.errorMessage, !err.isEmpty {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.orange)
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(.primary)
                        Spacer()
                    }
                    .padding(11)
                    .background(Color.orange.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }

                // 一键启动全盘巡检卡
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("🛰️ 全盘关系主动巡检官")
                                .font(.headline)
                            Text(vault.people.isEmpty
                                 ? "目前还没有联系人档案，先在微信识屏一次或前往「关系」页添加对象即可开始巡检。"
                                 : "一键扫描全部 \(vault.people.count) 位联系人，由大模型统筹今天最该撩谁、晾谁、发什么朋友圈")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                    }

                    Button {
                        AppHaptics.medium()
                        Task { await commander.runGlobalPatrol() }
                    } label: {
                        HStack(spacing: 8) {
                            if commander.isPatrolling {
                                ProgressView().tint(.white).scaleEffect(0.85)
                            } else {
                                Image(systemName: "sparkles")
                            }
                            Text(commander.isPatrolling ? "智能体正在扫描全部联系人…" : "立即执行今日全盘关系巡检")
                                .font(.subheadline.weight(.bold))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background(LinearGradient(
                            colors: [Color(hex: 0x07C160), Color(hex: 0x0EA5E9)],
                            startPoint: .leading,
                            endPoint: .trailing
                        ))
                        .foregroundStyle(.white)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    }
                    .disabled(commander.isPatrolling || vault.people.isEmpty)
                    .opacity(vault.people.isEmpty ? 0.55 : 1.0)
                    .buttonStyle(PressScaleButtonStyle())
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

                if let patrol = commander.lastPatrol {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("📋 今日全盘战略总评")
                                .font(.subheadline.weight(.bold))
                            Spacer()
                            Text(patrol.generatedAt, style: .time)
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        Text(patrol.overallBrief)
                            .font(.subheadline)
                            .foregroundStyle(.primary)

                        ForEach(patrol.items) { item in
                            patrolItemCard(item)
                        }
                    }
                    .padding(14)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }

                // 进行中的定时战术任务雷达
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("⏰ 节奏定时战术任务（已同步微信键盘）")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Text("\(vault.agentMissions.filter { !$0.isCompleted }.count) 项待执行")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.goutouAmber)
                    }

                    if vault.agentMissions.isEmpty {
                        Text("暂无定时任务。点上方「全盘巡检」采纳行动，或在对话总参谋说「提醒我20分钟后给某某发这句」，系统会准点震动提醒并同步到键盘。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 6)
                    } else {
                        ForEach(vault.agentMissions) { mission in
                            missionRowCard(mission)
                        }
                    }
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 28)
        }
    }

    private func patrolItemCard(_ item: GoutouGlobalPatrolItem) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Text(item.urgencyBadge)
                    .font(.caption2.weight(.bold))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.goutouAmber.opacity(0.16))
                    .foregroundStyle(Color.goutouAmber)
                    .clipShape(Capsule())
                Text(item.personName)
                    .font(.subheadline.weight(.bold))
                Spacer()
                Text(item.waitMinutes == 0 ? "立刻执行" : "\(item.waitMinutes)分钟后")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
            }
            Text(item.headline)
                .font(.subheadline.weight(.semibold))
            Text(item.actionDetail)
                .font(.caption)
                .foregroundStyle(.secondary)
            if !item.readyScript.isEmpty {
                Text("推荐原话：「\(item.readyScript)」")
                    .font(.subheadline)
                    .padding(9)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.goutouGroupedBg)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }
            if !item.expectedOutcome.isEmpty {
                Text("🔮 预期效果：\(item.expectedOutcome)")
                    .font(.caption2)
                    .foregroundStyle(Color(hex: 0x07C160))
            }
            HStack(spacing: 8) {
                Button {
                    _ = commander.adoptPatrolItemAsMission(item)
                    AppHaptics.success()
                    showToast("已设为定时提醒并同步键盘")
                } label: {
                    Label(item.waitMinutes > 0 ? "定时提醒" : "加入待办", systemImage: "bell.badge.fill")
                        .font(.caption.weight(.semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .background(Color.goutouAmber.opacity(0.15))
                        .foregroundStyle(Color.goutouAmber)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .buttonStyle(.plain)

                if !item.readyScript.isEmpty {
                    Button {
                        commander.pushPatrolItemToKeyboard(item)
                        UIPasteboard.general.string = item.readyScript
                        AppHaptics.success()
                        showToast("已推到「\(item.personName)」键盘并复制")
                    } label: {
                        Label("推到键盘", systemImage: "keyboard.badge.ellipsis")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(Color(hex: 0x07C160).opacity(0.15))
                            .foregroundStyle(Color(hex: 0x07C160))
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(11)
        .background(Color.goutouGroupedBg.opacity(0.65))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func missionRowCard(_ mission: GoutouAgentMission) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(mission.countdownText())
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(mission.isCompleted ? .secondary : (mission.isDue ? Color(hex: 0x07C160) : Color.goutouAmber))
                Text("· \(mission.personName) · \(mission.actionType)")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if !mission.isCompleted {
                    Button {
                        AppHaptics.success()
                        vault.completeAgentMission(id: mission.id)
                    } label: {
                        Image(systemName: "checkmark.circle")
                            .foregroundStyle(Color(hex: 0x07C160))
                    }
                    .buttonStyle(.plain)
                }
                Button {
                    AppHaptics.light()
                    vault.deleteAgentMission(id: mission.id)
                } label: {
                    Image(systemName: "trash")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
            Text(mission.title)
                .font(.subheadline.weight(.semibold))
                .strikethrough(mission.isCompleted)
            if !mission.script.isEmpty {
                Button {
                    UIPasteboard.general.string = mission.script
                    AppHaptics.success()
                    showToast("已复制话术，去微信直接粘贴发送")
                } label: {
                    Text("「\(mission.script)」")
                        .font(.caption)
                        .foregroundStyle(.primary)
                        .padding(8)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Color.goutouGroupedBg)
                        .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
        .padding(10)
        .background(Color.goutouGroupedBg.opacity(0.45))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func focusPill(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button {
            AppHaptics.light()
            action()
        } label: {
            Text(title)
                .font(.caption.weight(isSelected ? .bold : .medium))
                .padding(.horizontal, 11)
                .padding(.vertical, 6)
                .background(isSelected ? Color(hex: 0x07C160) : Color.goutouCard)
                .foregroundStyle(isSelected ? .white : .primary)
                .clipShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func submitCommand(_ text: String, imageJPEG: Data? = nil) {
        let targetID = selectedPersonID
        Task {
            await commander.sendCommand(text, focusedPersonID: targetID, attachedImageJPEG: imageJPEG)
        }
    }

    private func pushQuickReplyToKeyboard(_ reply: String) {
        let person = selectedPersonID.flatMap { id in vault.people.first(where: { $0.id == id }) } ?? vault.activePerson
        let packet = GoutouSmartReplyPacket(
            personName: person?.name ?? "狗头军师",
            analysis: "总参谋智能体精选方案",
            tone: "智能体直推",
            replies: [reply],
            messages: person?.sessions.first?.messages ?? [],
            generatedAt: Date(),
            fingerprint: UUID().uuidString,
            replyOptions: [GoutouAgentReplyOption(tag: "总参谋精选", text: reply, expectedReaction: "")]
        )
        vault.syncPrefsAndPersonToKeyboard(person: person, smartReply: packet)
        AppHaptics.success()
        showToast("已推送到微信键盘，切微信即可点选")
    }

    private func showToast(_ text: String) {
        withAnimation(.spring(response: 0.28, dampingFraction: 0.8)) {
            toastMessage = text
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { toastMessage = nil }
        }
    }
}
