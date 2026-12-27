import SwiftUI
import UIKit

struct MomentsCaptionItem: Identifiable {
    let id: String
    let scene: String
    let style: String
    let caption: String
    let commentHook: String
}

enum MomentsCaptionCatalog {
    static let scenes = ["全部", "美食探店", "旅行风景", "健身自律", "深夜松弛", "日常高价值", "萌宠时刻"]

    static let all: [MomentsCaptionItem] = [
        MomentsCaptionItem(id: "m1", scene: "美食探店", style: "幽默松弛", caption: "减肥计划因不可抗力暂停两小时，这家店建议纳入城市文化遗产。", commentHook: "极易吸引对方问「哪家店？带我吃」"),
        MomentsCaptionItem(id: "m2", scene: "美食探店", style: "克制高级", caption: "碳水和热气腾腾的晚风，是成年人最快的充电方式。", commentHook: "有生活质感，不炫耀却很迷人"),
        MomentsCaptionItem(id: "m3", scene: "旅行风景", style: "文艺留白", caption: "把日程表关掉的 48 小时，连风吹过来都慢了半拍。", commentHook: "留白文案让心仪对象主动问你去了哪"),
        MomentsCaptionItem(id: "m4", scene: "旅行风景", style: "幽默松弛", caption: "逃离工位计划阶段性成功，山海很美，建议多来。", commentHook: "轻松幽默，评论区氛围极好"),
        MomentsCaptionItem(id: "m5", scene: "健身自律", style: "克制高级", caption: "多巴胺从来不骗人，今天也稳稳拿下 5 公里。", commentHook: "隐性展示高价值与自律感"),
        MomentsCaptionItem(id: "m6", scene: "健身自律", style: "幽默松弛", caption: "来健身房主要是为了证明我的年卡不是慈善捐款。", commentHook: "自嘲化解油腻感，点赞率极高"),
        MomentsCaptionItem(id: "m7", scene: "深夜松弛", style: "文艺留白", caption: "晚风和路灯都很温柔，今天也算好好收尾了。", commentHook: "深夜发一条不emo的文案，最容易收到私聊"),
        MomentsCaptionItem(id: "m8", scene: "深夜松弛", style: "暗戳戳吸引", caption: "刚路过一家很有意思的小酒馆，突然觉得一个人喝有点可惜。", commentHook: "高阶钓鱼钩子，暗恋你的人大概率会来接话"),
        MomentsCaptionItem(id: "m9", scene: "日常高价值", style: "克制高级", caption: "把喜欢的事慢慢做成日常，时间自然会给你回响。", commentHook: "情绪稳定、内核强大的人格魅力"),
        MomentsCaptionItem(id: "m10", scene: "日常高价值", style: "幽默松弛", caption: "本周工作进度条拉满，奖励自己一杯不加糖但加满快乐的冰美式。", commentHook: "展现忙碌且热爱生活的正面能量"),
        MomentsCaptionItem(id: "m11", scene: "萌宠时刻", style: "幽默松弛", caption: "家里的最高领导今天情绪稳定，允许我摸了三下头。", commentHook: "爱宠话题自带极高破冰率"),
        MomentsCaptionItem(id: "m12", scene: "萌宠时刻", style: "温柔治愈", caption: "被毛茸茸治愈的一天，世界好像突然柔软了很多。", commentHook: "温暖细腻，拉满安全感与亲和力"),
    ]
}

/// 朋友圈高赞文案 & 互动钩子工坊
struct MomentsStudioView: View {
    var onToast: (String) -> Void
    @State private var selectedScene = "全部"

    private var filtered: [MomentsCaptionItem] {
        if selectedScene == "全部" { return MomentsCaptionCatalog.all }
        return MomentsCaptionCatalog.all.filter { $0.scene == selectedScene }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                HStack(spacing: 12) {
                    Image(systemName: "camera.aperture")
                        .font(.title2.weight(.semibold))
                        .foregroundStyle(Color.goutouIndigo)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("朋友圈高赞文案 · 暗戳戳吸引")
                            .font(.subheadline.weight(.bold))
                        Text("克制不油腻、自带评论钩子，发完让 TA 主动来找你聊天")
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
                        ForEach(MomentsCaptionCatalog.scenes, id: \.self) { scene in
                            let active = selectedScene == scene
                            Button {
                                AppHaptics.light()
                                selectedScene = scene
                            } label: {
                                Text(scene)
                                    .font(.caption.weight(.semibold))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 7)
                                    .background(active ? Color.goutouIndigo : Color.goutouCard)
                                    .foregroundStyle(active ? Color.white : Color.primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                LazyVStack(spacing: 11) {
                    ForEach(filtered) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("\(item.scene) · \(item.style)")
                                    .font(.caption2.weight(.bold))
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Color.goutouIndigo.opacity(0.14))
                                    .foregroundStyle(Color.goutouIndigo)
                                    .clipShape(Capsule())
                                Spacer()
                                Button {
                                    UIPasteboard.general.string = item.caption
                                    AppHaptics.success()
                                    onToast("文案已复制，发朋友圈直接粘贴！")
                                } label: {
                                    Label("复制", systemImage: "doc.on.doc")
                                        .font(.caption.weight(.semibold))
                                }
                            }
                            Text(item.caption)
                                .font(.subheadline.weight(.medium))
                                .fixedSize(horizontal: false, vertical: true)
                            Label(item.commentHook, systemImage: "sparkles")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                        .padding(14)
                        .background(Color.goutouCard)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 30)
        }
    }
}
