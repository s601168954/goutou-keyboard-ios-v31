import SwiftUI
import UIKit

/// 无限自定义军师技能工坊 & 人设插件市场（v4.0.5）：
/// 12 套高阶插件一键开关 + 无限创建你自己的专属 Skill/微人设/斜杠指令，并实时同步进键盘扩展！
struct SkillStudioView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault
    @State private var skills: [GoutouCustomSkill] = GoutouSkillStudioStore.load()
    @State private var showingCreator = false
    @State private var newName = ""
    @State private var newCategory = "自定义"
    @State private var newTagline = ""
    @State private var newSlash = "/"
    @State private var newRule = ""
    @State private var toast: String?

    var body: some View {
        List {
            Section {
                HStack(spacing: 12) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .fill(Color.goutouAmber.opacity(0.16))
                            .frame(width: 44, height: 44)
                        Image(systemName: "wand.and.stars.inverse")
                            .font(.title3.weight(.bold))
                            .foregroundStyle(Color.goutouAmber)
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("无限技能工坊 · 已启用 \(skills.filter(\.isEnabled).count)/\(skills.count)")
                            .font(.subheadline.weight(.bold))
                        Text("启用的插件与自定义斜杠短令会自动同步到键盘！例如在微信打 `/催款` `/拉扯` `/清醒` 直接秒变神句。")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)

                Button {
                    AppHaptics.light()
                    showingCreator = true
                } label: {
                    Label("新建我的专属 Skill / 私人人设", systemImage: "plus.circle.fill")
                        .font(.subheadline.weight(.semibold))
                }
            }

            Section("全部插件（可自由开关与自定义）") {
                ForEach($skills) { $skill in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: skill.icon)
                                .foregroundStyle(Color.goutouAmber)
                            Text(skill.name)
                                .font(.subheadline.weight(.bold))
                            if !skill.slashTrigger.isEmpty {
                                Text(skill.slashTrigger)
                                    .font(.caption2.monospaced().weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.14))
                                    .foregroundStyle(Color.accentColor)
                                    .clipShape(Capsule())
                            }
                            Spacer()
                            Toggle("", isOn: $skill.isEnabled)
                                .labelsHidden()
                                .onChange(of: skill.isEnabled) { _ in
                                    saveAndSync()
                                }
                        }
                        Text(skill.tagline)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 3)
                }
                .onDelete { offsets in
                    skills.remove(atOffsets: offsets)
                    saveAndSync()
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("无限技能工坊")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .navigationBarTrailing) {
                Button("同步键盘") {
                    saveAndSync()
                    AppHaptics.success()
                    showToast("已将 \(skills.filter(\.isEnabled).count) 套激活技能同步到键盘")
                }
            }
        }
        .sheet(isPresented: $showingCreator) {
            NavigationStack {
                Form {
                    Section("基础信息") {
                        TextField("技能名称（如：毒舌闺蜜 / 霸气谈薪）", text: $newName)
                        TextField("一句话简介", text: $newTagline)
                        TextField("自定义斜杠指令（如：/谈薪）", text: $newSlash)
                    }
                    Section("核心策略指令（AI 将严格遵守）") {
                        TextEditor(text: $newRule)
                            .frame(minHeight: 120)
                    }
                }
                .navigationTitle("捏一个新技能")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("取消") { showingCreator = false }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("保存并启用") {
                            let created = GoutouCustomSkill(
                                name: newName.trimmingCharacters(in: .whitespacesAndNewlines),
                                icon: "sparkles",
                                category: newCategory,
                                tagline: newTagline.isEmpty ? "用户专属定制军师技能" : newTagline,
                                systemRule: newRule.trimmingCharacters(in: .whitespacesAndNewlines),
                                slashTrigger: newSlash.count > 1 ? newSlash.trimmingCharacters(in: .whitespaces) : "",
                                isEnabled: true,
                                isBuiltIn: false
                            )
                            skills.insert(created, at: 0)
                            saveAndSync()
                            newName = ""; newTagline = ""; newSlash = "/"; newRule = ""
                            showingCreator = false
                            AppHaptics.success()
                            showToast("已创建并同步「\(created.name)」到键盘！")
                        }
                        .disabled(newName.trimmingCharacters(in: .whitespaces).isEmpty || newRule.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(.bottom, 16)
            }
        }
    }

    private func saveAndSync() {
        GoutouSkillStudioStore.save(skills)
        vault.customSkills = skills
        vault.syncPrefsAndPersonToKeyboard()
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) { withAnimation { toast = nil } }
    }
}
