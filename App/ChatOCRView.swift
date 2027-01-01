import Photos
import PhotosUI
import SwiftUI
import UIKit

/// 主 App 的截图 OCR、人工修正、手动复制与共享保存页（聊天气泡卡片版）。
struct ChatOCRView: View {

    private static let lowConfidence: Float = 0.5

    @State private var pickerItem: PhotosPickerItem?
    @State private var messages: [ChatLayoutMessage] = []
    @State private var excludedCounts: [ChatLayoutExcludedCount] = []
    @State private var stage: Stage = .idle
    @State private var notice: String?
    @State private var copiedNote: String?
    @State private var isShowingUnresolvedPrompt = false
    @State private var showsCandidates = false
    @State private var isAnalyzingToVault = false
    @State private var vaultOutcome: SmartAnalysisOutcome?
    @State private var isChoosingPerson = false
    @State private var showingNewPerson = false
    @State private var newPersonName = ""

    private enum ExportDestination { case clipboard, sharedChat }
    @State private var exportDestination: ExportDestination = .clipboard

    @State private var recognitionTask: Task<Void, Never>?
    @State private var recognitionRequestID = 0

    private enum Stage: Equatable {
        case idle
        case loading
        case done(count: Int)
        case cancelled
        case failed(String)

        var text: String {
            switch self {
            case .idle:
                return "从相册选择一张聊天截图"
            case .loading:
                return "正在本机离线识别…"
            case .done(let count):
                return count > 0 ? "已识别 \(count) 条对话" : "未识别到可用聊天文字"
            case .cancelled:
                return "已取消识别"
            case .failed(let reason):
                return reason
            }
        }

        var isFailure: Bool {
            if case .failed = self { return true }
            return false
        }

        var isLoading: Bool {
            self == .loading
        }
    }

    // MARK: - 派生状态

    private var chatIndexes: [Int] {
        messages.indices.filter { messages[$0].kind.isChat }
    }

    private var candidateIndexes: [Int] {
        messages.indices.filter { messages[$0].kind.isCandidate }
    }

    private var unresolvedCount: Int {
        messages.filter { $0.isKept && $0.needsReview }.count
    }

