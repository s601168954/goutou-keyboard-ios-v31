import Foundation
#if canImport(Security)
import Security
#endif

/// v4.0.16：大模型思考强度（Reasoning Effort）跨厂商统一控制档位。
/// - `auto`：不注入额外参数，完全跟随模型默认行为（兼容任意旧接口）；
/// - `none`：关闭/最小化思考过程（识屏出句最快，1~2s）；
/// - `low` / `medium` / `high`：按需调节推理深度。
enum GoutouReasoningEffort: String, Codable, CaseIterable, Identifiable {
    case auto
    case none
    case low
    case medium
    case high

    var id: String { rawValue }

    var shortTitle: String {
        switch self {
        case .auto: return "默认"
        case .none: return "关闭(极速)"
        case .low: return "低"
        case .medium: return "中"
        case .high: return "高"
        }
    }

    var title: String {
        switch self {
        case .auto: return "默认（跟随模型自带）"
        case .none: return "关闭思考（极速 1~2 秒）"
        case .low: return "低思考（快且稳 · 推荐日常）"
        case .medium: return "中思考（均衡推演）"
        case .high: return "高思考（深度博弈 · 较慢）"
        }
    }

    var hint: String {
        switch self {
        case .auto: return "不附带思考控制参数，适合非推理模型（如 gpt-4o / deepseek-chat）或中转站默认配置。"
        case .none: return "关闭思维链直出回复，配合「极速 2 秒识屏」最快！若接口不支持 none 将自动降级重试。"
        case .low: return "轻度思考后直接出句，速度与情商兼顾，适合 Gemini / GPT-5 / Qwen3 / 豆包等推理模型。"
        case .medium: return "中等深度推理，适合复杂暧昧拉扯、潜台词分析与发前对抗压测。"
        case .high: return "全力深度推演，回复最毒辣但耗时较长（适合总参谋深度复盘与全盘巡检）。"
        }
    }
}

/// 军师接口配置：Base URL / Model / Key / 思考强度。
///
/// - 存哪里：主 App 与键盘扩展各自独立保存在本进程的 `UserDefaults.standard` + Keychain
///   （免费侧载无共享容器；API Key 仅存于本进程 Keychain，绝不回落明文或经系统剪贴板自动同步）。
/// - 识屏路径使用主 App 本机配置；键盘直连路径在键盘设置页独立配置（支持无密钥服务）。
struct GoutouConfig: Codable, Equatable {
    var baseURL: String
    var model: String
    var apiKey: String
    var reasoningEffort: GoutouReasoningEffort = .auto
    /// v5.0.0：多模态视觉直读截屏（看懂照片/表情包/语音条；纯文本模型 400 自动无感降级纯 OCR）
    var visionEnabled: Bool = true
    /// v5.0.0：现实世界联网检索（聊到餐厅/电影/天气/热点时自动查真实世界，2s 超时不阻塞）
    var liveWebSearchEnabled: Bool = true
    /// v5.0.5：现实世界联网增强提供方（auto / bocha / tavily / amap；默认 auto 走国内免 Key 免费源）
    var webSearchProvider: String = "auto"
    /// v5.0.5：可选联网检索 API Key（生产环境仅存于系统 Keychain，绝不落明文 UserDefaults 或剪贴板）
    var webSearchAPIKey: String = ""
    /// v5.0.7：Fast / Deep / Vision 三脑独立模型槽位（留空则自动复用主 `model`）
    var fastModel: String = ""
    var deepModel: String = ""
    var visionModel: String = ""
    /// v5.0.7：可选个人私有大脑后端（Goutou Brain Server）地址与访问令牌（令牌仅存 Keychain）
    var brainServerURL: String = ""
    var brainServerToken: String = ""

    enum ModelSlot: String, Codable, Equatable {
        case fast
        case deep
        case vision
    }

    static let storageKey = "goutou.ai.config"
    private static let updatedAtKey = "goutou.ai.config.updatedAt"
    /// 导出文本的第一行，导入时用它认领剪贴板里的内容，避免误吃别的文本。
    static let marker = "GOUTOU-AI/1"

    static let empty = GoutouConfig(baseURL: "", model: "", apiKey: "", reasoningEffort: .auto)

