import Foundation

/// Loads the CIN table (boshiamy_t.cin) bundled with the keyboard extension.
/// Lines in %chardef section: "code<TAB>char".
final class BoshiamyTable {
    static let shared = BoshiamyTable()

    private var exact: [String: [String]] = [:]
    private var allChars: [String] = []
    private var pinyinIndex: [String: [String]] = [:]
    private var minCodeLength: [String: Int] = [:]
    private var prefix: [String: [String]] = [:]
    private(set) var loaded = false

    private init() {
        load()
    }

    private func load() {
        guard let url = Bundle.main.url(forResource: "boshiamy_t", withExtension: "cin"),
              let text = try? String(contentsOf: url, encoding: .utf8) else {
            return
        }
        var inChardef = false
        var entries: [(code: String, char: String)] = []
        var seenChars = Set<String>()
        entries.reserveCapacity(40000)
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("%chardef begin") { inChardef = true; continue }
            if line.hasPrefix("%chardef end") { break }
            guard inChardef else { continue }
            let parts = line.split(separator: "\t", maxSplits: 1)
            guard parts.count == 2 else { continue }
            let code = String(parts[0]).lowercased()
            let char = String(parts[1]).trimmingCharacters(in: .whitespaces)
            guard !code.isEmpty, !char.isEmpty else { continue }
            entries.append((code, char))
            exact[code, default: []].append(char)
            if char.count == 1 {
                minCodeLength[char] = min(minCodeLength[char] ?? 99, code.count)
            }
            if char.count == 1 && seenChars.insert(char).inserted { allChars.append(char) }
        }
        // Prefix map: shorter codes first so common short-code chars rank higher.
        let sorted = entries.sorted { $0.code.count < $1.code.count }
        for entry in sorted {
            var p = ""
            for ch in entry.code.dropLast() {
                p.append(ch)
                var list = prefix[p, default: []]
                if list.count < 80 && !list.contains(entry.char) {
                    list.append(entry.char)
                    prefix[p] = list
                }
            }
        }
        loaded = true
    }

    /// Exact-code candidates first, then prefix matches.
    func candidates(for code: String) -> [String] {
        guard !code.isEmpty else { return [] }
        var result = exact[code] ?? []
        if let extra = prefix[code] {
            for c in extra where !result.contains(c) {
                result.append(c)
            }
        }
        return result
    }
}

extension BoshiamyTable {
    private static func pinyin(of char: String) -> String? {
        let mutable = NSMutableString(string: char)
        guard CFStringTransform(mutable, nil, kCFStringTransformToLatin, false),
              CFStringTransform(mutable, nil, kCFStringTransformStripDiacritics, false) else { return nil }
        let result = (mutable as String).lowercased().replacingOccurrences(of: " ", with: "")
        return result.isEmpty ? nil : result
    }
    /// 同音字：同拼音（不分聲調）的字
    func homophones(of char: String) -> [String] {
        if pinyinIndex.isEmpty {
            for c in allChars {
                if let py = Self.pinyin(of: c) { pinyinIndex[py, default: []].append(c) }
            }
        }
        guard let py = Self.pinyin(of: char) else { return [] }
        return (pinyinIndex[py] ?? [])
            .filter { $0 != char }
            .sorted { (minCodeLength[$0] ?? 99) < (minCodeLength[$1] ?? 99) }
    }
}
