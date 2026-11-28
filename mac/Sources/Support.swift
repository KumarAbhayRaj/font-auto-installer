import Foundation

/// Where the app keeps its own files. Everything lives under the user's home; nothing system wide.
enum AppPaths {
    static let fm = FileManager.default
    static let appDir: URL = {
        let dir = fm.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("FontAutoInstaller")
        try? fm.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }()
    static var workDir: URL { appDir.appendingPathComponent("work") }
    static var logFile: URL { appDir.appendingPathComponent("log.txt") }
    static var historyFile: URL { appDir.appendingPathComponent("history.txt") }
    static let downloads = fm.urls(for: .downloadsDirectory, in: .userDomainMask)[0]
    static let userFonts = fm.homeDirectoryForCurrentUser.appendingPathComponent("Library/Fonts")
}

/// Plain text log next to the history, trimmed when it passes 1 MB.
enum Log {
    private static let queue = DispatchQueue(label: "log")

    static func write(_ message: String) {
        queue.sync {
            let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate, .withTime, .withColonSeparatorInTime, .withSpaceBetweenDateAndTime])
            let line = stamp + "  " + message + "\n"
            let url = AppPaths.logFile
            if let size = (try? FileManager.default.attributesOfItem(atPath: url.path))?[.size] as? Int, size > 1_000_000 {
                let old = AppPaths.appDir.appendingPathComponent("log.txt.old")
                try? FileManager.default.removeItem(at: old)
                try? FileManager.default.moveItem(at: url, to: old)
            }
            if let h = try? FileHandle(forWritingTo: url) {
                h.seekToEndOfFile()
                h.write(Data(line.utf8))
                h.closeFile()
            } else {
                try? Data(line.utf8).write(to: url)
            }
        }
    }
}

enum FileUtil {
    static let fm = FileManager.default

    static func isLink(_ path: String) -> Bool {
        ((try? fm.attributesOfItem(atPath: path))?[.type] as? FileAttributeType) == .typeSymbolicLink
    }

    static func isDirectory(_ path: String) -> Bool {
        var dir: ObjCBool = false
        return !isLink(path) && fm.fileExists(atPath: path, isDirectory: &dir) && dir.boolValue
    }

    /// Regular files under a folder. Symlinks are never followed or returned.
    static func filesUnder(_ path: String) -> [String] {
        let keys: [URLResourceKey] = [.isRegularFileKey, .isSymbolicLinkKey]
        guard let e = fm.enumerator(at: URL(fileURLWithPath: path), includingPropertiesForKeys: keys) else { return [] }
        var files: [String] = []
        for case let url as URL in e {
            guard let v = try? url.resourceValues(forKeys: Set(keys)) else { continue }
            if v.isSymbolicLink == true { e.skipDescendants(); continue }
            if v.isRegularFile == true { files.append(url.path) }
        }
        return files
    }

    /// Changes while a file is still downloading or a folder is still being copied. nil when gone.
    static func signature(_ path: String) -> Int64? {
        func sig(_ p: String) -> Int64? {
            guard let a = try? fm.attributesOfItem(atPath: p) else { return nil }
            let size = (a[.size] as? NSNumber)?.int64Value ?? 0
            let time = Int64(((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) * 1000)
            return size &* 31 &+ time
        }
        if isDirectory(path) {
            var total: Int64 = 17
            for f in filesUnder(path) { total = total &* 31 &+ (sig(f) ?? 0) }
            return total
        }
        return sig(path)
    }
}
