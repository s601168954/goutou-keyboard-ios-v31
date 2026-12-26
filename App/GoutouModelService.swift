import Foundation

/// 常用 OpenAI 兼容服务商预设，方便一键填入 Base URL。
struct GoutouProviderPreset: Identifiable, Equatable {
    let id: String
    let name: String
    let baseURL: String
    let hint: String

    static let all: [GoutouProviderPreset] = [
        GoutouProviderPreset(id: "deepseek", name: "DeepSeek", baseURL: "https://api.deepseek.com/v1", hint: "deepseek-chat"),
        GoutouProviderPreset(id: "openai", name: "OpenAI", baseURL: "https://api.openai.com/v1", hint: "gpt-4o-mini"),
        GoutouProviderPreset(id: "siliconflow", name: "硅基流动", baseURL: "https://api.siliconflow.cn/v1", hint: "Qwen / DeepSeek"),
        GoutouProviderPreset(id: "openrouter", name: "OpenRouter", baseURL: "https://openrouter.ai/api/v1", hint: "多模型聚合"),
        GoutouProviderPreset(id: "moonshot", name: "Kimi", baseURL: "https://api.moonshot.cn/v1", hint: "moonshot-v1"),
        GoutouProviderPreset(id: "zhipu", name: "智谱 GLM", baseURL: "https://open.bigmodel.cn/api/paas/v4", hint: "glm-4-flash"),
    ]
}

enum GoutouModelFetchError: LocalizedError {
    case invalidURL
    case unauthorized
    case httpStatus(Int, String)
    case emptyList
    case invalidResponse
    case network(String)

    var errorDescription: String? {
        switch self {
        case .invalidURL:
            return "API 地址格式不正确，请以 https:// 开头。"
        case .unauthorized:
            return "API Key 鉴权失败（401），请检查 Key 是否正确。"
        case .httpStatus(let code, let detail):
            return detail.isEmpty ? "获取模型失败（HTTP \(code)），也可下方手动填写模型名。" : "HTTP \(code)：\(detail)"
        case .emptyList:
            return "接口未返回可用模型，可在下方手动填写模型名。"
        case .invalidResponse:
            return "返回格式无法识别，该中转可能未开放 /models，可手动填写模型名。"
        case .network(let message):
            return "网络连接失败：\(message)"
        }
    }
}

/// 通过 OpenAI 兼容 `GET /models` 拉取模型列表（自动尝试补全 `/v1/models`）。
enum GoutouModelService {

    static func fetchModels(baseURL rawBaseURL: String, apiKey rawAPIKey: String) async throws -> (models: [String], resolvedBaseURL: String) {
        let trimmedBase = normalizeInputBaseURL(rawBaseURL)
        guard !trimmedBase.isEmpty else { throw GoutouModelFetchError.invalidURL }

        let candidates = candidateURLPairs(for: trimmedBase)
        guard !candidates.isEmpty else { throw GoutouModelFetchError.invalidURL }

        var lastError: GoutouModelFetchError = .invalidURL

        for (modelsURL, normalizedBase) in candidates {
            do {
                let models = try await requestModels(url: modelsURL, apiKey: rawAPIKey.trimmed)
                if !models.isEmpty {
                    return (models, normalizedBase)
                }
                lastError = .emptyList
            } catch let error as GoutouModelFetchError {
                lastError = error
                // 401 鉴权失败不用换路径重试
                if case .unauthorized = error { throw error }
            } catch {
                lastError = .network(error.localizedDescription)
            }
        }
        throw lastError
    }

    private static func normalizeInputBaseURL(_ raw: String) -> String {
        var text = raw.trimmed
        while text.hasSuffix("/") { text.removeLast() }
        if text.lowercased().hasSuffix("/chat/completions") {
            text = String(text.dropLast("/chat/completions".count))
            while text.hasSuffix("/") { text.removeLast() }
        }
        if text.lowercased().hasSuffix("/models") {
            text = String(text.dropLast("/models".count))
            while text.hasSuffix("/") { text.removeLast() }
        }
        return text
    }

