import Foundation

/// Event driven: the kernel wakes us only when an entry in Downloads is added, renamed or rewritten.
/// A 2 s timer runs only while something is still downloading, then stops. Nothing runs while idle.
final class DownloadWatcher {
    static let tempExt: Set<String> = ["crdownload", "part", "partial", "tmp", "download", "opdownload"]
    static let quiet: TimeInterval = 3
    static let giveUp: TimeInterval = 2 * 3600

    private struct Pending { var signature: Int64?; var changed: Date; let first: Date }

    private let folder: URL
    private let onReady: (String) -> Void
    private let queue = DispatchQueue(label: "watcher", qos: .utility)
    private var source: DispatchSourceFileSystemObject?
    private var timer: DispatchSourceTimer?
    private var snapshot: [String: Int64] = [:]  // name -> cheap signature, to spot new or rewritten entries
    private var pending: [String: Pending] = [:]
    private var done: [String: Int64] = [:]
    private var paused = false

    init(folder: URL, onReady: @escaping (String) -> Void) {
        self.folder = folder
        self.onReady = onReady
    }

    var isPaused: Bool {
        get { queue.sync { paused } }
        set { queue.sync { paused = newValue } }
    }

    func start() {
        queue.sync {
            let fd = open(folder.path, O_EVTONLY)
            guard fd >= 0 else { Log.write("Cannot watch \(folder.path) (errno \(errno))."); return }
            let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .extend, .attrib], queue: queue)
            src.setEventHandler { [weak self] in self?.folderChanged() }
            src.setCancelHandler { close(fd) }
            snapshot = takeSnapshot()
            src.resume()
            source = src
        }
    }

    /// Picks up downloads that finished while the app was starting (for example right after login).
    func catchUp(window: TimeInterval) {
        queue.async {
            let since = Date().addingTimeInterval(-window)
            for name in self.entries() {
                let path = self.folder.appendingPathComponent(name).path
                guard let a = try? FileManager.default.attributesOfItem(atPath: path) else { continue }
                let created = a[.creationDate] as? Date ?? .distantPast
                let modified = a[.modificationDate] as? Date ?? .distantPast
                if created > since || modified > since { self.touch(path) }
            }
        }
    }

    private func entries() -> [String] {
        (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []
    }

    private func takeSnapshot() -> [String: Int64] {
        var s: [String: Int64] = [:]
        for name in entries() {
            guard let a = try? FileManager.default.attributesOfItem(atPath: folder.appendingPathComponent(name).path) else { continue }
            let size = (a[.size] as? NSNumber)?.int64Value ?? 0
            let time = Int64(((a[.modificationDate] as? Date)?.timeIntervalSince1970 ?? 0) * 1000)
            s[name] = size &* 31 &+ time
        }
        return s
    }

    // Runs on `queue`. Firefox and Safari rename into the final name, Chrome renames .crdownload: all show up here.
    private func folderChanged() {
        let now = takeSnapshot()
        for (name, sig) in now where snapshot[name] != sig {
            touch(folder.appendingPathComponent(name).path)
        }
        snapshot = now
    }

    private func touch(_ path: String) {
        let ext = URL(fileURLWithPath: path).pathExtension.lowercased()
        if paused || DownloadWatcher.tempExt.contains(ext) || FileUtil.isLink(path) { return }
        if !FileUtil.isDirectory(path) && !PackageScanner.isPackageFile(path) { return }
        if pending[path] == nil { pending[path] = Pending(signature: nil, changed: Date(), first: Date()) }
        armTimer()
    }

    private func armTimer() {
        guard timer == nil else { return }
        let t = DispatchSource.makeTimerSource(queue: queue)
        t.schedule(deadline: .now() + 2, repeating: 2, leeway: .milliseconds(500))
        t.setEventHandler { [weak self] in self?.tick() }
        t.resume()
        timer = t
    }

    private func tick() {
        let now = Date()
        var ready: [String] = []
        for (path, var p) in pending {
            guard let sig = FileUtil.signature(path), now.timeIntervalSince(p.first) < DownloadWatcher.giveUp else {
                pending[path] = nil; continue
            }
            if sig != p.signature { p.signature = sig; p.changed = now; pending[path] = p; continue }
            if now.timeIntervalSince(p.changed) < DownloadWatcher.quiet { continue }
            pending[path] = nil
            if done[path] == sig { continue } // same item, already handled
            done[path] = sig
            ready.append(path)
        }
        if pending.isEmpty { timer?.cancel(); timer = nil }
        for path in ready { onReady(path) }
    }
}
