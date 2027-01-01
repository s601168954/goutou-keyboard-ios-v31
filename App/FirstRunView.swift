import SwiftUI
import UIKit

extension Notification.Name {
    /// 扫码配对改了模型 / 电脑设置，页面要重新读一遍
    static let goutouConfigChanged = Notification.Name("goutou.config.changed")
}

// MARK: - 扫码配对

/// 相机扫到二维码 → 先问一句连不连 → 换回地址和密码。
struct PairingModifier: ViewModifier {
    @Binding var link: GoutouPairLink?
    @State private var resultText: String?

    func body(content: Content) -> some View {
        content
            .alert("连接这台电脑？", isPresented: Binding(get: { link != nil }, set: { if !$0 { link = nil } }), presenting: link) { target in
                Button("取消", role: .cancel) {}
                Button("连接") { Task { await connect(target) } }
            } message: { target in
                Text("\(target.host)\n只在你自己刚生成二维码时才连。连上后，聊天和人物档案会和它同步。")
            }
            .alert("电脑连接", isPresented: Binding(get: { resultText != nil }, set: { if !$0 { resultText = nil } })) {
                Button("好") {}
            } message: {
                Text(resultText ?? "")
            }
    }

    @MainActor
    private func connect(_ target: GoutouPairLink) async {
        let res = await GoutouSovereignBrainClient.claimPairing(target)
        guard let token = res.token else {
            resultText = res.error ?? "没连上"
            return
        }
        var cfg = GoutouConfig.load() ?? .empty
        cfg.brainServerURL = target.address
        cfg.brainServerToken = token
        guard cfg.save() else {
            resultText = "密码没能存进钥匙串，请再扫一次。"
            return
        }
        var hasModel = res.hasModel
        if !hasModel, cfg.isReady {
            hasModel = await GoutouSovereignBrainClient.syncLLMConfigToBrainServer(config: cfg).ok
        }
        AppHaptics.success()
        resultText = hasModel
            ? "已连上。电脑微信收到消息后，键盘会自己出候选。"
            : "已连上，但电脑还没有模型。到「设置 → 模型接口」填好后会自动同步过去。"
        NotificationCenter.default.post(name: .goutouConfigChanged, object: nil)
    }
}

// MARK: - 首次使用（4 步）

struct FirstRunView: View {
    static let doneKey = "goutou.firstRun.done"

    /// 老用户（已经配过模型或电脑）不打扰。
    static var shouldShow: Bool {
        guard !UserDefaults.standard.bool(forKey: doneKey) else { return false }
        let cfg = GoutouConfig.load()
        return !(cfg?.isReady == true || cfg?.hasBrainServer == true)
    }

