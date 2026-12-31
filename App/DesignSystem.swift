import SwiftUI
import UIKit

// MARK: - 颜色与动效系统（Apple 极简旗舰设计语言，全面兼容 iOS 16+）

extension Color {
    init(hex: UInt32, alpha: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: alpha
        )
    }

    static let goutouAmber = Color(hex: 0xF58220)
    static let goutouIndigo = Color(hex: 0x4F46E5)
    static let goutouCard = Color(uiColor: .secondarySystemGroupedBackground)
    static let goutouGroupedBg = Color(uiColor: .systemGroupedBackground)
}

enum AppHaptics {
    static func light() {
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    static func medium() {
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }

    static func success() {
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
}

/// 苹果触感按压缩放按钮样式（流畅弹簧回弹）
struct PressScaleButtonStyle: ButtonStyle {
    var scale: CGFloat = 0.965

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? scale : 1.0)
            .opacity(configuration.isPressed ? 0.92 : 1.0)
            .animation(.spring(response: 0.26, dampingFraction: 0.72), value: configuration.isPressed)
    }
}

/// 苹果健康/健身风格的关系温度环
struct WarmthRingView: View {
    let score: Int
    var size: CGFloat = 58
    var lineWidth: CGFloat = 6

    @State private var animatedProgress: Double = 0

    private var progress: Double {
        Double(min(100, max(0, score))) / 100.0
    }

    private var ringGradient: AngularGradient {
        AngularGradient(
            colors: [Color(hex: 0xF59E0B), Color(hex: 0xEC4899), Color(hex: 0x8B5CF6), Color(hex: 0xF59E0B)],
            center: .center
        )
    }

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.primary.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: animatedProgress)
                .stroke(ringGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                .rotationEffect(.degrees(-90))
            VStack(spacing: 0) {
                Text("\(score)")
                    .font(.system(size: size * 0.30, weight: .bold, design: .rounded))
                    .foregroundStyle(.primary)
                Text("温度")
                    .font(.system(size: max(8, size * 0.14), weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
        .onAppear {
            withAnimation(.spring(response: 0.85, dampingFraction: 0.78)) {
                animatedProgress = progress
            }
        }
        .onChange(of: score) { _ in
            withAnimation(.spring(response: 0.65, dampingFraction: 0.8)) {
                animatedProgress = progress
            }
        }
    }
}

/// 呼吸流光动态背景（用于旗舰 Hero 卡片）
struct BreathingAuroraBackground: View {
    @State private var animate = false

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0x161426), Color(hex: 0x261E3F), Color(hex: 0x1A1828)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Circle()
                .fill(Color.goutouAmber.opacity(0.42))
                .frame(width: 220, height: 220)
                .blur(radius: 56)
                .offset(x: animate ? 80 : -70, y: animate ? -50 : 30)
            Circle()
                .fill(Color(hex: 0x3B82F6).opacity(0.36))
                .frame(width: 200, height: 200)
                .blur(radius: 54)
                .offset(x: animate ? -70 : 85, y: animate ? 45 : -35)
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 5.5).repeatForever(autoreverses: true)) {
                animate = true
            }
        }
    }
}

/// 方案 A「背面轻点 / 操作按钮 无感出下一句」一次性配置向导页
struct BackTapGuideSheet: View {
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    // 定制硬件渲染插画
                    ZStack(alignment: .bottomLeading) {
                        Image("ShortcutGuideArt")
                            .resizable()
                            .scaledToFill()
                            .frame(height: 186)
                            .clipped()
                            .overlay(
                                LinearGradient(
                                    colors: [.clear, .black.opacity(0.68)],
                                    startPoint: .center,
                                    endPoint: .bottom
                                )
                            )
                        VStack(alignment: .leading, spacing: 4) {
                            Text("零跳转 · 2 秒出 6 行原声回复")
                                .font(.caption.weight(.semibold))
                                .padding(.horizontal, 9)
                                .padding(.vertical, 3)
                                .background(Color.goutouAmber)
                                .foregroundStyle(.white)
                                .clipShape(Capsule())
                            Text("不切微信 · 操作按钮保留静音同时识屏")
                                .font(.title3.weight(.bold))
                                .foregroundStyle(.white)
                        }
                        .padding(16)
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))

                    VStack(spacing: 12) {
                        guideStep(
                            num: "1",
                            title: "⚡ 标准推荐：新建「狗头识屏」4 步快捷指令（点键盘 ⚡ 直接用）",
                            detail: "打开苹果「快捷指令」App，新建并严格命名为「狗头识屏」，按顺序添加 4 步：\n① 打开 App → 选择「微信」\n② 等待 → 1 秒\n③ 截屏（纯内存抓取，绝不存相册）\n④ 狗头军师 · 无感识屏出下一句（屏幕画面=截屏，关闭「运行时显示」）\n💡 满血开发者签名（App Group 直连）这 4 步即刻完毕！如用免费侧载，可在末尾追加第 5 步：「拷贝至剪贴板（内容=无感识屏出下一句）」。"
                        )
                        guideStep(
                            num: "2",
                            title: "🏆 进阶零跳转：操作按钮「静音 + 原地识屏」双合一",
                            detail: "不想切屏或不想牺牲静音键？新建一条快捷指令绑定到「设置 → 操作按钮」：\n①「获取当前 App」\n②「如果」当前 App 是「微信」：直接执行「截屏」→「无感识屏出下一句（关闭运行时显示）」\n③「否则」：切换「静音模式」\n效果：平时按=静音/响铃，在微信里按=零跳转 2 秒原地弹出 4 条原话！"
                        )
                        guideStep(
                            num: "3",
                            title: "轻点背面 / 小白点 · 纯 2 步极速版",
                            detail: "如果你习惯「轻点背面两下」或「辅助触控（小白点）」触发，快捷指令里删掉「打开微信」和「等待 1 秒」，只留「截屏」+「无感识屏出下一句（关闭运行时显示）」（免费侧载再加「拷贝至剪贴板」），最快 2 秒出句！"
                        )
                        guideStep(
                            num: "4",
                            title: "⚡ 提速秘籍：权限与极速识屏",
                            detail: "• 在「系统设置 → 通用 → 键盘 → 狗头军师」打开「允许完全访问」；\n• 在「系统设置 → 狗头军师 → 从其他 App 粘贴」选「允许」；\n• 键盘名与快捷指令名如有自定义，可在「我的 → 键盘手感与皮肤 → 高级参数」随时修改。"
                        )
                    }

                    HStack(spacing: 12) {
                        Button {
                            AppHaptics.medium()
                            if let url = URL(string: "shortcuts://") {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("打开快捷指令", systemImage: "square.stack.3d.up.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color.accentColor)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(PressScaleButtonStyle())

                        Button {
                            AppHaptics.light()
                            if let url = URL(string: UIApplication.openSettingsURLString) {
                                UIApplication.shared.open(url)
                            }
                        } label: {
                            Label("系统设置", systemImage: "gearshape.fill")
                                .font(.subheadline.weight(.semibold))
                                .frame(maxWidth: .infinity)
                                .padding(.vertical, 13)
                                .background(Color.goutouCard)
                                .foregroundStyle(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(PressScaleButtonStyle())
                    }
                }
                .padding(16)
            }
            .background(Color.goutouGroupedBg.ignoresSafeArea())
            .navigationTitle("无感识屏配置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") { dismiss() }
                }
            }
        }
    }

    private func guideStep(num: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(num)
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.white)
                .frame(width: 26, height: 26)
                .background(Color.goutouAmber)
                .clipShape(Circle())
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(14)
        .background(Color.goutouCard)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }
}
