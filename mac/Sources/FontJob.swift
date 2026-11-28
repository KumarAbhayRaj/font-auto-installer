import Foundation

struct FontEntry {
    let family: String
    let detail: String
    let filePath: String?   // installed file, used to draw the name in its own font
    let isNew: Bool
}

final class JobReport {
    let source: String
    var all: [FontInfo] = []
    var outcomes: [(font: FontInfo, result: InstallResult, path: String?)] = []
    var fontOnly = false
    var trashed = false

    init(source: String) { self.source = source }

    var found: Int { all.count }
    func count(_ r: InstallResult) -> Int { outcomes.filter { $0.result == r }.count }
    func names(_ r: InstallResult) -> [String] { outcomes.filter { $0.result == r }.map { $0.font.fullName } }

    func add(_ font: FontInfo, _ result: InstallResult, _ path: String?) {
        outcomes.append((font, result, path))
        Log.write("  \(result): \(font.fullName)  (\(URL(fileURLWithPath: font.path).lastPathComponent))")
    }

    var sourceName: String { URL(fileURLWithPath: source).lastPathComponent }

    var title: String {
        let n = count(.installed)
        if n > 0 { return "Installed \(n) " + (n == 1 ? "font" : "fonts") }
        if count(.failed) > 0 { return "Font install failed" }
        return "Fonts already installed"
    }

    var subtitle: String {
        var s = sourceName + (trashed ? " moved to Trash." : fontOnly ? " kept in Downloads." : " kept in Downloads (it has other files).")
        let skipped = count(.alreadyInstalled), failed = count(.failed)
        if skipped > 0 && count(.installed) > 0 { s += " Skipped \(skipped) already installed." }
        if failed > 0 { s += " \(failed) failed, see log." }
        return s
    }

    /// One row per family: newly installed first, then ones you already had.
    func entries() -> [FontEntry] {
        let rows = groupedInOrder(outcomes.filter { $0.result != .failed }, by: { $0.font.familyKey }).map { g -> FontEntry in
            let fresh = g.filter { $0.result == .installed }
            let source = fresh.isEmpty ? g : fresh
            let preview = source.sorted { !$0.font.isItalic && $1.font.isItalic }.compactMap { $0.path }.first
            let detail = fresh.isEmpty ? "Already installed" : JobReport.describe(fresh.map { $0.font })
            let name = g.map { $0.font.family }.min { $0.count < $1.count }! // shortest = plain family name
            return FontEntry(family: name, detail: detail, filePath: preview, isNew: !fresh.isEmpty)
        }
        return rows.filter { $0.isNew } + rows.filter { !$0.isNew }
    }

    static func describe(_ fonts: [FontInfo]) -> String {
        if fonts.contains(where: { $0.isVariable }) {
            var text = "Variable, all weights"
            if fonts.contains(where: { $0.isVariable && $0.isItalic }) { text += " + italic" }
            let statics = fonts.filter { !$0.isVariable }.count
            if statics > 0 { text += " + \(statics) " + (statics == 1 ? "italic" : "italics") }
            return text
        }
        return fonts.count == 1 ? fonts[0].style : "\(fonts.count) styles"
    }
}

/// One download in, fonts installed, download trashed. Shared by the menu bar app and --scan.
enum FontJob {
    static func run(_ path: String, dryRun: Bool) -> JobReport {
        let report = JobReport(source: path)
        let work = AppPaths.workDir.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: work) }

        let scan = PackageScanner.scan(path, workDir: work)
        report.all = scan.fonts
        report.fontOnly = scan.fontOnly
        if scan.fonts.isEmpty { return report }

        Log.write((dryRun ? "[dry run] " : "") + "Fonts found in \(path): \(scan.fonts.count)")
        var installed = FontInstaller.installedNames()
        for font in FontPicker.pickBest(scan.fonts) {
            if dryRun {
                report.add(font, installed.contains(font.nameKey) ? .alreadyInstalled : .installed, nil)
            } else {
                let (result, dest) = FontInstaller.install(font, installed: &installed)
                report.add(font, result, dest)
            }
        }
        if dryRun { return report }

        if report.count(.failed) == 0 && scan.fontOnly {
            do {
                try FileManager.default.trashItem(at: URL(fileURLWithPath: path), resultingItemURL: nil)
                report.trashed = true
                Log.write("  Moved to Trash.")
            } catch {
                Log.write("  Could not move to Trash: \(error.localizedDescription)")
            }
        } else {
            Log.write("  Download kept in place.")
        }
        InstallHistory.append(report)
        return report
    }
}

/// Remembers what got installed, so a missed popup isn't lost. Same tab separated format as Windows.
enum InstallHistory {
    private static let queue = DispatchQueue(label: "history")

    static func append(_ report: JobReport) {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HH:mm"
        let stamp = f.string(from: Date())
        let lines = report.entries().filter { $0.isNew }.map {
            [stamp, clean($0.family), clean($0.detail), $0.filePath ?? "", clean(report.sourceName)].joined(separator: "\t") + "\n"
        }
        if lines.isEmpty { return }
        queue.sync {
            let url = AppPaths.historyFile
            let data = Data(lines.joined().utf8)
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile(); h.write(data); h.closeFile()
            } else {
                try? data.write(to: url)
            }
        }
    }

    /// Newest first, one row per family.
    static func recent(_ max: Int) -> [FontEntry] {
        let text = queue.sync { (try? String(contentsOf: AppPaths.historyFile, encoding: .utf8)) ?? "" }
        let parse = DateFormatter(); parse.dateFormat = "yyyy-MM-dd HH:mm"
        let show = DateFormatter(); show.dateFormat = "d MMM"
        var seen = Set<String>(), result: [FontEntry] = []
        for line in text.split(separator: "\n").reversed() where result.count < max {
            let p = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard p.count >= 5, seen.insert(p[1].lowercased()).inserted else { continue }
            let date = parse.date(from: p[0]).map { show.string(from: $0) } ?? p[0]
            result.append(FontEntry(family: p[1], detail: date + "  ·  " + p[2], filePath: p[3].isEmpty ? nil : p[3], isNew: true))
        }
        return result
    }

    private static func clean(_ s: String) -> String {
        s.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\r", with: " ")
    }
}

/// `FontAutoInstaller --scan <path>`: prints what would happen, changes nothing.
enum ScanReport {
    static func run(_ path: String) -> Int32 {
        let r = FontJob.run(path, dryRun: true)
        var out = "\nFonts found: \(r.found)\n"
        for f in r.all {
            let kind = f.isVariable ? "variable" : "static  "
            out += "  \(f.isOTF ? "OTF" : "TTF")  \(kind)  \(f.fullName)  [\(URL(fileURLWithPath: f.path).lastPathComponent)]\n"
        }
        let add = r.names(.installed), skip = r.names(.alreadyInstalled)
        out += "Would install: \(add.count)\n" + add.map { "  + \($0)\n" }.joined()
        out += "Already installed (skip): \(skip.count)\n" + skip.map { "  = \($0)\n" }.joined()
        out += "Download would go to Trash: " + (r.found > 0 && r.fontOnly ? "yes" : "no") + "\n"
        print(out, terminator: "")
        return 0
    }
}
