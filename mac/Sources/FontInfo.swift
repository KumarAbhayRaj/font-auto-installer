import Foundation

/// Case-insensitive regex helper.
struct Rx {
    let re: NSRegularExpression
    init(_ pattern: String) { re = try! NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) }
    func matches(_ s: String) -> Bool { re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil }
    func strip(_ s: String) -> String { re.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: "") }
}

/// Reads family / full name straight from the font file's "name" table and spots variable fonts
/// by their "fvar" table or the file name. Port of windows/src/FontInfo.cs.
struct FontInfo {
    let path: String
    let family: String
    let fullName: String
    let style: String
    let isOTF: Bool
    let isVariable: Bool
    let isItalic: Bool
    let familyKey: String
    let nameKey: String        // "Bloka-BlackItalic" and "Bloka Black Italic" both become "blokablackitalic"
    let baseKey: String        // family without optical size / width / softness words
    let variants: Set<String>  // axes the static family name implies (opsz, wdth, SOFT)
    let axes: Set<String>      // axes a variable font really has (from fvar)

    /// Letters and digits only, lowercase.
    static func normalize(_ s: String) -> String {
        var out = String.UnicodeScalarView()
        for c in s.lowercased().unicodeScalars where CharacterSet.alphanumerics.contains(c) { out.append(c) }
        return String(out)
    }