    private static func candidateURLPairs(for base: String) -> [(URL, String)] {
        var pairs: [(URL, String)] = []

        func appendIfValid(modelsString: String, resolvedBase: String) {
            guard let url = URL(string: modelsString),
                  let scheme = url.scheme?.lowercased(),
                  scheme == "https" || scheme == "http",
                  url.host != nil else { return }
            if !pairs.contains(where: { $0.0 == url }) {
                pairs.append((url, resolvedBase))
            }
        }

        // 先按用户填写的地址尝试 `<base>/models`
        appendIfValid(modelsString: "\(base)/models", resolvedBase: base)

        // 如果用户只填了根域名（例如 https://api.deepseek.com），自动补 `/v1/models` 作为备选
        if let parsed = URL(string: base), parsed.path.isEmpty || parsed.path == "/" {
            let withV1 = "\(base)/v1"
            appendIfValid(modelsString: "\(withV1)/models", resolvedBase: withV1)
        }

        return pairs
    }

    private static func requestModels(url: URL, apiKey: String) async throws -> [String] {
        var request = URLRequest(url: url)
        request.httpMethod = "GET"
        request.timeoutInterval = 20
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        if !apiKey.isEmpty {
            request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")
        }

        let sessionConfig = URLSessionConfiguration.ephemeral
        sessionConfig.timeoutIntervalForRequest = 20
        sessionConfig.timeoutIntervalForResource = 25
        let session = URLSession(configuration: sessionConfig)
        defer { session.finishTasksAndInvalidate() }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await session.data(for: request)
        } catch {
            throw GoutouModelFetchError.network(error.localizedDescription)
        }

        guard let http = response as? HTTPURLResponse else {
            throw GoutouModelFetchError.network("未收到有效响应")
        }

        if http.statusCode == 401 || http.statusCode == 403 {
            throw GoutouModelFetchError.unauthorized
        }
        guard (200...299).contains(http.statusCode) else {
            let message = extractErrorMessage(from: data)
            throw GoutouModelFetchError.httpStatus(http.statusCode, message)
        }

        return try parseModelIDs(from: data)
    }

    private static func extractErrorMessage(from data: Data) -> String {
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        if let err = root["error"] as? [String: Any], let msg = err["message"] as? String {
            return msg.trimmed
        }
        if let msg = root["message"] as? String {
            return msg.trimmed
        }
        return ""
    }

    private static func parseModelIDs(from data: Data) throws -> [String] {
        guard let json = try? JSONSerialization.jsonObject(with: data) else {
            throw GoutouModelFetchError.invalidResponse
        }

        var rawIDs: [String] = []

        if let root = json as? [String: Any] {
            if let items = root["data"] as? [[String: Any]] {
                rawIDs = items.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
            } else if let items = root["models"] as? [[String: Any]] {
                rawIDs = items.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
            } else if let strings = root["data"] as? [String] {
                rawIDs = strings
            } else if let strings = root["models"] as? [String] {
                rawIDs = strings
            }
        } else if let items = json as? [[String: Any]] {
            rawIDs = items.compactMap { ($0["id"] as? String) ?? ($0["name"] as? String) }
        } else if let strings = json as? [String] {
            rawIDs = strings
        }

        let cleaned = Array(Set(rawIDs.map { $0.trimmed }.filter { !$0.isEmpty }))
            .sorted { lhs, rhs in
                let lScore = priorityScore(for: lhs)
                let rScore = priorityScore(for: rhs)
                if lScore != rScore { return lScore < rScore }
                return lhs.localizedCaseInsensitiveCompare(rhs) == .orderedAscending
            }

        guard !cleaned.isEmpty else {
            throw GoutouModelFetchError.emptyList
        }
        return cleaned
    }

    /// 常见对话模型排前面，embedding / audio / tts / whisper / image 等排后面。
    private static func priorityScore(for id: String) -> Int {
        let lower = id.lowercased()
        let nonChatKeywords = ["embedding", "whisper", "tts", "dall-e", "moderation", "audio", "realtime", "transcribe", "rerank", "bge-", "flux"]
        if nonChatKeywords.contains(where: { lower.contains($0) }) {
            return 2
        }
        let preferredKeywords = ["deepseek-chat", "gpt-4o", "gpt-4.1", "gpt-5", "claude", "gemini", "qwen", "glm-4", "kimi", "moonshot"]
        if preferredKeywords.contains(where: { lower.contains($0) }) {
            return 0
        }
        return 1
    }
}
