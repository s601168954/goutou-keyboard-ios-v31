import XCTest

/// v5.0.21 第 7 步：数据不丢、设置真同步。
final class DataSafetyTests: XCTestCase {

    private func suite() throws -> UserDefaults {
        let name = "test.safety.\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        addTeardownBlock { defaults.removePersistentDomain(forName: name) }
        return defaults
    }

    private func decodeInts(_ data: Data) -> [Int]? { try? JSONDecoder().decode([Int].self, from: data) }

    func testBrokenFileIsKeptAndLastGoodCopyTakesOver() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("vault.json")

        guard case .missing = GoutouSafeFile.load(url, decode: decodeInts) else { return XCTFail("没有文件就是没有") }

        try Data("[1,2".utf8).write(to: url)
        guard case .damaged(let copy) = GoutouSafeFile.load(url, decode: decodeInts) else { return XCTFail("应判为损坏") }
        XCTAssertEqual(try String(contentsOf: XCTUnwrap(copy), encoding: .utf8), "[1,2", "坏文件要原样另存")
        XCTAssertEqual(try String(contentsOf: url, encoding: .utf8), "[1,2", "原文件不能动")

        try Data("[1,2]".utf8).write(to: url)
        GoutouSafeFile.markGood(url)
        try Data("garbage".utf8).write(to: url)
        guard case .recovered(let value, _) = GoutouSafeFile.load(url, now: Date(timeIntervalSinceNow: 5), decode: decodeInts) else { return XCTFail("应由副本顶上") }
        XCTAssertEqual(value, [1, 2])