    static let italicWord = Rx("italic|oblique")
    static let styleWords = Rx(#"\b(thin|hairline|extra ?light|ultra ?light|light|book|regular|normal|medium|semi ?bold|demi ?bold|bold|extra ?bold|ultra ?bold|black|heavy|italic|oblique|variable|vf)\b"#)
    static let variableWords = Rx(#"\b(variable|vf)\b"#)
    static let axisWords: [(String, Rx)] = [
        ("opsz", Rx(#"\b(\d+\s?pt|caption|text|display|micro|poster|subhead)\b"#)),
        ("wdth", Rx(#"\b((semi|extra|ultra) ?)?(condensed|expanded)\b|\b(narrow|wide)\b"#)),
        ("SOFT", Rx(#"\b(super ?)?soft\b"#)),
    ]

    init(path: String, family: String, fullName: String, style: String, hasTypoFamily: Bool, hasFvar: Bool, axes: Set<String>) {
        let url = URL(fileURLWithPath: path)
        let file = url.lastPathComponent
        self.path = path
        self.family = family
        self.fullName = fullName
        self.style = style
        self.axes = axes
        isItalic = FontInfo.italicWord.matches(style) || FontInfo.italicWord.matches(url.deletingPathExtension().lastPathComponent)
        isOTF = url.pathExtension.lowercased() == "otf"
        isVariable = hasFvar || file.lowercased().contains("variable") || file.contains("[")

        // Without a typographic family name (ID 16), name ID 1 can be "Inter Bold": strip style words.
        var key = hasTypoFamily ? FontInfo.variableWords.strip(family) : FontInfo.styleWords.strip(family)
        familyKey = FontInfo.normalize(key)
        nameKey = FontInfo.normalize(fullName)

        var found = Set<String>()
        for (axis, rx) in FontInfo.axisWords {
            if rx.matches(key) { found.insert(axis) }
            key = rx.strip(key)
        }
        variants = found
        baseKey = FontInfo.normalize(key)
    }

    /// True when this static font is just one instance of the given variable font.
    func isCovered(by variable: FontInfo) -> Bool {
        !isVariable && variable.isVariable && isItalic == variable.isItalic
            && baseKey == variable.baseKey && variants.isSubset(of: variable.axes)
    }

    static func read(_ path: String) -> FontInfo? {
        guard let data = FileManager.default.contents(atPath: path), data.count >= 12 else { return nil }
        let d = [UInt8](data)
        func u16(_ o: Int) -> Int { Int(d[o]) << 8 | Int(d[o + 1]) }
        func u32(_ o: Int) -> Int { Int(d[o]) << 24 | Int(d[o + 1]) << 16 | Int(d[o + 2]) << 8 | Int(d[o + 3]) }
        func tag(_ o: Int) -> String { String(bytes: d[o..<o + 4], encoding: .ascii) ?? "" }

        let version = u32(0)
        guard version == 0x0001_0000 || version == 0x4F54_544F /* OTTO */ || version == 0x7472_7565 /* true */ else { return nil }

        var nameTable = -1, fvarTable = -1
        for i in 0..<u16(4) {
            let rec = 12 + 16 * i
            guard rec + 16 <= d.count else { return nil }
            switch tag(rec) {
            case "name": nameTable = u32(rec + 8)
            case "fvar": fvarTable = u32(rec + 8)
            default: break
            }
        }
        guard nameTable >= 0, nameTable + 6 <= d.count else { return nil }

        // Prefer Windows English, then any Windows/Unicode, then Mac Roman.
        var best: [Int: String] = [:], score: [Int: Int] = [:]
        let strings = nameTable + u16(nameTable + 4)
        for i in 0..<u16(nameTable + 2) {
            let r = nameTable + 6 + 12 * i
            guard r + 12 <= d.count else { break }
            let platform = u16(r), lang = u16(r + 4), id = u16(r + 6), len = u16(r + 8), off = u16(r + 10)
            guard [1, 2, 4, 16, 17].contains(id) else { continue }
            let s = platform == 3 ? (lang == 0x409 ? 4 : 3) : platform == 0 ? 2 : (platform == 1 && lang == 0) ? 1 : 0
            if s == 0 || (score[id] ?? 0) >= s { continue }
            let start = strings + off
            guard start + len <= d.count else { continue }
            let enc: String.Encoding = platform == 1 ? .isoLatin1 : .utf16BigEndian
            guard let raw = String(bytes: d[start..<start + len], encoding: enc) else { continue }
            let value = raw.trimmingCharacters(in: CharacterSet(charactersIn: "\0 "))
            if value.isEmpty { continue }
            best[id] = value
            score[id] = s
        }

        // fvar header: version(4) axesArrayOffset(2) reserved(2) axisCount(2) axisSize(2); each axis starts with its tag.
        var axes = Set<String>()
        if fvarTable >= 0, fvarTable + 16 <= d.count {
            let first = fvarTable + u16(fvarTable + 4), count = u16(fvarTable + 8), size = u16(fvarTable + 10)
            for i in 0..<count {
                let a = first + i * size
                if size < 4 || a + 4 > d.count { break }
                axes.insert(tag(a))
            }
        }

        let typo = best[16]
        let family = typo ?? best[1] ?? URL(fileURLWithPath: path).deletingPathExtension().lastPathComponent
        let style = best[17] ?? best[2] ?? "Regular"
        let full = best[4] ?? family + " " + style
        return FontInfo(path: path, family: family, fullName: full, style: style,
                        hasTypoFamily: typo != nil, hasFvar: fvarTable >= 0, axes: axes)
    }
}

/// Groups items by key, keeping the order in which keys first appear.
func groupedInOrder<T>(_ items: [T], by key: (T) -> String) -> [[T]] {
    var order: [String] = [], groups: [String: [T]] = [:]
    for item in items {
        let k = key(item)
        if groups[k] == nil { order.append(k) }
        groups[k, default: []].append(item)
    }
    return order.map { groups[$0]! }
}

enum FontPicker {
    /// Per family, judged separately for upright and italic:
    /// 1. If a variable version exists, install only the variable files.
    /// 2. If the same font exists as OTF and TTF, install the OTF.
    /// Statics named after an axis ("Fraunces 72pt Soft") count as the variable font's family.
    static func pickBest(_ fonts: [FontInfo]) -> [FontInfo] {
        let variables = fonts.filter { $0.isVariable }
        let all = fonts.filter { f in !variables.contains { f.isCovered(by: $0) } }
        var chosen: [FontInfo] = []
        for family in groupedInOrder(all, by: { $0.familyKey + ($0.isItalic ? "|italic" : "") }) {
            var pool = family.filter { $0.isVariable }
            if pool.isEmpty { pool = family }
            for same in groupedInOrder(pool, by: { $0.nameKey }) {
                chosen.append(same.first { $0.isOTF } ?? same[0])
            }
        }
        return chosen
    }
}
