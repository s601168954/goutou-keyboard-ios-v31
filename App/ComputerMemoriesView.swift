import SwiftUI

/// 电脑从聊天里自动记下的：TA 自己说过的事、TA 更爱接哪种话。存在电脑上，这里能看能删；电脑不在线就不显示。
struct ComputerMemoriesView: View {
    let personName: String
    @State private var items: [Item] = []
    @State private var likes = ""
    @State private var isBusy = false

    private struct Item: Identifiable {
        let id: Int
        let text: String
        let quote: String
        let when: String

        init?(_ raw: [String: Any]) {
            guard let id = raw["id"] as? Int, let text = raw["text"] as? String, !text.isEmpty else { return nil }
            self.id = id
            self.text = text
            quote = raw["quote"] as? String ?? ""
            when = raw["when"] as? String ?? ""
        }
    }

    var body: some View {
        // 空着时也得有个壳，不然 .task 不会跑
        VStack(alignment: .leading, spacing: 12) {
            if !items.isEmpty || !likes.isEmpty {
                Text("电脑记住的").font(.headline)
                if !likes.isEmpty {
                    Label(likes, systemImage: "heart.text.square")
                        .font(.subheadline)
                        .foregroundStyle(Color.goutouAmber)
                }
                if !items.isEmpty {
                    Text("TA 聊天时自己说过的。聊到相关的，军师会顺口提起。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    VStack(spacing: 0) {
                        ForEach(items) { row($0) }
                    }
                    .padding(.vertical, 4)
                    .background(Color.goutouCard)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .disabled(isBusy)
        .task(id: personName) { await sync() }
    }

    private func row(_ item: Item) -> some View {
        HStack(alignment: .top, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.text).font(.subheadline)
                Text(["“\(item.quote)”", item.when].filter { $0.count > 2 }.joined(separator: " · "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            Button(role: .destructive) {
                AppHaptics.light()
                Task { await sync(dropping: item.id) }
            } label: {
                Image(systemName: "trash").font(.caption)
            }
            .accessibilityLabel("不用记「\(item.text)」")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
    }

    /// 带上编号就删那一条，不带就只看；显示的以电脑说的为准
    private func sync(dropping id: Int? = nil) async {
        guard let config = GoutouConfig.load(), config.hasBrainServer else { return }
        isBusy = true
        defer { isBusy = false }
        var body: [String: Any] = ["contact_name": personName]
        if let id { body["drop_id"] = id }
        guard let answer = await GoutouSovereignBrainClient.postJSON(config: config, path: "v1/live/memories", body: body, timeout: 5),
              let rows = answer["memories"] as? [[String: Any]] else { return }
        items = rows.compactMap(Item.init)
        likes = answer["likes"] as? String ?? ""
    }
}
