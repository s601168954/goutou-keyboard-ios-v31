import SwiftUI

/// Pro 词库 & 机械键盘音效中心：
/// 1. 实时展示内置 30 万 Pro 词库 + 1.1 万 Bigram 联想 + 9.6 万词离线语义模型规模，并支持现场搜索 30 万词库；
/// 2. 一键开关「选词后上下文联想」「模糊音容错（z/zh, c/ch, s/sh, n/l, an/ang）」；
/// 3. 自定义快捷短语（如 `dz` → 地址、`wxh` → 微信号），同步到键盘瞬间上屏；
/// 4. 6 套高保真机械键盘按键音效试听与切换！
struct LexiconCenterView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    @State private var searchPinyin = ""
    @State private var searchResults: [String] = []
    @State private var newShortcut = ""
    @State private var newPhraseText = ""
    @State private var toastText: String?

    private var lexiconSizeMB: String {
        let bytes = GoutouLexiconPro.shared.totalBinaryBytes + GoutouSemanticEngine.shared.totalBinaryBytes
        return String(format: "%.1f MB", Double(bytes) / 1024.0 / 1024.0)
    }

    var body: some View {
        List {
            // 1. Pro 离线引擎规模总览
            Section {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Label("狗头 Pro 离线引擎矩阵", systemImage: "cpu.fill")
                            .font(.subheadline.weight(.bold))
                        Spacer()
                        Text(lexiconSizeMB)
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(Color(hex: 0x07C160).opacity(0.16))
                            .foregroundStyle(Color(hex: 0x07C160))
                            .clipShape(Capsule())
                    }

                    HStack(spacing: 8) {
                        metricBox(value: "\(GoutouLexiconPro.shared.entryKeyCount / 1000)k+", label: "Pro 拼音键")
                        metricBox(value: "\(GoutouLexiconPro.shared.bigramLeadCount / 1000)k+", label: "联想词链")
                        metricBox(value: "\(GoutouSemanticEngine.shared.vocabCount / 1000)k", label: "语义向量词")
                    }

                    Text("全量采用零拷贝 mmap 内存映射，键盘扩展启动 0ms 响应、运行内存 < 15MB 稳定不闪退。")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            } header: {
                Text("离线大词库与语义引擎")
            }

            // 2. 现场查 30 万词库
            Section {
                HStack {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("输入拼音测 30 万词库（如 shuangxiangbenfu）", text: $searchPinyin)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                        .onChange(of: searchPinyin) { val in
                            let clean = val.lowercased().filter { $0 >= "a" && $0 <= "z" }
                            if clean.count >= 2 {
                                let exact = GoutouLexiconPro.shared.exactWords(forPinyin: clean).map(\.word)
                                let pref = GoutouLexiconPro.shared.prefixWords(forPinyin: clean, limit: 12).map(\.word)
                                var merged: [String] = []
                                var seen = Set<String>()
                                for w in exact + pref where !seen.contains(w) {
                                    seen.insert(w)
                                    merged.append(w)
                                }
                                searchResults = merged
                            } else {
                                searchResults = []
                            }
                        }
                }
                if !searchResults.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(searchResults, id: \.self) { word in
                                Text(word)
                                    .font(.subheadline.weight(.medium))
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color(hex: 0x07C160).opacity(0.12))
                                    .foregroundStyle(Color(hex: 0x07C160))
                                    .clipShape(Capsule())
                            }
                        }
                        .padding(.vertical, 2)
                    }
                }
            } header: {
                Text("词库实时验证")
            }

            // 3. 输入法智能增强开关
            Section {
                Toggle(isOn: $vault.keyboardPrefs.bigramPredictionEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("微信同款「选词后即时联想」")
                        Text("上屏「晚上」自动推荐「好 / 吃什么 / 有空吗 / 早点睡」")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
                Toggle(isOn: $vault.keyboardPrefs.fuzzyPinyinEnabled) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("模糊音容错（z/zh · c/ch · s/sh · n/l · an/ang）")
                        Text("平翘舌、前后鼻音打错也能准确出词")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text("键盘智能增强")
            }

            // 4. 6 套高保真机械键盘音效试听
            Section {
                ForEach(GoutouSoundPack.allCases) { pack in
                    let active = vault.keyboardPrefs.soundPackID == pack.rawValue
                    Button {
                        vault.keyboardPrefs.soundPackID = pack.rawValue
                        vault.keyboardPrefs.save()
                        AppHaptics.light()
                        GoutouSoundEngine.shared.playPreview(pack: pack)
                    } label: {
                        HStack(spacing: 12) {
                            Image(systemName: pack.symbol)
                                .foregroundStyle(active ? Color(hex: 0x07C160) : Color.secondary)
                                .frame(width: 24)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(pack.title)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundStyle(.primary)
                                Text(pack.subtitle)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            if active {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(Color(hex: 0x07C160))
                            } else if pack != .off {
                                Text("试听")
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } header: {
                Text("机械键盘音效包（点击试听并选中）")
            }

            // 5. 自定义快捷短语
            Section {
                ForEach(vault.keyboardPrefs.customPhrases) { item in
                    HStack {
                        Text(item.shortcut)
                            .font(.system(.caption, design: .monospaced).weight(.bold))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(Color.goutouAmber.opacity(0.16))
                            .foregroundStyle(Color.goutouAmber)
                            .clipShape(Capsule())
                        Text(item.text)
                            .font(.subheadline)
                            .lineLimit(2)
                        Spacer()
                    }
                }
                .onDelete { offsets in
                    vault.keyboardPrefs.customPhrases.remove(atOffsets: offsets)
                    vault.keyboardPrefs.save()
                }

                HStack(spacing: 8) {
                    TextField("缩写如 dz", text: $newShortcut)
                        .frame(width: 82)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    TextField("对应常用短语（如地址/微信号）", text: $newPhraseText)
                    Button("添加") {
                        let phrase = GoutouCustomPhrase(shortcut: newShortcut, text: newPhraseText)
                        guard !phrase.shortcut.isEmpty, !phrase.text.isEmpty else { return }
                        vault.keyboardPrefs.customPhrases.insert(phrase, at: 0)
                        vault.keyboardPrefs.save()
                        newShortcut = ""
                        newPhraseText = ""
                        AppHaptics.success()
                        showToast("已添加快捷短语，点底部按钮同步到键盘")
                    }
                    .font(.caption.weight(.bold))
                    .disabled(newShortcut.trimmingCharacters(in: .whitespaces).isEmpty || newPhraseText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
            } header: {
                Text("自定义快捷短语（打缩写即出整句）")
            }

            Section {
                Button {
                    vault.syncPrefsAndPersonToKeyboard()
                    AppHaptics.success()
                    showToast("词库偏好、模糊音与快捷短语已同步到键盘！")
                } label: {
                    Label("立即同步词库与音效配置到键盘", systemImage: "arrow.triangle.2.circlepath.circle.fill")
                        .font(.subheadline.weight(.semibold))
                }
            }
        }
        .listStyle(.insetGrouped)
        .navigationTitle("词库与音效中心")
        .overlay(alignment: .bottom) {
            if let toastText {
                Text(toastText)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 8)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(.bottom, 16)
            }
        }
    }

    private func metricBox(value: String, label: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.headline.weight(.bold))
                .foregroundStyle(Color(hex: 0x07C160))
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(Color.goutouGroupedBg)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func showToast(_ text: String) {
        withAnimation { toastText = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.2) {
            withAnimation { toastText = nil }
        }
    }
}
