import CoreText
import Foundation

enum InstallResult { case installed, alreadyInstalled, failed }

/// Per-user install: copying into ~/Library/Fonts is exactly what Font Book does for "Install".
enum FontInstaller {
    /// Normalized full and PostScript names of every font macOS already has, plus files in ~/Library/Fonts
    /// that may not be activated yet.
    static func installedNames() -> Set<String> {
        var names = Set<String>()
        let collection = CTFontCollectionCreateFromAvailableFonts(nil)
        if let descriptors = CTFontCollectionCreateMatchingFontDescriptors(collection) as? [CTFontDescriptor] {
            for d in descriptors {
                for key in [kCTFontDisplayNameAttribute, kCTFontNameAttribute] {
                    if let n = CTFontDescriptorCopyAttribute(d, key) as? String { names.insert(FontInfo.normalize(n)) }
                }
            }
        }
        for file in FileUtil.filesUnder(AppPaths.userFonts.path) where PackageScanner.fontExt.contains(PackageScanner.ext(file)) {
            if let f = FontInfo.read(file) { names.insert(f.nameKey) }
        }
        return names
    }

    /// Returns where the font now lives (nil when it was already there).
    static func install(_ font: FontInfo, installed: inout Set<String>) -> (InstallResult, String?) {
        if installed.contains(font.nameKey) { return (.alreadyInstalled, nil) }
        let fm = FileManager.default
        do {
            try fm.createDirectory(at: AppPaths.userFonts, withIntermediateDirectories: true)
            let (dest, sameFileThere) = freeDestination(font.path)
            if sameFileThere { return (.alreadyInstalled, nil) }
            try fm.copyItem(atPath: font.path, toPath: dest)
            installed.insert(font.nameKey)
            return (.installed, dest)
        } catch {
            Log.write("  Install failed for \(font.fullName): \(error.localizedDescription)")
            return (.failed, nil)
        }
    }

    /// Same file name already there: identical size means same font; otherwise pick "name_2.otf". Never overwrites.
    private static func freeDestination(_ source: String) -> (String, Bool) {
        let fm = FileManager.default
        let src = URL(fileURLWithPath: source)
        let name = src.deletingPathExtension().lastPathComponent, ext = src.pathExtension
        func size(_ p: String) -> Int64? { ((try? fm.attributesOfItem(atPath: p))?[.size] as? NSNumber)?.int64Value }
        var target = AppPaths.userFonts.appendingPathComponent(name + "." + ext).path
        if !fm.fileExists(atPath: target) { return (target, false) }
        if size(target) == size(source) { return (target, true) }
        var i = 2
        repeat {
            target = AppPaths.userFonts.appendingPathComponent("\(name)_\(i).\(ext)").path
            i += 1
        } while fm.fileExists(atPath: target)
        return (target, false)
    }
}
