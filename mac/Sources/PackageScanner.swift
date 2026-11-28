import Foundation

final class ScanResult {
    var fonts: [FontInfo] = []
    /// True when the download holds nothing but fonts and harmless extras. Only then is it sent to the Trash.
    var fontOnly = true
    var archiveCount = 0
}

/// Finds font files in a single file, a folder or a ZIP/RAR/7Z (nested archives too).
/// Port of windows/src/PackageScanner.cs. macOS ships bsdtar (libarchive) as /usr/bin/tar.
enum PackageScanner {
    static let maxDepth = 3
    static let maxArchiveBytes: Int64 = 500 * 1024 * 1024
    static let fontExt: Set<String> = ["ttf", "otf"]
    static let archiveExt: Set<String> = ["zip", "rar", "7z"]
    static let harmlessExt: Set<String> = [
        "", "woff", "woff2", "eot", "svg", "ttc", "txt", "md", "pdf", "rtf", "html", "htm", "url", "webloc",
        "doc", "docx", "png", "jpg", "jpeg", "gif", "webp", "css", "json", "ini", "ds_store", "license", "ofl",
    ]

    static func ext(_ path: String) -> String { URL(fileURLWithPath: path).pathExtension.lowercased() }

    static func isPackageFile(_ path: String) -> Bool {
        let e = ext(path)
        return fontExt.contains(e) || archiveExt.contains(e)
    }

    static func scan(_ path: String, workDir: URL) -> ScanResult {
        let r = ScanResult()
        visit(path, r, workDir, 0)
        return r
    }

    private static func visit(_ path: String, _ r: ScanResult, _ work: URL, _ depth: Int) {
        if FileUtil.isLink(path) { return }
        if FileUtil.isDirectory(path) {
            for f in FileUtil.filesUnder(path) { visitFile(f, r, work, depth) }
        } else if FileManager.default.fileExists(atPath: path) {
            visitFile(path, r, work, depth)
        }
    }

    private static func visitFile(_ file: String, _ r: ScanResult, _ work: URL, _ depth: Int) {
        let name = URL(fileURLWithPath: file).lastPathComponent
        if name.hasPrefix("._") || file.range(of: "__MACOSX", options: .caseInsensitive) != nil { return }
        let e = ext(file)

        if fontExt.contains(e) {
            if let info = FontInfo.read(file) { r.fonts.append(info) }
            else { Log.write("  Unreadable font skipped: \(file)"); r.fontOnly = false }
            return
        }

        if archiveExt.contains(e) {
            let size = ((try? FileManager.default.attributesOfItem(atPath: file))?[.size] as? NSNumber)?.int64Value ?? 0
            if depth >= maxDepth || size > maxArchiveBytes {
                Log.write("  Archive skipped (too deep or over 500 MB): \(file)")
                r.fontOnly = false
                return
            }
            let dest = work.appendingPathComponent("x\(r.archiveCount)")
            r.archiveCount += 1
            if !extract(file, to: dest, ext: e) { r.fontOnly = false }
            visit(dest.path, r, work, depth + 1) // use whatever did extract
            return
        }

        if !harmlessExt.contains(e) { r.fontOnly = false }
    }

    /// Copies the archive to a plain ASCII name first, then lets bsdtar unpack it.
    /// bsdtar refuses absolute paths and ".." entries by default, so nothing escapes `dest`.
    private static func extract(_ archive: String, to dest: URL, ext: String) -> Bool {
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: dest, withIntermediateDirectories: true)
            let local = dest.path + "." + ext
            try? fm.removeItem(atPath: local)
            try fm.copyItem(atPath: archive, toPath: local)

            let p = Process()
            p.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
            p.arguments = ["-xf", local, "-C", dest.path]
            let err = Pipe()
            p.standardError = err
            p.standardOutput = FileHandle.nullDevice
            try p.run()
            let msg = String(data: err.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8) ?? ""
            p.waitUntilExit()
            try? fm.removeItem(atPath: local)
            if p.terminationStatus == 0 { return true }
            Log.write("  Could not fully extract \(archive): \(msg.trimmingCharacters(in: .whitespacesAndNewlines))")
            return false
        } catch {
            Log.write("  Extract failed for \(archive): \(error.localizedDescription)")
            return false
        }
    }
}