    private enum Step: Int { case device, keyboard, model, tryIt }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var step: Step = .device
    @State private var hasPC = false
    @State private var config = GoutouConfig.load() ?? .empty
    @State private var keyboardAdded = GoutouKeyboardStatus.isAdded
    @State private var fullAccess = GoutouKeyboardStatus.fullAccess
    @State private var keyboardProbe = ""
    @State private var replies: [String] = []
    @State private var isGenerating = false
    @State private var draft = ""
    @State private var errorText: String?

    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    ProgressView(value: Double(step.rawValue + 1), total: 4)
                        .tint(Color.goutouAmber)
                    switch step {
                    case .device: deviceStep
                    case .keyboard: keyboardStep
                    case .model: modelStep
                    case .tryIt: tryStep
                    }
                }
                .padding(20)
            }
            .background(Color.goutouGroupedBg.ignoresSafeArea())
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if step != .device {
                        Button("上一步") { step = Step(rawValue: step.rawValue - 1) ?? .device }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("以后再说") { finish() }
                }
            }
        }
        .interactiveDismissDisabled()
        .onReceive(refresh) { _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: .goutouConfigChanged)) { _ in reload() }
        .onChange(of: scenePhase) { _ in reload() }
    }

    private func reload() {
        keyboardAdded = GoutouKeyboardStatus.isAdded
        fullAccess = GoutouKeyboardStatus.fullAccess
        let latest = GoutouConfig.load() ?? .empty
        if latest != config { config = latest }
    }

    private func finish() {
        UserDefaults.standard.set(true, forKey: Self.doneKey)
        dismiss()
    }

    private func title(_ text: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(text).font(.title2.weight(.bold))
            Text(detail).font(.subheadline).foregroundStyle(.secondary)
        }
    }

    private func bigButton(_ text: String, enabled: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(text).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color.goutouAmber)
        .disabled(!enabled)
    }

    private func checkRow(_ text: String, done: Bool) -> some View {
        Label(text, systemImage: done ? "checkmark.circle.fill" : "circle")
            .foregroundStyle(done ? Color(hex: 0x07C160) : .secondary)
            .font(.subheadline.weight(.medium))
    }

    // 1. 手机 / 电脑
    private var deviceStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("你平时开着电脑微信吗？", "开着的话，收到消息键盘会自己出候选，不用截图。")
            bigButton("开着，连电脑用") { hasPC = true; step = .keyboard }
            Button { hasPC = false; step = .keyboard } label: {
                Text("只用手机").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 8)
            }
            .buttonStyle(.bordered)
        }
    }

    // 2. 键盘
    private var keyboardStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("打开狗头键盘", "设置里进「键盘」，打开狗头键盘和「允许完全访问」。")
            checkRow("已添加键盘", done: keyboardAdded)
            checkRow("已允许完全访问", done: fullAccess == true)
            Button("去系统设置") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
            .buttonStyle(.bordered)
            if keyboardAdded, fullAccess != true {
                TextField("点这里，长按 🌐 切到狗头键盘", text: $keyboardProbe)
                    .textFieldStyle(.roundedBorder)
                Text(fullAccess == nil ? "当前签名测不出完全访问，开过就直接下一步。" : "切过去后，上面会自动打勾。")
                    .font(.caption).foregroundStyle(.secondary)
            }
            bigButton("下一步", enabled: keyboardAdded && fullAccess != false) { step = .model }
        }
    }

    // 3. 模型 / 电脑
    private var modelStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            if hasPC {
                title("扫码连电脑", "电脑上启动军师后，双击 server 文件夹里的 pair_phone.bat，用相机扫屏幕上的二维码。")
                checkRow("已连上电脑", done: config.hasBrainServer)
                DisclosureGroup("手动填地址") {
                    NavigationLink("打开模型和电脑设置") { APIConfigView(config: $config) }.padding(.top, 6)
                }
                .font(.subheadline)
            } else {
                title("接一个 AI 模型", "在模型平台拿到密钥，填进来点「测试」。")
                checkRow("已填模型", done: config.isReady)
                if let url = URL(string: "https://platform.deepseek.com/api_keys") {
                    Link("去 DeepSeek 拿密钥", destination: url)
                }
                NavigationLink("填写并测试") { APIConfigView(config: $config) }
                    .buttonStyle(.bordered)
            }
            bigButton("下一步", enabled: hasPC ? config.hasBrainServer : config.isReady) { step = .tryIt }
        }
    }

    // 4. 亲手点一次
    private var tryStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            title("试一次", config.isReady ? "假装收到了这条消息。" : "电脑微信收到消息后，键盘顶栏会自己出候选。")
            if config.isReady {
                Text("周末有空吗？新开了家面馆想去试试")
                    .padding(12)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                if replies.isEmpty {
                    bigButton(isGenerating ? "正在想…" : "让军师出候选", enabled: !isGenerating) { Task { await generate() } }
                }
                ForEach(replies, id: \.self) { reply in
                    Button { draft = reply; AppHaptics.success() } label: {
                        Text(reply).frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                }
                if !draft.isEmpty {
                    TextField("改几个字再发", text: $draft, axis: .vertical).textFieldStyle(.roundedBorder)
                    Text("就是这样：点一条、改几个字、发出去。你怎么改，军师会记住。")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if let errorText { Text(errorText).font(.caption).foregroundStyle(.red) }
            }
            bigButton("开始用", enabled: !config.isReady || !draft.isEmpty || errorText != nil) { finish() }
        }
    }

    @MainActor
    private func generate() async {
        isGenerating = true
        errorText = nil
        defer { isGenerating = false }
        do {
            let result = try await GoutouMemoryVault.shared.analyzeChatFastLane(
                messages: [GoutouChatClipboardMessage(role: .other, text: "周末有空吗？新开了家面馆想去试试")],
                temporaryIfUnnamed: true
            )
            replies = Array(result.replies.prefix(3))
            if replies.isEmpty { errorText = "模型没给出候选，可以回上一步检查一下。" }
        } catch {
            errorText = "没成功：\(error.localizedDescription)"
        }
    }
}

// MARK: - 键盘开没开

enum GoutouKeyboardStatus {
    /// 系统里有没有添加本 App 的键盘（只认自己的，不把别家键盘算进来）
    static var isAdded: Bool {
        let mine = (Bundle.main.bundleIdentifier ?? "com.goutou").lowercased() + "."
        return (UserDefaults.standard.stringArray(forKey: "AppleKeyboards") ?? []).contains { $0.lowercased().hasPrefix(mine) }
    }

    /// 键盘在「完全访问」下弹出过就会往共享区报到；没有共享区时返回 nil（测不出来）。
    static var fullAccess: Bool? {
        guard let shared = SharedConstants.sharedDefaults else { return nil }
        return shared.double(forKey: GoutouKeyboardPrefs.fullAccessSeenKey) > 0
    }
}
