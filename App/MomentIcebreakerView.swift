import PhotosUI
import SwiftUI
import UIKit
import Vision

/// 朋友圈 / 照片 / 资料页视觉破冰神器（v4.0.2）：
/// 1. 本机 Vision 图像分类（VNClassifyImageRequest）+ 本地 OCR 读出画面细节与文案；
/// 2. 结合用户的 Tone DNA + 43 篇 goutoujunshi 知识库，生成：
///    - 画面细节洞察（不泛泛夸“好看”）
///    - 3 条不舔不油腻的朋友圈神评（带钩子让对方主动回你）
///    - 3 条借这张图自然切入私聊的开场白
///    - 一键把图中暴露的喜好/习惯存入该联系人的本地记忆库！
struct MomentIcebreakerView: View {
    @EnvironmentObject private var vault: GoutouMemoryVault

    @State private var selectedItem: PhotosPickerItem?
    @State private var previewImage: UIImage?
    @State private var visualTags: [String] = []
    @State private var extractedText: String = ""
    @State private var extraNote: String = ""
    @State private var isAnalyzing = false

    @State private var insight: String = ""
    @State private var comments: [String] = []
    @State private var dmOpeners: [String] = []
    @State private var memoryHint: String = ""
    @State private var toast: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                PhotosPicker(selection: $selectedItem, matching: .images) {
                    ZStack {
                        if let previewImage {
                            Image(uiImage: previewImage)
                                .resizable()
                                .scaledToFill()
                                .frame(height: 210)
                                .clipped()
                        } else {
                            VStack(spacing: 10) {
                                Image(systemName: "camera.viewfinder")
                                    .font(.system(size: 36, weight: .semibold))
                                    .foregroundStyle(Color.goutouAmber)
                                Text("选择对方的朋友圈截图、照片或资料页")
                                    .font(.subheadline.weight(.semibold))
                                Text("本机视觉解析画面细节 + 结合你的 Tone DNA 生成神评与私聊破冰")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .multilineTextAlignment(.center)
                            }
                            .padding(24)
                            .frame(maxWidth: .infinity)
                            .frame(height: 170)
                        }
                    }
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .onChange(of: selectedItem) { item in
                    guard let item else { return }
                    Task { await loadAndInspectImage(item) }
                }

                if !visualTags.isEmpty || !extractedText.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("本机视觉读到的线索（零原图上传）")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        if !visualTags.isEmpty {
                            ScrollView(.horizontal, showsIndicators: false) {
                                HStack(spacing: 6) {
                                    ForEach(visualTags, id: \.self) { tag in
                                        Text("#\(tag)")
                                            .font(.caption2.weight(.semibold))
                                            .padding(.horizontal, 8)
                                            .padding(.vertical, 4)
                                            .background(Color.goutouAmber.opacity(0.14))
                                            .foregroundStyle(Color.goutouAmber)
                                            .clipShape(Capsule())
                                    }
                                }
                            }
                        }
                        if !extractedText.isEmpty {
                            Text(extractedText)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(4)
                        }
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                TextField("补充一句背景（可选，如：刚认识3天 / 发了咖啡和猫）", text: $extraNote)
                    .padding(12)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))

                Button {
                    Task { await generateIcebreakers() }
                } label: {
                    HStack(spacing: 8) {
                        if isAnalyzing { ProgressView().tint(.white) }
                        Text(isAnalyzing ? "正在结合你的口癖定制破冰话术…" : "✨ 生成朋友圈神评 & 私聊开场白")
                            .font(.subheadline.weight(.bold))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .background(Color.goutouAmber)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                .disabled((previewImage == nil && extraNote.trimmingCharacters(in: .whitespaces).isEmpty) || isAnalyzing)

                if !insight.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("🔍 细节破冰切入点")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(Color.goutouAmber)
                        Text(insight)
                            .font(.subheadline)
                    }
                    .padding(14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }

                if !comments.isEmpty {
                    resultSection(title: "💬 朋友圈神评（短、准、带钩子）", items: comments)
                }
                if !dmOpeners.isEmpty {
                    resultSection(title: "💌 借图私聊自然开场白", items: dmOpeners)
                }

                if !memoryHint.isEmpty, let person = vault.activePerson {
                    Button {
                        vault.addMemory(to: person.id, content: memoryHint, category: .preference, importance: 4)
                        AppHaptics.success()
                        showToast("已将「\(memoryHint)」存入「\(person.name)」的本地记忆库")
                    } label: {
                        Label("顺手记住 TA 的新喜好：\(memoryHint)", systemImage: "brain.head.profile")
                            .font(.caption.weight(.semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 12)
                            .background(Color(hex: 0x07C160).opacity(0.14))
                            .foregroundStyle(Color(hex: 0x07C160))
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                }
            }
            .padding(16)
        }
        .background(Color.goutouGroupedBg.ignoresSafeArea())
        .navigationTitle("朋友圈 / 照片破冰")
        .navigationBarTitleDisplayMode(.inline)
        .overlay(alignment: .bottom) {
            if let toast {
                Text(toast)
                    .font(.caption.weight(.semibold))
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(.ultraThinMaterial)
                    .clipShape(Capsule())
                    .padding(.bottom, 16)
            }
        }
    }

    private func resultSection(title: String, items: [String]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(.secondary)
            ForEach(items, id: \.self) { text in
                Button {
                    UIPasteboard.general.string = text
                    AppHaptics.success()
                    showToast("已复制，去微信直接粘贴发送")
                } label: {
                    HStack {
                        Text(text)
                            .font(.subheadline)
                            .foregroundStyle(.primary)
                            .multilineTextAlignment(.leading)
                        Spacer()
                        Image(systemName: "doc.on.doc")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(12)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
            }
        }
    }

    @MainActor
    private func loadAndInspectImage(_ item: PhotosPickerItem) async {
        guard let data = try? await item.loadTransferable(type: Data.self),
              let image = UIImage(data: data) else { return }
        previewImage = image
        visualTags = []
        extractedText = ""

        // 1. 本机 Vision 文字提取
        if let ocr = try? await ChatOCRService.recognize(image: image) {
            let joined = ocr.lines.map(\.text).filter { !$0.isEmpty }.prefix(14).joined(separator: " / ")
            extractedText = joined
        }
        // 2. 本机 Vision 图像内容分类标签
        if let cg = image.cgImage {
            let tags = await classifyImageTags(cgImage: cg)
            visualTags = tags
        }
    }

    private func classifyImageTags(cgImage: CGImage) async -> [String] {
        await withCheckedContinuation { cont in
            DispatchQueue.global(qos: .userInitiated).async {
                let req = VNClassifyImageRequest()
                let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
                do {
                    try handler.perform([req])
                    let obs = (req.results ?? [])
                        .filter { $0.confidence >= 0.28 }
                        .prefix(8)
                        .map { $0.identifier.replacingOccurrences(of: "_", with: " ") }
                    cont.resume(returning: Array(obs))
                } catch {
                    cont.resume(returning: [])
                }
            }
        }
    }

    @MainActor
    private func generateIcebreakers() async {
        guard let cfg = GoutouConfig.load(), cfg.isReady else {
            showToast("请先在「设置 -> AI 模型接口」配置模型")
            return
        }
        isAnalyzing = true
        defer { isAnalyzing = false }

        let dnaBlock = vault.toneDNA.promptInjectionBlock(forContext: extractedText + extraNote, multiBubbleEnabled: false)
        let intimacy = GoutouIntimacyScale.instruction(for: vault.activePerson?.latestWarmthScore ?? 0)
        let system = """
        你是狗头军师朋友圈与视觉破冰专家。原则：绝不泛泛夸“真好看/美美哒”，要抓住具体生活细节用轻松幽默或真诚欣赏的口吻留钩子。
        \(intimacy)
        \(dnaBlock)
        只返回严格 JSON：
        {
          "insight": "30字以内指出图中最值得切入的细节亮点",
          "comments": ["朋友圈神评1", "朋友圈神评2", "朋友圈神评3"],
          "dm_openers": ["借图私聊开场白1", "借图私聊开场白2", "借图私聊开场白3"],
          "memory_hint": "从图中提炼一条值得记住的对方喜好/习惯（15字内，没有则空字符串）"
        }
        """
        let user = """
        【视觉元素标签】\(visualTags.isEmpty ? "无" : visualTags.joined(separator: "、"))
        【图中识别文案】\(extractedText.isEmpty ? "无" : extractedText)
        【用户补充背景】\(extraNote.isEmpty ? "无" : extraNote)
        """
        do {
            let raw = try await vault.rawQuickChat(config: cfg, system: system, user: user)
            if let a = raw.firstIndex(of: "{"), let b = raw.lastIndex(of: "}"),
               let data = String(raw[a...b]).data(using: .utf8),
               let dict = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                insight = (dict["insight"] as? String) ?? ""
                comments = (dict["comments"] as? [String]) ?? []
                dmOpeners = (dict["dm_openers"] as? [String]) ?? []
                memoryHint = (dict["memory_hint"] as? String) ?? ""
                AppHaptics.success()
            }
        } catch {
            showToast("生成失败：\(error.localizedDescription)")
        }
    }

    private func showToast(_ text: String) {
        withAnimation { toast = text }
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.4) {
            withAnimation { toast = nil }
        }
    }
}