    init(
        baseURL: String,
        model: String,
        apiKey: String,
        reasoningEffort: GoutouReasoningEffort = .auto,
        visionEnabled: Bool = true,
        liveWebSearchEnabled: Bool = true,
        webSearchProvider: String = "auto",
        webSearchAPIKey: String = "",
        fastModel: String = "",
        deepModel: String = "",
        visionModel: String = "",
        brainServerURL: String = "",
        brainServerToken: String = ""
    ) {
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
        self.reasoningEffort = reasoningEffort
        self.visionEnabled = visionEnabled
        self.liveWebSearchEnabled = liveWebSearchEnabled
        self.webSearchProvider = webSearchProvider
        self.webSearchAPIKey = webSearchAPIKey
        self.fastModel = fastModel
        self.deepModel = deepModel
        self.visionModel = visionModel
        self.brainServerURL = brainServerURL
        self.brainServerToken = brainServerToken
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        baseURL = (try? c.decode(String.self, forKey: .baseURL)) ?? ""
        model = (try? c.decode(String.self, forKey: .model)) ?? ""
        apiKey = (try? c.decode(String.self, forKey: .apiKey)) ?? ""
        reasoningEffort = (try? c.decode(GoutouReasoningEffort.self, forKey: .reasoningEffort)) ?? .auto
        visionEnabled = (try? c.decode(Bool.self, forKey: .visionEnabled)) ?? true
        liveWebSearchEnabled = (try? c.decode(Bool.self, forKey: .liveWebSearchEnabled)) ?? true
        webSearchProvider = (try? c.decode(String.self, forKey: .webSearchProvider)) ?? "auto"
        webSearchAPIKey = (try? c.decode(String.self, forKey: .webSearchAPIKey)) ?? ""
        fastModel = (try? c.decode(String.self, forKey: .fastModel)) ?? ""
        deepModel = (try? c.decode(String.self, forKey: .deepModel)) ?? ""
        visionModel = (try? c.decode(String.self, forKey: .visionModel)) ?? ""
        brainServerURL = (try? c.decode(String.self, forKey: .brainServerURL)) ?? ""
        brainServerToken = (try? c.decode(String.self, forKey: .brainServerToken)) ?? ""
    }

    /// v5.0.7：按任务复杂度路由 Fast / Deep / Vision 对应配置；未填专用模型时自动回落主 `model`。
    func routed(for slot: ModelSlot) -> GoutouConfig {
        var copy = self
        switch slot {
        case .fast:
            let candidate = fastModel.trimmed
            if !candidate.isEmpty { copy.model = candidate }
            if copy.reasoningEffort == .high || copy.reasoningEffort == .medium {
                copy.reasoningEffort = .none
            }
        case .deep:
            let candidate = deepModel.trimmed
            if !candidate.isEmpty { copy.model = candidate }
        case .vision:
            let candidate = visionModel.trimmed
            if !candidate.isEmpty { copy.model = candidate }
        }
        return copy
    }

    var resolvedBrainServerBaseURL: URL? {
        var text = brainServerURL.trimmed
        guard !text.isEmpty else { return nil }
        while text.hasSuffix("/") { text.removeLast() }
        guard let url = URL(string: text),
              let scheme = url.scheme?.lowercased(),
              (scheme == "https" || scheme == "http"),
              url.host != nil else { return nil }
        return url
    }

    var hasBrainServer: Bool {
        resolvedBrainServerBaseURL != nil
    }

    var isReady: Bool {
        !baseURL.trimmed.isEmpty && !model.trimmed.isEmpty
    }

    /// 完整可用性校验：Base URL 必须能解析为合法 http(s) 端点且模型名非空（API Key 可留空以支持无密钥服务）。
    var hasValidEndpoint: Bool {
        chatCompletionsURL != nil && !model.trimmed.isEmpty
    }

    /// 真正请求的地址：允许直接填完整的 `/chat/completions`，也允许只填到 `/v1`。
    var chatCompletionsURL: URL? {
        var text = baseURL.trimmed
        guard !text.isEmpty else { return nil }
        while text.hasSuffix("/") { text.removeLast() }
        if !text.lowercased().hasSuffix("/chat/completions") {
            text += "/chat/completions"
        }
        // iOS 17 的 URL(string:) 很宽松，连「不是网址」都能建出相对 URL，
        // 所以这里必须自己把住：要有 http/https，还要有主机名。
        guard let url = URL(string: text) else { return nil }
        let scheme = url.scheme?.lowercased()
        guard scheme == "https" || scheme == "http", url.host != nil else { return nil }
        return url
    }

