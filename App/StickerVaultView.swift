import SwiftUI
import UIKit

struct DogStickerItem: Identifiable {
    let id: String
    let caption: String
    let category: String
    let usageTip: String
}

enum DogStickerCatalog {
    static let categories = ["全部", "破冰开场", "温柔哄人", "幽默接梗", "暧昧推拉", "自然邀约", "职场摸鱼", "晚安收尾"]

    static let all: [DogStickerItem] = [
        DogStickerItem(id: "sticker_01", caption: "混个脸熟", category: "破冰开场", usageTip: "刚加好友发一张，瞬间破除拘谨"),
        DogStickerItem(id: "sticker_02", caption: "请你喝奶茶", category: "温柔哄人", usageTip: "道歉或安慰时配上这句，好感拉满"),
        DogStickerItem(id: "sticker_03", caption: "稳住军师在", category: "幽默接梗", usageTip: "帮朋友出主意或接梗神图"),
        DogStickerItem(id: "sticker_04", caption: "在干嘛呢", category: "破冰开场", usageTip: "比干巴巴发「在吗」生动十倍"),
        DogStickerItem(id: "sticker_05", caption: "别生气啦", category: "温柔哄人", usageTip: "对方闹小情绪时一键降温"),
        DogStickerItem(id: "sticker_06", caption: "嘴角上扬了", category: "暧昧推拉", usageTip: "被对方夸奖时俏皮接住赞美"),
        DogStickerItem(id: "sticker_07", caption: "这波拿捏了", category: "幽默接梗", usageTip: "互动默契时轻松调侃"),
        DogStickerItem(id: "sticker_08", caption: "电量剩 5%", category: "职场摸鱼", usageTip: "吐槽加班累了，既可爱又显松弛"),
        DogStickerItem(id: "sticker_09", caption: "周末约饭吗", category: "自然邀约", usageTip: "用表情包发邀约，零压力高通过率"),
        DogStickerItem(id: "sticker_10", caption: "辛苦你啦", category: "温柔哄人", usageTip: "下班或忙完时送上暖心情绪价值"),
        DogStickerItem(id: "sticker_11", caption: "暗中观察中", category: "暧昧推拉", usageTip: "对方半天不回或发朋友圈时幽默冒头"),
        DogStickerItem(id: "sticker_12", caption: "收到马上办", category: "职场摸鱼", usageTip: "回复同事/领导既专业又不显得生硬"),
        DogStickerItem(id: "sticker_13", caption: "晚安好梦", category: "晚安收尾", usageTip: "睡前温柔收尾，留下明天开场余味"),
        DogStickerItem(id: "sticker_14", caption: "你细品一下", category: "幽默接梗", usageTip: "轻松反将一军，制造好玩推拉"),
        DogStickerItem(id: "sticker_15", caption: "先站好认错", category: "温柔哄人", usageTip: "秒认态度化解僵局，绝不冷战"),
        DogStickerItem(id: "sticker_16", caption: "下班冲鸭", category: "职场摸鱼", usageTip: "周五下班开启周末约会聊天"),
    ]

    static func loadImage(id: String) -> UIImage? {
        if let url = Bundle.main.url(forResource: id, withExtension: "png")
            ?? Bundle.main.url(forResource: id, withExtension: "png", subdirectory: "Stickers"),
           let data = try? Data(contentsOf: url),
           let img = UIImage(data: data) {
            return img
        }
        return UIImage(named: "AppIconPreview")
    }
}

/// 狗头军师高清斗图表情包库（一键复制原图，切回微信长按粘贴直发！）
struct StickerVaultView: View {
    var onToast: (String) -> Void

    @State private var selectedCategory = "全部"
    @State private var previewItem: DogStickerItem?

    private var filtered: [DogStickerItem] {
        if selectedCategory == "全部" { return DogStickerCatalog.all }
        return DogStickerCatalog.all.filter { $0.category == selectedCategory }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "face.smiling.inverse")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.goutouAmber)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("狗头实战斗图包 · 16 张高清原创")
                            .font(.subheadline.weight(.bold))
                        Text("点任意表情包一键复制原图，切回微信输入框长按粘贴即可发送")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                }
                .padding(14)
                .background(Color.goutouCard)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(DogStickerCatalog.categories, id: \.self) { cat in
                            let active = selectedCategory == cat
                            Button {
                                AppHaptics.light()
                                selectedCategory = cat
                            } label: {
                                Text(cat)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(active ? Color.accentColor : Color.goutouCard)
                                    .foregroundStyle(active ? Color.white : Color.primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                    ForEach(filtered) { item in
                        Button {
                            AppHaptics.light()
                            previewItem = item
                        } label: {
                            VStack(spacing: 8) {
                                if let img = DogStickerCatalog.loadImage(id: item.id) {
                                    Image(uiImage: img)
                                        .resizable()
                                        .scaledToFit()
                                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                                }
                                HStack {
                                    Text(item.caption)
                                        .font(.caption.weight(.bold))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                    Spacer()
                                    Button {
                                        copySticker(item)
                                    } label: {
                                        Image(systemName: "doc.on.doc.fill")
                                            .font(.caption)
                                            .padding(6)
                                            .background(Color.accentColor.opacity(0.14))
                                            .foregroundStyle(Color.accentColor)
                                            .clipShape(Circle())
                                    }
                                }
                            }
                            .padding(10)
                            .background(Color.goutouCard)
                            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(PressScaleButtonStyle())
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
        .sheet(item: $previewItem) { item in
            NavigationStack {
                VStack(spacing: 18) {
                    if let img = DogStickerCatalog.loadImage(id: item.id) {
                        Image(uiImage: img)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 320)
                            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
                            .shadow(color: .black.opacity(0.14), radius: 14, y: 6)
                    }
                    VStack(spacing: 6) {
                        Text(item.caption)
                            .font(.title3.weight(.bold))
                        Text(item.usageTip)
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    Button {
                        copySticker(item)
                        previewItem = nil
                    } label: {
                        Label("复制高清原图（切微信直接发）", systemImage: "paperplane.fill")
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 14)
                            .background(Color.accentColor)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                    }
                    .buttonStyle(PressScaleButtonStyle())
                    Spacer()
                }
                .padding(20)
                .background(Color.goutouGroupedBg.ignoresSafeArea())
                .navigationTitle(item.category)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("关闭") { previewItem = nil }
                    }
                }
            }
        }
    }

    private func copySticker(_ item: DogStickerItem) {
        if let img = DogStickerCatalog.loadImage(id: item.id) {
            UIPasteboard.general.image = img
            AppHaptics.success()
            onToast("已复制「\(item.caption)」高清图，去微信长按粘贴发送！")
        }
    }
}
