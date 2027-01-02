import SwiftUI

/// 电脑端的两个开关：自动点开正在聊的人、点评你自己发的话。状态存在电脑上，这里只是遥控；电脑不在线就点不动。
struct CompanionSwitchesView: View {
    let config: GoutouConfig
    @State private var states: [String: Bool] = [:]
    @State private var isBusy = false

    var body: some View {
        Group {
            row("auto_open", title: "电脑自动点开正在聊的人", note: "图和连发的每一句才看得全。只点聊天列表，不打字、不发送；你正在用电脑微信时不动")
            row("review_mine", title: "点评我自己发的话", note: "说砸了提醒你，给能补救的话；说得好告诉你一声；普通的话不出声")
        }
        .disabled(isBusy || states.isEmpty)
        .task(id: config.brainServerURL) { await sync([:]) }
    }

    private func row(_ key: String, title: String, note: String) -> some View {
        Toggle(isOn: Binding(
            get: { states[key] ?? false },
            set: { value in
                states[key] = value
                Task { await sync([key: value]) }
            }
        )) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// 带上改动就改，不带就只问现在是开是关；改完以电脑说的为准
    private func sync(_ change: [String: Bool]) async {
        isBusy = true
        defer { isBusy = false }
        let answer = await GoutouSovereignBrainClient.postJSON(config: config, path: "v1/live/switches", body: change, timeout: 5) ?? [:]
        for key in ["auto_open", "review_mine"] {
            if let value = answer[key] as? Bool { states[key] = value }
        }
    }
}