    /// 推导 `/models` 接口地址，支持填到 `/v1`、根域名或完整 `/chat/completions`。
    var modelsURL: URL? {
        var text = baseURL.trimmed
        guard !text.isEmpty else { return nil }
        while text.hasSuffix("/") { text.removeLast() }
        if text.lowercased().hasSuffix("/chat/completions") {
            text = String(text.dropLast("/chat/completions".count))
            while text.hasSuffix("/") { text.removeLast() }
        }
        if !text.lowercased().hasSuffix("/models") {
            text += "/models"
        }
        guard let url = URL(string: text) else { return nil }
        let scheme = url.scheme?.lowercased()
        guard scheme == "https" || scheme == "http", url.host != nil else { return nil }
        return url
    }

    /// 根据服务商/模型名称自动把 `reasoningEffort` 写入对应协议字段；返回 `true` 表示确实注入了参数。
    @discardableResult
    func applyReasoningParameters(
        to body: inout [String: Any],
        overrideEffort: GoutouReasoningEffort? = nil
    ) -> Bool {
        let effort = overrideEffort ?? reasoningEffort
        guard effort != .auto else { return false }

        let lowerURL = baseURL.trimmed.lowercased()
        let lowerModel = model.trimmed.lowercased()

        // 1. 阿里云百炼 / Qwen3（DashScope 原生 enable_thinking）
        if lowerURL.contains("dashscope") || lowerURL.contains("aliyuncs") || lowerModel.contains("qwen") {
            if effort == .none {
                body["enable_thinking"] = false
            } else {
                body["enable_thinking"] = true
                body["reasoning_effort"] = effort.rawValue
            }
            return true
        }

        // 2. 火山引擎方舟 / 豆包 Seed（Ark 原生 thinking.type）
        if lowerURL.contains("volces") || lowerURL.contains("ark.cn") || lowerModel.contains("doubao") {
            if effort == .none {
                body["thinking"] = ["type": "disabled"]
            } else {
                body["thinking"] = ["type": "enabled"]
                body["reasoning_effort"] = effort.rawValue
            }
            return true
        }

        // 3. 智谱 BigModel / GLM-4.5+
        if lowerURL.contains("bigmodel") || lowerModel.contains("glm") {
            body["thinking"] = ["type": effort == .none ? "disabled" : "enabled"]
            return true
        }

        // 4. OpenAI / Gemini OpenAI-Compat / DeepSeek / Claude 中转 / OpenRouter / NewAPI 通用标准
        body["reasoning_effort"] = effort.rawValue
        return true
    }

    /// 界面上显示用，key 只露最后 4 位；若开启了自定义思考强度一并展示。
    var summary: String {
        let masked: String
        if apiKey.isEmpty {
            masked = "未填 key"
        } else if apiKey.count <= 4 {
            masked = "****"
        } else {
            masked = "****" + String(apiKey.suffix(4))
        }
        let effortSuffix = reasoningEffort == .auto ? "" : " · 思考:\(reasoningEffort.shortTitle)"
        return "\(model.trimmed.isEmpty ? "未填模型" : model.trimmed)\(effortSuffix) · \(masked)"
    }

    // MARK: - 历史纯函数序列化兼容（仅保留供旧单测往返验证，UI 严禁写入系统剪贴板）

    var exportText: String {
        var lines = [
            Self.marker,
            "base=\(baseURL.trimmed)",
            "model=\(model.trimmed)",
            "key=\(apiKey.trimmed)",
        ]
        if reasoningEffort != .auto {
            lines.append("effort=\(reasoningEffort.rawValue)")
        }
        if !visionEnabled {
            lines.append("vision=0")
        }
        if !liveWebSearchEnabled {
            lines.append("web=0")
        }
        return lines.joined(separator: "\n")
    }

    /// 解析不出来就返回 nil —— 剪贴板里是别的东西时不能瞎存。
    static func parse(importText: String) -> GoutouConfig? {
        let lines = importText.split(separator: "\n", omittingEmptySubsequences: false)
        guard let head = lines.first.map({ String($0).trimmed }), head == marker else { return nil }

        var config = GoutouConfig.empty
        for line in lines.dropFirst() {
            let parts = line.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2 else { continue }
            let key = String(parts[0]).trimmed
            let value = String(parts[1]).trimmed
            switch key {
            case "base": config.baseURL = value
            case "model": config.model = value
            case "key": config.apiKey = value
            case "effort": config.reasoningEffort = GoutouReasoningEffort(rawValue: value) ?? .auto
            case "vision": config.visionEnabled = (value != "0" && value.lowercased() != "false")
            case "web": config.liveWebSearchEnabled = (value != "0" && value.lowercased() != "false")
            default: break
            }
        }
        return config.isReady ? config : nil
    }

