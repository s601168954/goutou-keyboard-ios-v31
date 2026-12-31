import Foundation

/// 运行时动态发现 App Group 与共享 Keychain 组（零隐私硬编码）：
/// - 真机上自动解析主包/扩展内嵌的 `embedded.mobileprovision` 权限清单；
/// - 优先选用本进程真实可达的 `group.*` 容器（免费侧载或模拟器未签容器时平滑回退默认组并走剪贴板安全胶囊）。
enum SharedConstants {
    static let defaultFallbackAppGroupID = "group.GDK748UUB7.pOgtZpt"

    struct ProvisioningEntitlements: Equatable {
        var applicationGroups: [String]
        var teamIdentifier: String?
        var keychainAccessGroups: [String]

        init(
            applicationGroups: [String] = [],
            teamIdentifier: String? = nil,
            keychainAccessGroups: [String] = []
        ) {
            self.applicationGroups = applicationGroups
            self.teamIdentifier = teamIdentifier
            self.keychainAccessGroups = keychainAccessGroups
        }
    }

    struct ResolvedGroupInfo: Equatable {
        let appGroupID: String
        let sourceDescription: String
        let detectedTeamID: String?
        let sharedKeychainAccessGroup: String?
        let containerReachable: Bool
    }

    /// 纯 Foundation 解析 `.mobileprovision`（CMS/PKCS#7 包裹的 XML Plist），不依赖 Security.framework 私有接口。
    static func parseProvisioningEntitlements(from data: Data) -> ProvisioningEntitlements? {
        guard !data.isEmpty else { return nil }
        let startMarker = Data("<?xml".utf8)
        let altStartMarker = Data("<plist".utf8)
        let endMarker = Data("</plist>".utf8)

        let startRange = data.range(of: startMarker) ?? data.range(of: altStartMarker)
        guard let sRange = startRange,
              let eRange = data.range(of: endMarker, options: [], in: sRange.lowerBound..<data.endIndex) else {
            return nil
        }

        let xmlData = data.subdata(in: sRange.lowerBound..<eRange.upperBound)
        guard let plist = try? PropertyListSerialization.propertyList(from: xmlData, options: [], format: nil) as? [String: Any] else {
            return nil
        }

        let entitlements = plist["Entitlements"] as? [String: Any] ?? [:]
        let rawGroups = entitlements["com.apple.security.application-groups"] as? [String] ?? []
        let appGroups = rawGroups
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix("group.") && !$0.contains("*") }

        let teamFromEnt = (entitlements["com.apple.developer.team-identifier"] as? String)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let teamFromRoot = (plist["TeamIdentifier"] as? [String])?.first?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let teamID: String? = {
            if let t = teamFromEnt, !t.isEmpty { return t }
            if let t = teamFromRoot, !t.isEmpty { return t }
            return nil
        }()

        let rawKeychain = entitlements["keychain-access-groups"] as? [String] ?? []
        let keychainGroups = rawKeychain
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }

        return ProvisioningEntitlements(
            applicationGroups: appGroups,
            teamIdentifier: teamID,
            keychainAccessGroups: keychainGroups
        )
    }

    static func resolveGroupInfo(
        provisioningData: Data?,
        containerLookup: (String) -> URL? = {
            FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: $0)
        }
    ) -> ResolvedGroupInfo {
        let parsed = provisioningData.flatMap { parseProvisioningEntitlements(from: $0) }
        let teamID = parsed?.teamIdentifier
        let sharedKeychainGroup: String? = {
            guard let groups = parsed?.keychainAccessGroups, !groups.isEmpty else { return nil }
            let appGroups = groups.filter { !$0.hasPrefix("com.apple.") }
            if let explicit = appGroups.first(where: { group in
                guard !group.hasSuffix(".*") && group.contains(".") else { return false }
                if let tid = teamID, !tid.isEmpty {
                    return group.hasPrefix("\(tid).")
                }
                return true
            }) {
                return explicit
            }
            if let tid = teamID, !tid.isEmpty, appGroups.contains("\(tid).*") {
                return "\(tid).goutouinput.shared"
            }
            return nil
        }()

        if let candidates = parsed?.applicationGroups, !candidates.isEmpty {
            if let reachable = candidates.first(where: { containerLookup($0) != nil }) {
                return ResolvedGroupInfo(
                    appGroupID: reachable,
                    sourceDescription: "描述文件动态发现（容器已连通）",
                    detectedTeamID: teamID,
                    sharedKeychainAccessGroup: sharedKeychainGroup,
                    containerReachable: true
                )
            }
            return ResolvedGroupInfo(
                appGroupID: candidates[0],
                sourceDescription: "描述文件声明（当前进程容器未挂载）",
                detectedTeamID: teamID,
                sharedKeychainAccessGroup: sharedKeychainGroup,
                containerReachable: false
            )
        }

        let fallbackReachable = containerLookup(defaultFallbackAppGroupID) != nil
        return ResolvedGroupInfo(
            appGroupID: defaultFallbackAppGroupID,
            sourceDescription: fallbackReachable ? "默认组（容器已连通）" : "默认回退组（剪贴板胶囊降级）",
            detectedTeamID: teamID,
            sharedKeychainAccessGroup: sharedKeychainGroup,
            containerReachable: fallbackReachable
        )
    }

    static let resolvedInfo: ResolvedGroupInfo = {
        let data: Data? = Bundle.main.url(forResource: "embedded", withExtension: "mobileprovision")
            .flatMap { try? Data(contentsOf: $0) }
        return resolveGroupInfo(provisioningData: data)
    }()

    static var appGroupID: String { resolvedInfo.appGroupID }
    static var appGroupSourceDescription: String { resolvedInfo.sourceDescription }
    static var detectedTeamID: String? { resolvedInfo.detectedTeamID }
    static var sharedKeychainAccessGroup: String? { resolvedInfo.sharedKeychainAccessGroup }

    static func sharedContainerURL() -> URL? {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: appGroupID)
    }

    static var isSharedContainerAvailable: Bool {
        sharedContainerURL() != nil
    }

    static var sharedDefaults: UserDefaults? {
        isSharedContainerAvailable ? UserDefaults(suiteName: appGroupID) : nil
    }

    static let probeDirectory = "com.example.goutouinput.diagnostics"
    static let probeFilename = "app_group_probe.json"
    static let chatDirectory = "com.example.goutouinput.chat"
    static let latestChatFilename = "latest_chat.json"
    static let deltaDirectory = "com.example.goutouinput.bridge"
    static let keyboardDeltaFilename = "keyboard_delta_v1.json"
    static let metricsDirectory = "com.example.goutouinput.metrics"
    static let metricsFilename = "agent_metrics_v1.json"
}
