import SwiftUI
import UIKit

/// Tab 3：极简苹果原生设置页（把开发/实验功能收进二级实验室，主页面保持克制干净）。
struct SettingsTabView: View {
    let config: GoutouConfig
    let onOpenAPIConfig: () -> Void

    private var version: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.1.0"
    }

    private var buildNumber: String {
        Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button {
                        openSystemSettings()
                    } label: {
                        HStack {
                            Label("前往系统设置开启键盘", systemImage: "keyboard.badge.ellipsis")
                            Spacer()
                            Image(systemName: "arrow.up.forward")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                } header: {
                    Text("系统键盘")
                } footer: {
                    Text("在系统设置中开启「狗头军师」键盘并打开「允许完全访问」，军师即可读取剪贴板并请求你配置的模型。")
                }

                Section {
                    Button(action: onOpenAPIConfig) {
                        HStack {
                            Label("当前模型接口", systemImage: "cpu")
                                .foregroundStyle(.primary)
                            Spacer()
                            Text(config.isReady ? config.model.trimmed : "未配置")
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                            Image(systemName: "chevron.right")
                                .font(.caption.weight(.semibold))
                                .foregroundStyle(.tertiary)
                        }
                    }
                } header: {
                    Text("AI 服务")
                }

                Section {
                    NavigationLink {
                        LabsView()
                    } label: {
                        Label("实验室与诊断", systemImage: "flask")
                    }
                } header: {
                    Text("高级")
                }

                Section {
                    LabeledContent("版本", value: "v\(version) (\(buildNumber))")
                    LabeledContent("本地词库", value: "约 2 万词 + 2 万汉字")
                    LabeledContent("数据隐私", value: "Key 与聊天仅存本机")
                } header: {
                    Text("关于")
                }
            }
            .listStyle(.insetGrouped)
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.large)
        }
    }

    private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

/// 二级实验室页：把面向开发/高版本系统的调试项收在这里，不污染首页。
private struct LabsView: View {
    var body: some View {
        List {
            Section {
                NavigationLink {
                    LiveScreenCaptureView()
                } label: {
                    Label("动态屏幕识别（需 iOS 27+）", systemImage: "record.circle")
                }

                NavigationLink {
                    AppGroupDiagnosticView()
                } label: {
                    Label("App Group 诊断", systemImage: "wrench.and.screwdriver")
                }
            } footer: {
                Text("免费个人 Apple ID 签名不支持自定义 App Group，接口配置与聊天分析可通过剪贴板正常使用。")
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("实验室")
        .navigationBarTitleDisplayMode(.inline)
    }
}