    private var canCopy: Bool {
        !messages.isEmpty && !stage.isLoading
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                if messages.isEmpty {
                    emptyPickerCard
                } else {
                    statusBannerCard
                    chatBubblesSection
                    if !candidateIndexes.isEmpty {
                        candidateDisclosureCard
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.top, 12)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle("识别聊天截图")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                if !messages.isEmpty {
                    PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                        Image(systemName: "photo.badge.plus")
                    }
                    .disabled(stage.isLoading)

                    Menu {
                        Button { setUnknown(to: .other) } label: {
                            Label("未确定全设为「对方」", systemImage: "person")
                        }
                        Button { setUnknown(to: .me) } label: {
                            Label("未确定全设为「我」", systemImage: "person.fill")
                        }
                        Button { flipAll() } label: {
                            Label("反转左右归属（我 ↔ 对方）", systemImage: "arrow.left.arrow.right")
                        }
                        Button { applySymbolNoiseSuggestions() } label: {
                            Label("清理末尾表情乱码", systemImage: "wand.and.stars")
                        }
                        Divider()
                        Button(role: .destructive) { clearResults() } label: {
                            Label("清空识别结果", systemImage: "trash")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !messages.isEmpty {
                bottomActionBar
            }
        }
        .onChange(of: pickerItem) { item in
            guard let item = item else { return }
            startRecognition(item)
        }
        .onDisappear(perform: abandonRecognition)
        .confirmationDialog(
            "还有 \(unresolvedCount) 条未确定归属",
            isPresented: $isShowingUnresolvedPrompt,
            titleVisibility: .visible
        ) {
            Button("未确定的算「对方」") { performCopy(treatingUnknownAs: .other) }
            Button("未确定的算「我」") { performCopy(treatingUnknownAs: .me) }
            Button("取消", role: .cancel) {}
        } message: {
            Text("指定后将完成复制或保存，也可以取消后点气泡标签逐条切换。")
        }
        .confirmationDialog("这是和谁的聊天？", isPresented: $isChoosingPerson, titleVisibility: .visible) {
            ForEach(GoutouMemoryVault.shared.people.prefix(8)) { person in
                Button(person.name) { analyzeIntoVaultAndKeyboard(personID: person.id) }
            }
            Button("新的人…") {
                newPersonName = ""
                showingNewPerson = true
            }
            Button("只出句，不存档") { analyzeIntoVaultAndKeyboard(personID: nil) }
            Button("取消", role: .cancel) {}
        }
        .alert("TA 叫什么？", isPresented: $showingNewPerson) {
            TextField("微信里的名字或备注", text: $newPersonName)
            Button("取消", role: .cancel) {}
            Button("建档并出句") {
                let name = newPersonName.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !name.isEmpty else { return }
                let person = GoutouMemoryVault.shared.findOrCreatePerson(named: name)
                analyzeIntoVaultAndKeyboard(personID: person.id)
            }
        }
    }

    // MARK: - 空态选图卡片

    private var emptyPickerCard: some View {
        VStack(spacing: 18) {
            ZStack {
                Circle()
                    .fill(Color.accentColor.opacity(0.12))
                    .frame(width: 72, height: 72)
                if stage.isLoading {
                    ProgressView()
                        .scaleEffect(1.2)
                } else {
                    Image(systemName: "text.viewfinder")
                        .font(.system(size: 32, weight: .medium))
                        .foregroundStyle(Color.accentColor)
                }
            }
            .padding(.top, 12)

            VStack(spacing: 6) {
                Text(stage.text)
                    .font(.headline)
                    .foregroundStyle(stage.isFailure ? Color.red : Color.primary)
                    .multilineTextAlignment(.center)

                Text(notice ?? "本机 Vision 离线识别，不保存图片、不上传。")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }

            if stage.isLoading {
                Button("取消识别", role: .cancel) {
                    cancelRecognition()
                }
                .buttonStyle(.bordered)
            } else {
                PhotosPicker(selection: $pickerItem, matching: .images, photoLibrary: .shared()) {
                    Label("选择聊天截图", systemImage: "photo.on.rectangle.angled")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .padding(.top, 24)
    }

    // MARK: - 顶部精简状态条

    private var statusBannerCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                if stage.isLoading {
                    ProgressView()
                } else {
                    Image(systemName: stage.isFailure ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                        .foregroundStyle(stage.isFailure ? Color.red : Color.green)
                }
                Text(copiedNote ?? stage.text)
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(copiedNote != nil ? Color.green : Color.primary)
                Spacer()
                if unresolvedCount > 0 {
                    Text("\(unresolvedCount) 条待定")
                        .font(.caption.weight(.semibold))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(Color.orange.opacity(0.18)))
                        .foregroundStyle(.orange)
                }
            }

            if let notice = notice {
                Text(notice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    // MARK: - 聊天气泡列表

    private var chatBubblesSection: some View {
        VStack(spacing: 10) {
            ForEach(chatIndexes, id: \.self) { index in
                bubbleRow(index: index)
            }
        }
    }

    private func bubbleRow(index: Int) -> some View {
        let message = messages[index]
        let isMe = message.role == .me
        let isUnknown = message.role == .unknown

        return HStack {
            if isMe { Spacer(minLength: 28) }

            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Button {
                        cycleRole(at: index)
                    } label: {
                        HStack(spacing: 4) {
                            Text(message.role.displayName)
                                .font(.caption.weight(.semibold))
                            Image(systemName: "arrow.triangle.2.circlepath")
                                .font(.system(size: 9, weight: .semibold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(Capsule().fill(rolePillBackground(message.role)))
                        .foregroundStyle(rolePillForeground(message.role))
                    }
                    .buttonStyle(.plain)

                    if message.confidence < Self.lowConfidence {
                        Text("核对文字")
                            .font(.caption2.weight(.medium))
                            .foregroundStyle(.orange)
                    }

                    Spacer()

                    Button {
                        guard messages.indices.contains(index) else { return }
                        messages.remove(at: index)
                        recomputeNotice()
                    } label: {
                        Image(systemName: "xmark")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.tertiary)
                            .padding(4)
                    }
                    .buttonStyle(.plain)
                }

                TextField("输入消息文字", text: $messages[index].text, axis: .vertical)
                    .font(.body)
                    .lineLimit(1...8)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()

                if message.hasSuggestedText, let suggestion = message.suggestedText {
                    HStack(spacing: 8) {
                        Text("末尾疑似表情乱码")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                        Button("一键清理") {
                            messages[index].text = suggestion
                        }
                        .font(.caption2.weight(.semibold))
                    }
                }
            }
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .fill(bubbleBackground(isMe: isMe, isUnknown: isUnknown))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(isUnknown ? Color.orange.opacity(0.6) : Color.clear, lineWidth: 1)
            )

            if !isMe { Spacer(minLength: 28) }
        }
    }

    private func bubbleBackground(isMe: Bool, isUnknown: Bool) -> Color {
        if isUnknown { return Color.orange.opacity(0.08) }
        if isMe { return Color.accentColor.opacity(0.12) }
        return Color(.secondarySystemGroupedBackground)
    }

    private func rolePillBackground(_ role: ChatLayoutRole) -> Color {
        switch role {
        case .me: return Color.accentColor
        case .other: return Color(.tertiarySystemFill)
        case .unknown: return Color.orange.opacity(0.2)
        }
    }

    private func rolePillForeground(_ role: ChatLayoutRole) -> Color {
        switch role {
        case .me: return .white
        case .other: return .primary
        case .unknown: return .orange
        }
    }

    private func cycleRole(at index: Int) {
        guard messages.indices.contains(index) else { return }
        switch messages[index].role {
        case .other: messages[index].role = .me
        case .me: messages[index].role = .other
        case .unknown: messages[index].role = .other
        }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        recomputeNotice()
    }

    // MARK: - 折叠的非聊天候选

    private var candidateDisclosureCard: some View {
        DisclosureGroup(isExpanded: $showsCandidates) {
            VStack(spacing: 8) {
                ForEach(candidateIndexes, id: \.self) { index in
                    HStack(spacing: 10) {
                        Toggle("", isOn: $messages[index].isKept)
                            .labelsHidden()
                        VStack(alignment: .leading, spacing: 2) {
                            if let reason = messages[index].kind.reason {
                                Text(reason.displayName)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Text(messages[index].text)
                                .font(.footnote)
                                .foregroundStyle(.primary)
                                .lineLimit(2)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 2)
                }

                HStack {
                    Button("全部放回") { setCandidates(kept: true) }
                        .font(.footnote)
                    Spacer()
                    Button("全部移除", role: .destructive) { removeCandidates() }
                        .font(.footnote)
                }
                .padding(.top, 4)
            }
            .padding(.top, 8)
        } label: {
            Text("已过滤系统内容（\(candidateIndexes.count) 条）")
                .font(.subheadline.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
    }

    // MARK: - 底部主操作栏

    private var bottomActionBar: some View {
        VStack(spacing: 8) {
            if let outcome = vaultOutcome {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.seal.fill")
                        .foregroundStyle(.green)
                    Text("\(outcome.person.name) · 记住 \(outcome.addedMemories.count) 条 · 候选已送到键盘")
                        .font(.caption.weight(.medium))
                        .lineLimit(2)
                    Spacer()
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .background(Color.green.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            HStack(spacing: 8) {
                Button {
                    isChoosingPerson = true
                } label: {
                    HStack(spacing: 5) {
                        if isAnalyzingToVault {
                            ProgressView().tint(.white)
                        } else {
                            Image(systemName: "sparkles")
                        }
                        Text(isAnalyzingToVault ? "分析记忆中…" : "出下一句并存记忆")
                    }
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                }
                .buttonStyle(.borderedProminent)
                .tint(Color.goutouAmber)
                .controlSize(.regular)
                .disabled(!canCopy || isAnalyzingToVault)

                Button {
                    copyChat()
                } label: {
                    Label("复制", systemImage: "doc.on.clipboard")
                        .font(.subheadline.weight(.semibold))
                        .padding(.vertical, 6)
                }
                .buttonStyle(.bordered)
                .controlSize(.regular)
                .disabled(!canCopy)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial)
    }

    /// 截图里认不出是谁，所以每次都问，不再默认记到上一个人名下。
    private func analyzeIntoVaultAndKeyboard(personID: UUID?) {
        let readyMessages: [GoutouChatClipboardMessage] = messages
            .filter { $0.isKept }
            .map { msg in
                let role: GoutouChatRole = (msg.role == .me) ? .me : .other
                return GoutouChatClipboardMessage(role: role, text: msg.text)
            }
        guard !readyMessages.isEmpty else { return }
        isAnalyzingToVault = true
        notice = nil
        Task {
            do {
                let result = try await GoutouMemoryVault.shared.analyzeChatAndAutoRemember(
                    messages: readyMessages, temporaryIfUnnamed: true, overridePersonID: personID
                )
                await MainActor.run {
                    vaultOutcome = result
                    isAnalyzingToVault = false
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                }
            } catch {
                await MainActor.run {
                    isAnalyzingToVault = false
                    notice = error.localizedDescription
                }
            }
        }
    }

    // MARK: - 识别任务生命周期

    private func startRecognition(_ item: PhotosPickerItem) {
        abandonRecognition()
        recognitionRequestID += 1
        let requestID = recognitionRequestID
        stage = .loading
        notice = nil
        copiedNote = nil
        messages = []
        excludedCounts = []
        recognitionTask = Task { await recognize(item, requestID: requestID) }
    }

    private func abandonRecognition() {
        recognitionTask?.cancel()
        recognitionTask = nil
        recognitionRequestID += 1
    }

    private func cancelRecognition() {
        guard stage.isLoading else { return }
        abandonRecognition()
        stage = .cancelled
        notice = "已停止识别，可以换一张图再试。"
    }

    private func clearResults() {
        abandonRecognition()
        messages = []
        excludedCounts = []
        pickerItem = nil
        stage = .idle
        notice = nil
        copiedNote = nil
    }

    @MainActor
    private func recognize(_ item: PhotosPickerItem, requestID: Int) async {
        do {
            guard let data = try await item.loadTransferable(type: Data.self) else {
                guard isCurrent(requestID) else { return }
                stage = .idle
                notice = "未读取到图片。"
                return
            }
            guard isCurrent(requestID) else { return }
            guard let image = UIImage(data: data) else {
                stage = .idle
                notice = "请选择有效的聊天截图。"
                return
            }

            let result = try await ChatOCRService.recognize(image: image)
            try Task.checkCancellation()
            guard isCurrent(requestID) else { return }

            guard !result.isEmpty else {
                stage = .done(count: 0)
                excludedCounts = []
                notice = "没有识别到文字，建议只截取对话区域。"
                return
            }

            let analysis = ChatLayoutParser.analyze(lines: result.lines)
            messages = analysis.reviewMessages
            excludedCounts = analysis.excludedCounts
            let chatCount = analysis.messages.filter { $0.kind.isChat }.count
            stage = .done(count: chatCount)

            let unresolved = analysis.messages.filter { $0.kind.isChat && $0.needsReview }.count
            if unresolved > 0 {
                notice = "点击气泡左上角标签可快速切换「对方 / 我」。"
            } else {
                notice = nil
            }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch is CancellationError {
            guard isCurrent(requestID) else { return }
            stage = .cancelled
            notice = nil
        } catch let error as ChatOCRError {
            guard isCurrent(requestID) else { return }
            stage = .failed(error.localizedDescription)
        } catch {
            guard isCurrent(requestID) else { return }
            stage = .failed("识别失败：\(error.localizedDescription)")
        }
    }

    private func isCurrent(_ requestID: Int) -> Bool {
        requestID == recognitionRequestID
    }

    // MARK: - 手动导出

    private func copyChat() {
        exportDestination = .clipboard
        requestExport()
    }

    private func requestExport() {
        copiedNote = nil
        guard unresolvedCount == 0 else {
            notice = nil
            isShowingUnresolvedPrompt = true
            return
        }
        performCopy(treatingUnknownAs: nil)
    }

    private func performCopy(treatingUnknownAs fallback: GoutouChatRole?) {
        if let fallback = fallback {
            applyUnknown(as: fallback)
        }

        var payloadMessages: [GoutouChatClipboardMessage] = []
        for message in messages where message.isKept {
            guard let role = message.role.clipboardRole else {
                isShowingUnresolvedPrompt = true
                return
            }
            payloadMessages.append(GoutouChatClipboardMessage(role: role, text: message.text))
        }

        guard !payloadMessages.isEmpty else {
            notice = "没有可导出的聊天内容。"
            return
        }

        do {
            let payload = GoutouChatClipboardPayload(messages: payloadMessages)
            switch exportDestination {
            case .clipboard:
                UIPasteboard.general.string = try GoutouChatClipboardCodec.encode(payload)
                copiedNote = "已复制 \(payloadMessages.count) 条聊天"
            case .sharedChat:
                let saved = try SharedChatStore().save(payload)
                copiedNote = "已共享 \(saved.messages.count) 条聊天"
            }
            notice = nil
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } catch {
            notice = error.localizedDescription
        }
    }

    private func applyUnknown(as role: GoutouChatRole) {
        guard let layoutRole = ChatLayoutRole(rawValue: role.rawValue) else { return }
        setUnknown(to: layoutRole)
    }

    private func setUnknown(to role: ChatLayoutRole) {
        for index in messages.indices where messages[index].isKept && messages[index].needsReview {
            messages[index].role = role
        }
        recomputeNotice()
    }

    private func flipAll() {
        for index in messages.indices where messages[index].kind.isChat {
            switch messages[index].role {
            case .me: messages[index].role = .other
            case .other: messages[index].role = .me
            case .unknown: break
            }
        }
        recomputeNotice()
    }

    private func applySymbolNoiseSuggestions() {
        var changed = 0
        for index in messages.indices {
            guard messages[index].kind.isChat, let suggestion = messages[index].suggestedText else { continue }
            guard messages[index].text != suggestion else { continue }
            messages[index].text = suggestion
            changed += 1
        }
        notice = changed > 0 ? "已清理 \(changed) 条末尾杂字。" : "没有检测到可清理的杂字。"
    }

    private func setCandidates(kept: Bool) {
        for index in candidateIndexes {
            messages[index].isKept = kept
        }
        copiedNote = nil
        notice = kept ? "已放回全部候选内容。" : nil
    }

    private func removeCandidates() {
        for index in candidateIndexes.reversed() {
            messages.remove(at: index)
        }
        notice = nil
    }

    private func recomputeNotice() {
        let unresolved = unresolvedCount
        notice = unresolved > 0 ? "还有 \(unresolved) 条待定，点击气泡标签可切换。" : nil
    }
}

#Preview {
    NavigationStack {
        ChatOCRView()
    }
}
