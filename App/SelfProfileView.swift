import SwiftUI
import UIKit

/// 🪪 我的真实档案（Self OS）+ 键盘 1 秒调教品味铁律管理页（v5.0.0）。
/// 智能体同时懂「你是谁」和「你讨厌什么油腻套话」，所有约会提议、日常聊天和朋友圈诱饵 100% 贴合你的真实生活。
struct SelfProfileView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var newRuleText = ""
    @State private var savedToast = false
    @State private var initialFieldsFingerprint = ""

    var body: some View {
        List {
            Section {
                TextField("你的常用称呼 / 昵称（可选）", text: $vault.selfProfile.nickname)
                TextField("所在城市（如：上海 / 杭州 / 深圳，供联网搜约会去处）", text: $vault.selfProfile.city)
                TextField("职业与作息（如：互联网产品，周中忙周末自由）", text: $vault.selfProfile.occupation)
                TextField("真实爱好与日常（如：健身、看展、吃日料、开车兜风）", text: $vault.selfProfile.hobbiesAndLifestyle, axis: .vertical)
                    .lineLimit(2...4)
                TextField("性格底色（如：偏松弛冷幽默、不爱发长语音）", text: $vault.selfProfile.personalityStyle, axis: .vertical)
                    .lineLimit(2...3)
                TextField("近期真实生活动态（如：这周准备去成都出差）", text: $vault.selfProfile.recentLifeStatus, axis: .vertical)
                    .lineLimit(2...3)
                TextField("你的聊天原则/底线（如：绝不卑微讨好、不发土味情话）", text: $vault.selfProfile.datingBoundary, axis: .vertical)
                    .lineLimit(2...3)
            } header: {
                Text("我的真实生活档案（Self OS）")
            } footer: {
                Text("填写后智能体将 100% 基于你的真实城市、作息和爱好出句与策划朋友圈，绝不胡编不存在的宠物或咖啡习惯。")
            }

            Section {
                if vault.tasteMemory.rules.isEmpty {
                    Text("在微信键盘点「✂️更短 / 🔥更撩 / 🚫别油」等 1 秒调教按钮时，你的品味铁律会自动沉淀在这里。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(vault.tasteMemory.rules, id: \.self) { rule in
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.seal.fill")
                                .foregroundStyle(Color(hex: 0x07C160))
                                .font(.caption)
                            Text(rule)
                                .font(.subheadline)
                            Spacer()
                            Button {
                                AppHaptics.light()
                                vault.tasteMemory.removeRule(rule)
                                vault.tasteMemory.save()
                                GoutouProfileMirror.publish(selfProfile: vault.selfProfile, tasteMemory: vault.tasteMemory, toneDNA: vault.toneDNA, resetTaste: true)
                                vault.syncPrefsAndPersonToKeyboard()
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(.secondary)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                HStack(spacing: 8) {
                    TextField("手动加一条死规矩（如：别用感叹号和哈哈）", text: $newRuleText)
                        .font(.subheadline)
                    Button("添加") {
                        let clean = newRuleText.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard !clean.isEmpty else { return }
                        AppHaptics.medium()
                        vault.tasteMemory.addRule(clean)
                        vault.tasteMemory.save()
                        vault.syncPrefsAndPersonToKeyboard()
                        newRuleText = ""
                    }
                    .font(.subheadline.weight(.semibold))
                    .disabled(newRuleText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } header: {
                Text("已学习的品味铁律（Taste Memory）")
            } footer: {
                Text("这些铁律拥有最高优先级，App 与微信键盘生成每一句回复都会严格遵守。")
            }

            Section {
                Button {
                    AppHaptics.success()
                    vault.selfProfile.updatedAt = Date()
                    vault.selfProfile.save()
                    vault.tasteMemory.save()
                    vault.syncPrefsAndPersonToKeyboard()
                    savedToast = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
                        savedToast = false
                    }
                } label: {
                    HStack {
                        Spacer()
                        Label(savedToast ? "已保存并同步到微信键盘 ✓" : "保存并同步到微信键盘", systemImage: "checkmark.circle.fill")
                            .font(.headline)
                            .foregroundStyle(.white)
                        Spacer()
                    }
                    .padding(.vertical, 6)
                }
                .listRowBackground(savedToast ? Color.green : Color(hex: 0x07C160))
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("我的档案与品味")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear {
            initialFieldsFingerprint = currentFieldsFingerprint
        }
        .onDisappear {
            if currentFieldsFingerprint != initialFieldsFingerprint {
                vault.selfProfile.updatedAt = Date()
                vault.selfProfile.save()
                vault.tasteMemory.save()
                vault.syncPrefsAndPersonToKeyboard()
                initialFieldsFingerprint = currentFieldsFingerprint
            }
        }
    }

    private var currentFieldsFingerprint: String {
        [
            vault.selfProfile.nickname,
            vault.selfProfile.city,
            vault.selfProfile.occupation,
            vault.selfProfile.hobbiesAndLifestyle,
            vault.selfProfile.personalityStyle,
            vault.selfProfile.recentLifeStatus,
            vault.selfProfile.datingBoundary,
        ].joined(separator: "\u{1F}")
    }
}
