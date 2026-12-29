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
/// - 存哪里：**键盘扩展自己的 UserDefaults**（不走 App Group，免费账号也能用）。
/// - 在哪里填：宿主 App 的表单（那里能用系统键盘、能粘贴），点「复制配置」，
///   回键盘 ⚙ 面板点「从剪贴板导入」。key 全程只在这台手机上，不进仓库。
struct GoutouConfig: Codable, Equatable {
    var baseURL: String
    var model: String
    var apiKey: String
    var reasoningEffort: GoutouReasoningEffort = .auto
    /// v5.0.0：多模态视觉直读截屏（看懂照片/表情包/语音条；纯文本模型 400 自动无感降级纯 OCR）
    var visionEnabled: Bool = true
    /// v5.0.0：现实世界联网检索（聊到餐厅/电影/天气/热点时自动查真实世界，2s 超时不阻塞）
    var liveWebSearchEnabled: Bool = true

    static let storageKey = "goutou.ai.config"
    /// 导出文本的第一行，导入时用它认领剪贴板里的内容，避免误吃别的文本。
    static let marker = "GOUTOU-AI/1"

    static let empty = GoutouConfig(baseURL: "", model: "", apiKey: "", reasoningEffort: .auto)

    init(
        baseURL: String,
        model: String,
        apiKey: String,
        reasoningEffort: GoutouReasoningEffort = .auto,
        visionEnabled: Bool = true,
        liveWebSearchEnabled: Bool = true
    ) {
        self.baseURL = baseURL
        self.model = model
        self.apiKey = apiKey
        self.reasoningEffort = reasoningEffort
        self.visionEnabled = visionEnabled
        self.liveWebSearchEnabled = liveWebSearchEnabled
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        baseURL = (try? c.decode(String.self, forKey: .baseURL)) ?? ""
        model = (try? c.decode(String.self, forKey: .model)) ?? ""
        apiKey = (try? c.decode(String.self, forKey: .apiKey)) ?? ""
        reasoningEffort = (try? c.decode(GoutouReasoningEffort.self, forKey: .reasoningEffort)) ?? .auto
        visionEnabled = (try? c.decode(Bool.self, forKey: .visionEnabled)) ?? true
        liveWebSearchEnabled = (try? c.decode(Bool.self, forKey: .liveWebSearchEnabled)) ?? true
    }

    var isReady: Bool {
        !baseURL.trimmed.isEmpty && !model.trimmed.isEmpty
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

    // MARK: - 导出 / 导入（宿主 App → 剪贴板 → 键盘）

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

    // MARK: - 存取（v5.0.2：真机默认走本进程 Keychain 保护 API Key，确认回读后再清理 UserDefaults 明文）

    private static let keychainService = "com.example.goutouinput.credentials.v2"
    private static let keychainAccount = "goutou.ai.apiKey"

    static func load(from defaults: UserDefaults = .standard) -> GoutouConfig? {
        guard let data = defaults.data(forKey: storageKey),
              var cfg = try? JSONDecoder().decode(GoutouConfig.self, from: data) else {
            return nil
        }
        // 仅使用 .standard 时启用进程级 Keychain 凭据保护与原地迁移（测试用独立 suiteName 保持隔离纯内存行为）
        if defaults === UserDefaults.standard {
            if !cfg.apiKey.isEmpty {
                // 原地迁移：写入 Keychain 并验证回读成功后，再清除 UserDefaults 中的明文 Key
                if saveKeychainSecret(cfg.apiKey), readKeychainSecret() == cfg.apiKey {
                    var scrubbed = cfg
                    scrubbed.apiKey = ""
                    if let scrubbedData = try? JSONEncoder().encode(scrubbed) {
                        defaults.set(scrubbedData, forKey: storageKey)
                    }
                }
            } else if let protectedKey = readKeychainSecret(), !protectedKey.isEmpty {
                cfg.apiKey = protectedKey
            }
        }
        return cfg
    }

    func save(to defaults: UserDefaults = .standard) {
        var toPersist = self
        if defaults === UserDefaults.standard && !apiKey.isEmpty {
            if Self.saveKeychainSecret(apiKey), Self.readKeychainSecret() == apiKey {
                toPersist.apiKey = ""
            }
        }
        guard let data = try? JSONEncoder().encode(toPersist) else { return }
        defaults.set(data, forKey: Self.storageKey)
    }

    static func clear(from defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: storageKey)
        if defaults === UserDefaults.standard {
            deleteKeychainSecret()
        }
    }

    private static func saveKeychainSecret(_ secret: String) -> Bool {
        #if canImport(Security)
        guard let data = secret.data(using: .utf8) else { return false }
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        SecItemDelete(query as CFDictionary)
        var add = query
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        let status = SecItemAdd(add as CFDictionary, nil)
        return status == errSecSuccess
        #else
        return false
        #endif
    }

    private static func readKeychainSecret() -> String? {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var result: AnyObject?
        let status = SecItemCopyMatching(query as CFDictionary, &result)
        guard status == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
        #else
        return nil
        #endif
    }

    private static func deleteKeychainSecret() {
        #if canImport(Security)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
        ]
        SecItemDelete(query as CFDictionary)
        #endif
    }
}

extension String {
    var trimmed: String {
        trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