        for i in 0..<9 { GoutouSafeFile.backup(url, tag: "partial", now: Date(timeIntervalSinceNow: Double(i))) }
        let kept = try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.contains("partial") }
        XCTAssertEqual(kept.count, 5)
    }

    func testOneBadItemDoesNotLoseTheWholeList() throws {
        struct Item: Codable, Equatable { let n: Int }
        struct Box: Decodable {
            let items: [Item]
            enum CodingKeys: String, CodingKey { case items }
            init(from decoder: Decoder) throws {
                items = try decoder.container(keyedBy: CodingKeys.self).goutouLossyList(Item.self, forKey: .items)
            }
        }
        GoutouDecodeIssues.count = 0
        let box = try JSONDecoder().decode(Box.self, from: Data(#"{"items":[{"n":1},{"x":2},null,{"n":3}]}"#.utf8))
        XCTAssertEqual(box.items, [Item(n: 1), Item(n: 3)])
        XCTAssertEqual(GoutouDecodeIssues.count, 2)
        GoutouDecodeIssues.count = 0
        XCTAssertEqual(try JSONDecoder().decode(Box.self, from: Data("{}".utf8)).items, [])
        XCTAssertEqual(GoutouDecodeIssues.count, 0, "老存档没有这个字段不算出错")
    }

    /// 主 App 和键盘各改各的：谁后改用谁的，没改过的一端不会把新的盖回去。
    func testLatestKeyboardSettingWinsAcrossAppAndKeyboard() throws {
        let app = try suite(), keyboard = try suite(), shared = try suite()
        var fromApp = GoutouKeyboardPrefs.load(own: app, shared: shared)
        fromApp.skin = .sakura
        fromApp.save(own: app, shared: shared, now: Date(timeIntervalSince1970: 100))
        var onKeyboard = GoutouKeyboardPrefs.load(own: keyboard, shared: shared)
        XCTAssertEqual(onKeyboard.skin, .sakura)

        onKeyboard.skin = .midnight
        onKeyboard.save(own: keyboard, shared: shared, now: Date(timeIntervalSince1970: 200))
        XCTAssertEqual(GoutouKeyboardPrefs.load(own: app, shared: shared).skin, .midnight)

        // 没开完全访问：键盘写不进共享区，自己那份更新，仍然用自己的
        onKeyboard.skin = .aurora
        onKeyboard.save(own: keyboard, shared: nil, now: Date(timeIntervalSince1970: 300))
        XCTAssertEqual(GoutouKeyboardPrefs.load(own: keyboard, shared: shared).skin, .aurora)
        XCTAssertEqual(GoutouKeyboardPrefs.load(own: app, shared: shared).skin, .midnight)
    }

    /// 在主 App 删掉的规矩、清空的口癖，键盘合并时不能又带回来。
    func testDeletedRulesDoNotComeBackFromTheKeyboard() throws {
        let shared = try suite()
        let rules = GoutouTasteMemory(rules: ["别用感叹号", "别说哈哈"])
        GoutouProfileMirror.publish(selfProfile: .init(), tasteMemory: rules, toneDNA: .init(), to: shared, now: Date(timeIntervalSince1970: 100))
        let first = try XCTUnwrap(GoutouProfileMirror.loadIfNewer(than: 0, from: shared))
        let local = first.mergedTaste(local: GoutouTasteMemory(rules: ["少用表情"]), lastApplied: 0)
        XCTAssertEqual(Set(local.rules), ["别用感叹号", "别说哈哈", "少用表情"], "没删过就合并，键盘学到的不丢")
        XCTAssertNil(GoutouProfileMirror.loadIfNewer(than: first.updatedAt, from: shared))

        let person = UUID()
        GoutouProfileMirror.publish(
            selfProfile: .init(), tasteMemory: GoutouTasteMemory(rules: ["别说哈哈"]), toneDNA: .init(),
            resetTaste: true, deletedPersonID: person, to: shared, now: Date(timeIntervalSince1970: 200)
        )
        let second = try XCTUnwrap(GoutouProfileMirror.loadIfNewer(than: first.updatedAt, from: shared))
        XCTAssertEqual(second.mergedTaste(local: local, lastApplied: first.updatedAt).rules, ["别说哈哈"])
        XCTAssertEqual(second.deletedPersonIDs, [person])
    }

    /// 打字习惯随备份走：导出一份，恢复后键盘接回来。
    func testTypingHabitsSurviveBackupAndRestore() throws {
        let shared = try suite()
        let old = GoutouUserFrequencyStore(defaults: try suite())
        for _ in 0..<3 { old.recordCommit(pinyin: "linzhixia", word: "林知夏", syllables: ["lin", "zhi", "xia"]) }
        old.syncBackup(with: shared)
        let data = try XCTUnwrap(shared.data(forKey: GoutouUserFrequencyStore.backupKey))

        let fresh = GoutouUserFrequencyStore(defaults: try suite())
        XCTAssertEqual(fresh.lexicon.bonus(for: "林知夏"), 0)
        shared.set(data, forKey: GoutouUserFrequencyStore.restoreKey)
        fresh.syncBackup(with: shared)
        XCTAssertGreaterThan(fresh.lexicon.bonus(for: "林知夏"), 0)
        XCTAssertNil(shared.data(forKey: GoutouUserFrequencyStore.restoreKey), "只恢复一次")
    }

    /// 二维码只认自家格式：公网必须 https，不带账号、路径或参数。
    func testPairLinkRejectsUnsafeAddresses() throws {
        func link(_ address: String, code: String = "abcDEF_12-xyz") -> GoutouPairLink? {
            var c = URLComponents()
            c.scheme = "goutouinput"; c.host = "pair"
            c.queryItems = [URLQueryItem(name: "u", value: address), URLQueryItem(name: "c", value: code)]
            return c.url.flatMap(GoutouPairLink.init)
        }
        let ok = try XCTUnwrap(link("https://demo.example:5000"))
        XCTAssertEqual(ok.address, "https://demo.example:5000")
        XCTAssertEqual(ok.code, "abcDEF_12-xyz")
        XCTAssertNotNil(link("http://192.168.1.8:8765"))
        for bad in ["http://demo.example:5000", "https://a@demo.example", "https://demo.example/x", "https://demo.example?a=1", "ftp://demo.example", ""] {
            XCTAssertNil(link(bad), bad)
        }
        XCTAssertNil(link("https://demo.example", code: "short"))
        XCTAssertNil(GoutouPairLink(try XCTUnwrap(URL(string: "goutouinput://delta?u=https://demo.example&c=abcdefgh12"))))
    }
}
