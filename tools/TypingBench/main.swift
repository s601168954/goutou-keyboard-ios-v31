import Foundation

// Usage: typingbench <repoDir> <evalTsv> <mode>
// Modes: t9 | py | latT9 | latPY
guard CommandLine.arguments.count >= 4 else {
    fputs("Usage: typingbench <repoDir> <evalTsv> <t9|py|latT9|latPY>\n", stderr)
    exit(2)
}

let repo = URL(fileURLWithPath: CommandLine.arguments[1])
let evalPath = CommandLine.arguments[2]
let mode = CommandLine.arguments[3]

let rawEval = try String(contentsOfFile: evalPath, encoding: .utf8)
let rows: [[String]] = rawEval
    .replacingOccurrences(of: "\r\n", with: "\n")
    .replacingOccurrences(of: "\r", with: "\n")
    .split(separator: "\n", omittingEmptySubsequences: true)
    .compactMap { line -> [String]? in
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return nil }
        let cols = trimmed.split(separator: "\t", omittingEmptySubsequences: false).map {
            String($0).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard cols.count >= 3, !cols[0].isEmpty, !cols[1].isEmpty, !cols[2].isEmpty else { return nil }
        return cols
    }

guard !rows.isEmpty else {
    fputs("Error: eval TSV has 0 valid rows: \(evalPath)\n", stderr)
    exit(2)
}

func text(_ n: String) -> String {
    try! String(contentsOf: repo.appendingPathComponent("Keyboard/\(n).tsv"), encoding: .utf8)
}

let pro = GoutouLexiconPro.loadFromDirectory(repo.appendingPathComponent("Keyboard/Resources/LexiconPro"))
let t0 = Date()
let table = GoutouPinyinTable()
table.load(charsText: text("pinyin-chars"), wordsText: text("pinyin-words"))
print("load_ms \(Int(Date().timeIntervalSince(t0) * 1000))")

table.externalExactLookup = { pro.exactWords(forPinyin: $0) }
table.externalPrefixLookup = { pro.prefixWords(forPinyin: $0, limit: $1) }
table.externalNextWordLookup = { pro.nextWordPredictions(after: $0, limit: $1) }
table.externalT9Lookup = { pro.t9Words(forDigits: $0) }
table.externalLMTransitionScore = { pro.lmTransitionScore(from: $0, to: $1) }

let prov = GoutouStatisticalIMEProvider(table: table)

func pct(_ a: [Double], _ p: Double) -> Double {
    let s = a.sorted()
    guard !s.isEmpty else { return 0 }
    return s[min(s.count - 1, Int(Double(s.count) * p))]
}

func formatPct(_ hit: Int, _ total: Int) -> String {
    guard total > 0 else { return "0.0%" }
    return String(format: "%.1f%%", Double(hit) * 100.0 / Double(total))
}

func run(_ name: String, _ f: (String, String, [String]) -> [String]) {
    var t1 = 0, t3 = 0, cOK = 0, cAll = 0
    var misses: [String] = []
    var byLen: [String: (Int, Int)] = [:]
    for r in rows {
        let c = f(
            r[1].replacingOccurrences(of: " ", with: ""),
            r[2],
            r[1].split(separator: " ").map(String.init)
        )
        let first = c.first ?? ""
        let ok = first == r[0]
        if ok { t1 += 1 } else { misses.append("\(r[0]) -> \(first)") }
        if c.prefix(3).contains(r[0]) { t3 += 1 }
        cAll += r[0].count
        cOK += zip(first, r[0]).filter { $0 == $1 }.count
        let k = r[0].count <= 4 ? "<=4" : (r[0].count <= 7 ? "5-7" : ">=8")
        var b = byLen[k] ?? (0, 0)
        b.1 += 1
        if ok { b.0 += 1 }
        byLen[k] = b
    }
    let orderedLens = ["<=4", "5-7", ">=8"].map { key -> String in
        let b = byLen[key] ?? (0, 0)
        return "\(key)=\(b.0)/\(b.1)(\(formatPct(b.0, b.1)))"
    }.joined(separator: " ")
    print("\(name) top1 \(t1)/\(rows.count) (\(formatPct(t1, rows.count))) top3 \(t3)/\(rows.count) (\(formatPct(t3, rows.count))) charAcc \(formatPct(cOK, cAll)) (\(cOK)/\(cAll)) byLen \(orderedLens)")
    for m in misses {
        print("   miss \(name) \(m)")
    }
}

switch mode {
case "t9":
    run("T9") { _, d, _ in
        prov.decodeNineKey(digits: d, lockedSyllables: [], lockedPrefix: nil, boundaries: [], precedingContext: "", limit: 12).candidates
    }
case "py":
    run("PY") { p, _, _ in
        prov.decodeFullPinyin(rawPinyin: p, precedingContext: "", limit: 12).candidates
    }
case "latT9", "latPY":
    let nm = mode == "latT9" ? "T9" : "PY"
    let idx = mode == "latT9" ? 2 : 1
    var all: [Double] = []
    var long: [Double] = []
    for r in rows.enumerated().filter({ $0.offset % 4 == 0 }).map(\.element) {
        let s = Array(r[idx].replacingOccurrences(of: " ", with: ""))
        guard !s.isEmpty else { continue }
        for i in 1...s.count {
            let sub = String(s[0..<i])
            let t = Date()
            if idx == 2 {
                _ = prov.decodeNineKey(digits: sub, lockedSyllables: [], lockedPrefix: nil, boundaries: [], precedingContext: "", limit: 24)
            } else {
                _ = prov.decodeFullPinyin(rawPinyin: sub, precedingContext: "", limit: 24)
            }
            let ms = Date().timeIntervalSince(t) * 1000.0
            all.append(ms)
            if i >= 15 { long.append(ms) }
        }
    }
    print(String(
        format: "lat %@ keys=%d p50 %.2f ms p95 %.2f ms max %.2f ms | >=15keys(%d) p50 %.2f ms p95 %.2f ms",
        nm, all.count, pct(all, 0.5), pct(all, 0.95), all.max() ?? 0,
        long.count, pct(long, 0.5), pct(long, 0.95)
    ))
default:
    fputs("Unknown mode: \(mode) (expected t9|py|latT9|latPY)\n", stderr)
    exit(2)
}
