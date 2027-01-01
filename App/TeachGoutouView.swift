import SwiftUI

/// 「教它懂我」：原来散在设置里的画像、口癖、秘籍、技能插件四个入口合成一页。
/// 平时不用管：在键盘上选、改、发，它自己会学；这里只放想主动告诉它的东西。
struct TeachGoutouView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var showsMore = false

    var body: some View {
        List {
            Section {
                NavigationLink {
                    SelfProfileView()
                } label: {
                    row("我是谁", detail: vault.selfProfile.completionSummary, icon: "person.text.rectangle.fill", color: Color(hex: 0x07C160))
                }
                NavigationLink {
                    ToneDNATrainerView()
                } label: {
                    row("我怎么说话", detail: vault.toneDNA.maturityLevel.level, icon: "waveform", color: Color(hex: 0x10B981))
                }
            } footer: {
                Text("平时不用填。你在键盘上选了哪句、改成什么样、最后发了什么，它会自己学。")
            }

            Section {
                DisclosureGroup("更多", isExpanded: $showsMore) {
                    NavigationLink {
                        SkillLibraryView()
                    } label: {
                        row("军师秘籍", detail: "内置 73 篇，也可以写自己的", icon: "books.vertical.fill", color: Color.goutouAmber)
                    }
                    NavigationLink {
                        SkillStudioView()
                    } label: {
                        row("自定义技能", detail: "自己的人设和斜杠指令", icon: "wand.and.stars", color: Color(hex: 0x6366F1))
                    }
                }
            }
        }
        .navigationTitle("教它懂我")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ title: String, detail: String, icon: String, color: Color) -> some View {
        HStack(spacing: 12) {
            Image(systemName: icon)
                .foregroundStyle(color)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
    }
}
