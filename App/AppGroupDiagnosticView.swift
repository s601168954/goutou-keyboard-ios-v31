import SwiftUI

struct AppGroupDiagnosticView: View {
    @State private var status = "尚未写入"
    @State private var timestamp = "—"
    @State private var containerAvailable = false
    @State private var metrics: GoutouAgentMetricsSnapshot = GoutouAgentMetricsStore.shared.snapshot()
    private let diagnostics = AppGroupDiagnostics()

    var body: some View {
        Form {
            Section {
                LabeledContent("App Group ID", value: SharedConstants.appGroupID)
                LabeledContent("发现来源", value: SharedConstants.appGroupSourceDescription)
                LabeledContent("共享容器", value: containerAvailable ? "✅ 已连通可用" : "⚠️ 未挂载（剪贴板降级）")
                LabeledContent("共享 Keychain", value: SharedConstants.sharedKeychainAccessGroup ?? "进程独立存储")
                LabeledContent("测试文件", value: SharedConstants.probeFilename)
                Text(status)
                    .font(.footnote)
                Text("最近写入时间：\(timestamp)")
                    .font(.footnote)
                    .textSelection(.enabled)
                Button("写入测试数据") {
                    containerAvailable = diagnostics.sharedContainerURL() != nil
                    do {
                        let probe = try diagnostics.writeProbe()
                        timestamp = probe.timestamp
                        status = "主 App 写入成功；去键盘「军师 → 设置 → 读取 App Group 测试」核对时间。"
                    } catch { status = error.localizedDescription }
                }
            } header: { Text("双向共享通道诊断") }
            footer: {
                Text("自动解析签名描述文件中的 App Group 与共享 Keychain 组，零硬编码。连通后支持 0 剪贴板秒传与键盘记忆双向回流。")
            }

            Section {
                LabeledContent("主动护航展示 / 采纳", value: "\(metrics.proactiveShownCount) / \(metrics.proactiveAcceptedCount)\(metrics.proactiveAcceptRatePercent.map { " (\($0)%)" } ?? "")")
                LabeledContent("硬约束发前拦截", value: "\(metrics.hardConstraintBlockedCount) 次")
                LabeledContent("同音回溯纠错 / 留存", value: "\(metrics.backCorrectionAppliedCount) 次\(metrics.backCorrectionRetentionPercent.map { " · 留存 \($0)%" } ?? "")")
                LabeledContent("ReAct 自愈重试成功", value: "\(metrics.reactSelfHealSuccessCount) / \(metrics.reactSelfHealAttemptCount)")
                LabeledContent("流式首字延迟 P50 / P95", value: "\(metrics.sseFirstTokenP50Ms.map { "\($0)ms" } ?? "—") / \(metrics.sseFirstTokenP95Ms.map { "\($0)ms" } ?? "—")")
                Button("刷新指标") {
                    metrics = GoutouAgentMetricsStore.shared.snapshot()
                }
                Button("重置匿名计数", role: .destructive) {
                    GoutouAgentMetricsStore.shared.reset()
                    metrics = GoutouAgentMetricsStore.shared.snapshot()
                }
            } header: { Text("本地匿名智能体体验指标") }
            footer: {
                Text("仅统计本机匿名次数与毫秒延迟，绝不记录任何聊天原文、草稿或姓名。")
            }
        }
        .navigationTitle("App Group 与指标")
        .onAppear {
            containerAvailable = diagnostics.sharedContainerURL() != nil
            metrics = GoutouAgentMetricsStore.shared.snapshot()
        }
    }
}
