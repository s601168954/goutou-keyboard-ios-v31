import SwiftUI
import UIKit

/// iOS 18 / iOS 26 键盘扩展专用原生 SwiftUI `Link` 宿主视图（v4.0.9）：
/// iOS 18+ 已封禁 UIKit responder-chain 代码调用 `openURL:` / `open(_:options:)`，
/// 只有承载真实用户点击手势的系统原生 SwiftUI `Link(destination:)` 才能合法从键盘扩展拉起 `shortcuts://`！
final class KeyboardSwiftUILinkHost: UIView {

    private var hostingController: UIHostingController<AnyView>?
    private var lastSignature: String = ""

    func configure(
        url: URL?,
        signature: String,
        onTap: (() -> Void)? = nil,
        @ViewBuilder label: () -> some View
    ) {
        let sig = "\(url?.absoluteString ?? "nil")#\(signature)"
        if sig == lastSignature, hostingController != nil { return }
        lastSignature = sig

        let builtLabel = AnyView(label())
        let root: AnyView
        if let url {
            root = AnyView(
                Link(destination: url) {
                    builtLabel
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .simultaneousGesture(TapGesture().onEnded {
                    onTap?()
                })
            )
        } else {
            root = AnyView(Color.clear)
        }

        if let host = hostingController {
            host.rootView = root
        } else {
            let host = UIHostingController(rootView: root)
            host.view.backgroundColor = .clear
            host.view.isOpaque = false
            host.view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(host.view)
            NSLayoutConstraint.activate([
                host.view.leadingAnchor.constraint(equalTo: leadingAnchor),
                host.view.trailingAnchor.constraint(equalTo: trailingAnchor),
                host.view.topAnchor.constraint(equalTo: topAnchor),
                host.view.bottomAnchor.constraint(equalTo: bottomAnchor),
            ])
            hostingController = host
        }
    }

    static func shortcutURL(named rawName: String) -> URL? {
        let trimmed = rawName.trimmingCharacters(in: .whitespacesAndNewlines)
        let target = trimmed.isEmpty ? "狗头识屏" : trimmed
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "&=+#?/")
        guard let encoded = target.addingPercentEncoding(withAllowedCharacters: allowed) else { return nil }
        return URL(string: "shortcuts://run-shortcut?name=\(encoded)")
    }
}