    // MARK: - 存取（v5.0.5：支持动态共享 Keychain + App Group 非敏感配置镜像；写失败绝不回落明文且不误删有效旧配置）

    private static let keychainService = "com.example.goutouinput.credentials.v2"
    private static let keychainAccount = "goutou.ai.apiKey"
    private static let webSearchKeychainAccount = "goutou.web.searchKey"
    private static let brainTokenKeychainAccount = "goutou.brain.serverToken"

    struct KeychainBackend {
        var write: (String) -> Bool
        var read: () -> String?
        var delete: () -> Bool

        static let live = KeychainBackend(
            write: { GoutouConfig.defaultSaveKeychainSecret($0, account: GoutouConfig.keychainAccount) },
            read: { GoutouConfig.defaultReadKeychainSecret(account: GoutouConfig.keychainAccount) },
            delete: { GoutouConfig.defaultDeleteKeychainSecret(account: GoutouConfig.keychainAccount) }
        )

        static let liveWebSearch = KeychainBackend(
            write: { GoutouConfig.defaultSaveKeychainSecret($0, account: GoutouConfig.webSearchKeychainAccount) },
            read: { GoutouConfig.defaultReadKeychainSecret(account: GoutouConfig.webSearchKeychainAccount) },
            delete: { GoutouConfig.defaultDeleteKeychainSecret(account: GoutouConfig.webSearchKeychainAccount) }
        )

        static let liveBrainToken = KeychainBackend(
            write: { GoutouConfig.defaultSaveKeychainSecret($0, account: GoutouConfig.brainTokenKeychainAccount) },
            read: { GoutouConfig.defaultReadKeychainSecret(account: GoutouConfig.brainTokenKeychainAccount) },
            delete: { GoutouConfig.defaultDeleteKeychainSecret(account: GoutouConfig.brainTokenKeychainAccount) }
        )
    }

    /// 生产环境默认使用 `.live` 系统 Keychain；仅限测试隔离场景临时替换并在 defer 中恢复 `.live`。
    static var keychainBackend: KeychainBackend = .live
    static var webSearchKeychainBackend: KeychainBackend = .liveWebSearch
    static var brainTokenKeychainBackend: KeychainBackend = .liveBrainToken

    private static func sharedMirrorDefaultsIfAvailable() -> UserDefaults? {
        guard SharedConstants.isSharedContainerAvailable else { return nil }
        return UserDefaults(suiteName: SharedConstants.appGroupID)
    }

    static func load(from defaults: UserDefaults = .standard) -> GoutouConfig? {
        var rawData = defaults.data(forKey: storageKey)
        if defaults === UserDefaults.standard, let shared = sharedMirrorDefaultsIfAvailable() {
            let localTS = defaults.double(forKey: updatedAtKey)
            let sharedTS = shared.double(forKey: updatedAtKey)
            if let sharedData = shared.data(forKey: storageKey),
               (rawData == nil || sharedTS > localTS) {
                rawData = sharedData
                defaults.set(sharedData, forKey: storageKey)
                defaults.set(sharedTS, forKey: updatedAtKey)
            }
        }
        guard let data = rawData,
              var cfg = try? JSONDecoder().decode(GoutouConfig.self, from: data) else {
            return nil
        }
        // 仅使用 .standard 时启用进程/共享 Keychain 凭据保护与旧版明文原地迁移（测试用独立 suiteName 保持隔离行为）
        if defaults === UserDefaults.standard {
            let legacyPlainKey = cfg.apiKey.trimmed
            if !legacyPlainKey.isEmpty {
                // 旧版明文配置迁移：先写 Keychain 并回读核验成功后，再清理 UserDefaults 明文；
                // 若迁移阶段 Keychain 暂不可用，不误删旧配置，仍返回当前配置保障已配置设备可用。
                cfg.apiKey = legacyPlainKey
                if keychainBackend.write(legacyPlainKey), keychainBackend.read() == legacyPlainKey {
                    var scrubbed = cfg
                    scrubbed.apiKey = ""
                    scrubbed.webSearchAPIKey = ""
                    scrubbed.brainServerToken = ""
                    if let scrubbedData = try? JSONEncoder().encode(scrubbed) {
                        defaults.set(scrubbedData, forKey: storageKey)
                    }
                }
            } else if let protectedKey = keychainBackend.read()?.trimmed, !protectedKey.isEmpty {
                cfg.apiKey = protectedKey
            } else {
                cfg.apiKey = ""
            }

            let legacySearchKey = cfg.webSearchAPIKey.trimmed
            if !legacySearchKey.isEmpty {
                cfg.webSearchAPIKey = legacySearchKey
                _ = webSearchKeychainBackend.write(legacySearchKey)
            } else if let savedSearchKey = webSearchKeychainBackend.read()?.trimmed, !savedSearchKey.isEmpty {
                cfg.webSearchAPIKey = savedSearchKey
            } else {
                cfg.webSearchAPIKey = ""
            }

            let legacyBrainToken = cfg.brainServerToken.trimmed
            if !legacyBrainToken.isEmpty {
                cfg.brainServerToken = legacyBrainToken
                _ = brainTokenKeychainBackend.write(legacyBrainToken)
            } else if let savedBrainToken = brainTokenKeychainBackend.read()?.trimmed, !savedBrainToken.isEmpty {
                cfg.brainServerToken = savedBrainToken
            } else {
                cfg.brainServerToken = ""
            }
        }
        return cfg
    }

