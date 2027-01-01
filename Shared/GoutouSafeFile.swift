import Foundation

/// 重要数据文件的安全读法：读不出来先备份原件，绝不让空数据盖掉它。
enum GoutouSafeFile {

    enum Outcome<Value> {
        case missing
        case loaded(Value)
        /// 原文件坏了，用上次正常打开时的副本顶上
        case recovered(Value, damagedCopy: URL?)
        case damaged(copy: URL?)
        /// 文件在，但此刻读不到（例如手机还锁着），稍后再试
        case unreadable
    }

    static func lastGoodURL(for url: URL) -> URL {
        url.deletingPathExtension().appendingPathExtension("lastgood.json")
    }

    static func load<Value>(_ url: URL, now: Date = Date(), decode: (Data) -> Value?) -> Outcome<Value> {
        guard FileManager.default.fileExists(atPath: url.path) else { return .missing }
        guard let data = try? Data(contentsOf: url) else { return .unreadable }
        if let value = decode(data) { return .loaded(value) }
        let copy = backup(url, tag: "damaged", now: now)
        if let good = try? Data(contentsOf: lastGoodURL(for: url)), let value = decode(good) {
            return .recovered(value, damagedCopy: copy)
        }
        return .damaged(copy: copy)
    }

    /// 完整读出来之后留一份副本，下次主文件坏了能顶上。
    static func markGood(_ url: URL) {
        guard let data = try? Data(contentsOf: url) else { return }
        try? data.write(to: lastGoodURL(for: url), options: .atomic)
    }

    /// 原件另存一份；同类备份只留最近 `keep` 份。
    @discardableResult
    static func backup(_ url: URL, tag: String, now: Date = Date(), keep: Int = 5) -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return nil }
        let dir = url.deletingLastPathComponent()
        let prefix = url.deletingPathExtension().lastPathComponent + ".\(tag)-"
        let target = dir.appendingPathComponent("\(prefix)\(Int(now.timeIntervalSince1970 * 1000)).json")
        do { try fm.copyItem(at: url, to: target) } catch { return nil }
        let olds = ((try? fm.contentsOfDirectory(atPath: dir.path)) ?? []).filter { $0.hasPrefix(prefix) }.sorted()
        for name in olds.dropLast(max(1, keep)) {
            try? fm.removeItem(at: dir.appendingPathComponent(name))
        }
        return target
    }
}

/// 逐条解码：一条坏了只丢这一条，不连累整个列表；丢了几条记在 `GoutouDecodeIssues`。
struct GoutouLossyList<Element: Decodable>: Decodable {
    private struct Skip: Decodable { init(from decoder: Decoder) throws {} }
    private(set) var items: [Element] = []

    init(from decoder: Decoder) throws {
        var list = try decoder.unkeyedContainer()
        while !list.isAtEnd {
            let before = list.currentIndex
            if let item = try? list.decode(Element.self) {
                items.append(item)
                continue
            }
            GoutouDecodeIssues.count += 1
            if (try? list.decodeNil()) != true { _ = try? list.decode(Skip.self) }
            if list.currentIndex == before { break }
        }
    }
}

enum GoutouDecodeIssues {
    /// 只在主线程读人物库时用
    static var count = 0
}

extension KeyedDecodingContainer {
    /// 没有这个字段 → 空列表；有但个别条目坏了 → 保住其余的。
    func goutouLossyList<T: Decodable>(_ type: T.Type, forKey key: Key) -> [T] {
        guard contains(key), (try? decodeNil(forKey: key)) != true else { return [] }
        if let list = try? decode(GoutouLossyList<T>.self, forKey: key) { return list.items }
        GoutouDecodeIssues.count += 1
        return []
    }

    /// 没有 → nil；有但读不出来 → nil 并记一笔，让上层先留备份。
    func goutouOptional<T: Decodable>(_ type: T.Type, forKey key: Key) -> T? {
        do { return try decodeIfPresent(type, forKey: key) } catch {
            GoutouDecodeIssues.count += 1
            return nil
        }
    }
}