    /// 读取当前生效的现实联网检索凭据（绝不打印或外传）。
    static func loadSharedWebSearchCredentials(from defaults: UserDefaults = .standard) -> (provider: String, apiKey: String) {
        let cfg = load(from: defaults) ?? .empty
        let provider = cfg.webSearchProvider.trimmed.lowercased()
        return (provider.isEmpty ? "auto" : provider, cfg.webSearchAPIKey.trimmed)
    }

    /// 保存配置到本地存储（当动态 App Group 容器真实可用时，自动同步脱敏元配置到 App Group + 密钥到共享 Keychain）。
    @discardableResult
    func save(to defaults: UserDefaults = .standard) -> Bool {
        if defaults !== UserDefaults.standard {
            guard let data = try? JSONEncoder().encode(self) else { return false }
            defaults.set(data, forKey: Self.storageKey)
            return true
        }

        let normalizedKey = apiKey.trimmed
        let normalizedSearchKey = webSearchAPIKey.trimmed
        let normalizedBrainToken = brainServerToken.trimmed
        var toPersist = self
        toPersist.baseURL = baseURL.trimmed
        toPersist.model = model.trimmed
        toPersist.fastModel = fastModel.trimmed
        toPersist.deepModel = deepModel.trimmed
        toPersist.visionModel = visionModel.trimmed
        toPersist.brainServerURL = brainServerURL.trimmed
        toPersist.webSearchProvider = webSearchProvider.trimmed.isEmpty ? "auto" : webSearchProvider.trimmed.lowercased()
        // 生产环境 UserDefaults 永远不存明文 apiKey / webSearchAPIKey / brainServerToken
        toPersist.apiKey = ""
        toPersist.webSearchAPIKey = ""
        toPersist.brainServerToken = ""
        guard let data = try? JSONEncoder().encode(toPersist) else { return false }

        if !normalizedKey.isEmpty {
            let previousKey = Self.keychainBackend.read()
            guard Self.keychainBackend.write(normalizedKey) else {
                return false
            }
            guard Self.keychainBackend.read() == normalizedKey else {
                // 回读核验异常：尽量恢复原密钥且绝不覆写 UserDefaults 或回落明文
                if let previousKey, !previousKey.isEmpty {
                    _ = Self.keychainBackend.write(previousKey)
                }
                return false
            }
        } else {
            // 无密钥服务保存时同步清理旧 Keychain 密钥；清理失败时不覆写旧配置
            guard Self.keychainBackend.delete() else {
                return false
            }
        }

        if !normalizedSearchKey.isEmpty {
            _ = Self.webSearchKeychainBackend.write(normalizedSearchKey)
        } else {
            _ = Self.webSearchKeychainBackend.delete()
        }

        if !normalizedBrainToken.isEmpty {
            _ = Self.brainTokenKeychainBackend.write(normalizedBrainToken)
        } else {
            _ = Self.brainTokenKeychainBackend.delete()
        }

        let nowTS = Date().timeIntervalSince1970
        defaults.set(data, forKey: Self.storageKey)
        defaults.set(nowTS, forKey: Self.updatedAtKey)
        if let shared = Self.sharedMirrorDefaultsIfAvailable() {
            shared.set(data, forKey: Self.storageKey)
            shared.set(nowTS, forKey: Self.updatedAtKey)
        }
        return true
    }

    @discardableResult
    static func clear(from defaults: UserDefaults = .standard) -> Bool {
        if defaults === UserDefaults.standard {
            let deletedKeychain = keychainBackend.delete()
            _ = webSearchKeychainBackend.delete()
            _ = brainTokenKeychainBackend.delete()
            defaults.removeObject(forKey: storageKey)
            defaults.removeObject(forKey: updatedAtKey)
            if let shared = sharedMirrorDefaultsIfAvailable() {
                shared.removeObject(forKey: storageKey)
                shared.removeObject(forKey: updatedAtKey)
            }
            return deletedKeychain
        }
        defaults.removeObject(forKey: storageKey)
        return true
    }

    private static func saveKeychainItem(_ secret: String, account: String, accessGroup: String?) -> OSStatus {
        #if canImport(Security)
        guard let data = secret.data(using: .utf8) else { return errSecParam }
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup, !accessGroup.isEmpty {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        let attributesToUpdate: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        ]
        let updateExisting: () -> OSStatus = {
            let status = SecItemUpdate(query as CFDictionary, attributesToUpdate as CFDictionary)
            if status == errSecParam {
                return SecItemUpdate(
                    query as CFDictionary,
                    [kSecValueData as String: data] as CFDictionary
                )
            }
            return status
        }
        let updateStatus = updateExisting()
        if updateStatus == errSecSuccess {
            return errSecSuccess
        }
        if updateStatus == errSecItemNotFound {
            var addQuery = query
            addQuery[kSecValueData as String] = data
            addQuery[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
            let addStatus = SecItemAdd(addQuery as CFDictionary, nil)
            if addStatus == errSecSuccess {
                return errSecSuccess
            }
            if addStatus == errSecDuplicateItem {
                return updateExisting()
            }
            return addStatus
        }
        return updateStatus
        #else
        return -1
        #endif
    }

    private static func readKeychainItem(account: String, accessGroup: String?) -> String? {
        #if canImport(Security)
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        if let accessGroup, !accessGroup.isEmpty {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
        #else
        return nil
        #endif
    }

    private static func deleteKeychainItem(account: String, accessGroup: String?) -> OSStatus {
        #if canImport(Security)
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: account,
        ]
        if let accessGroup, !accessGroup.isEmpty {
            query[kSecAttrAccessGroup as String] = accessGroup
        }
        return SecItemDelete(query as CFDictionary)
        #else
        return -1
        #endif
    }

    private static func defaultSaveKeychainSecret(_ secret: String, account: String) -> Bool {
        #if canImport(Security)
        if let sharedGroup = SharedConstants.sharedKeychainAccessGroup {
            let sharedStatus = saveKeychainItem(secret, account: account, accessGroup: sharedGroup)
            if sharedStatus == errSecSuccess {
                // 同时保持进程本地备份，确保任何重签场景都不丢密钥
                _ = saveKeychainItem(secret, account: account, accessGroup: nil)
                return true
            }
        }
        return saveKeychainItem(secret, account: account, accessGroup: nil) == errSecSuccess
        #else
        return false
        #endif
    }

    private static func defaultReadKeychainSecret(account: String) -> String? {
        #if canImport(Security)
        if let sharedGroup = SharedConstants.sharedKeychainAccessGroup {
            if let sharedValue = readKeychainItem(account: account, accessGroup: sharedGroup), !sharedValue.isEmpty {
                return sharedValue
            }
            // 本地有旧密钥时无缝镜像升格进共享 Keychain，让主 App 与键盘开箱免重配
            if let localValue = readKeychainItem(account: account, accessGroup: nil), !localValue.isEmpty {
                _ = saveKeychainItem(localValue, account: account, accessGroup: sharedGroup)
                return localValue
            }
            return nil
        }
        return readKeychainItem(account: account, accessGroup: nil)
        #else
        return nil
        #endif
    }

    private static func defaultDeleteKeychainSecret(account: String) -> Bool {
        #if canImport(Security)
        if let sharedGroup = SharedConstants.sharedKeychainAccessGroup {
            _ = deleteKeychainItem(account: account, accessGroup: sharedGroup)
        }
        let localStatus = deleteKeychainItem(account: account, accessGroup: nil)
        return localStatus == errSecSuccess || localStatus == errSecItemNotFound
        #else
        return false
        #endif
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
