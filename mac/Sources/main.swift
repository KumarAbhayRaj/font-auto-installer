import AppKit
import CoreText
import ServiceManagement

let bundleID = "com.kumarabhayraj.fontautoinstaller"
let showNotice = Notification.Name(bundleID + ".show")
let supportURL = URL(string: "https://kumarabhayraj.github.io/font-auto-installer/#support")!

/// "Aa" drawn as a template image, so macOS tints it for light and dark menu bars. No icon file needed.
enum MenuIcon {
    static let image: NSImage = {
        let img = NSImage(size: NSSize(width: 22, height: 16), flipped: false) { rect in
            let attrs: [NSAttributedString.Key: Any] = [.font: NSFont.systemFont(ofSize: 13, weight: .semibold),
                                                        .foregroundColor: NSColor.black]
            let s = NSAttributedString(string: "Aa", attributes: attrs)
            let size = s.size()
            s.draw(at: NSPoint(x: (rect.width - size.width) / 2, y: (rect.height - size.height) / 2))
            return true
        }
        img.isTemplate = true
        return img
    }()
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var watcher: DownloadWatcher!
    private let jobs = DispatchQueue(label: "jobs", qos: .utility)
    private var toast: Toast?
    private let recentItem = NSMenuItem(title: "Recently installed fonts", action: nil, keyEquivalent: "")
    private let pauseItem = NSMenuItem(title: "Pause watching", action: #selector(togglePause), keyEquivalent: "")
    private let loginItem = NSMenuItem(title: "Start at login", action: #selector(toggleLogin), keyEquivalent: "")

    func applicationDidFinishLaunching(_ notification: Notification) {
        try? FileManager.default.removeItem(at: AppPaths.workDir)

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        statusItem.button?.image = MenuIcon.image
        statusItem.button?.toolTip = "Font Auto Installer"

        let menu = NSMenu()
        menu.delegate = self
        let watching = NSMenuItem(title: "Watching Downloads", action: nil, keyEquivalent: "")
        watching.isEnabled = false
        menu.addItem(watching)
        menu.addItem(.separator())
        recentItem.submenu = NSMenu()
        menu.addItem(recentItem)
        menu.addItem(pauseItem)
        menu.addItem(NSMenuItem(title: "Open log", action: #selector(openLog), keyEquivalent: ""))
        menu.addItem(NSMenuItem(title: "Open fonts folder", action: #selector(openFonts), keyEquivalent: ""))
        menu.addItem(loginItem)
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Support the app (RTX 5090 fund)", action: #selector(openSupport), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: "Quit", action: #selector(quit), keyEquivalent: "q"))
        for item in menu.items where item.action != nil { item.target = self }
        statusItem.menu = menu

        // --test-card: show a sample card, log what happened, quit after 8 s. Used by CI and for bug reports.
        if CommandLine.arguments.contains("--test-card") {
            let sample = FontEntry(family: "Georgia", detail: "Test card  ·  Regular", filePath: nil, isNew: true)
            showCard("Installed 1 font", "test.zip moved to Trash.", [sample])
            DispatchQueue.main.asyncAfter(deadline: .now() + 8) { NSApp.terminate(nil) }
            return
        }

        applyLoginDefault()

        watcher = DownloadWatcher(folder: AppPaths.downloads) { [weak self] path in
            self?.jobs.async { self?.process(path) }
        }
        watcher.start()
        watcher.catchUp(window: 15 * 60)

        DistributedNotificationCenter.default().addObserver(self, selector: #selector(showRunning),
                                                            name: showNotice, object: nil)
        Log.write("Started. Watching \(AppPaths.downloads.path)")

        let defaults = UserDefaults.standard
        if !defaults.bool(forKey: "welcomed") {
            defaults.set(true, forKey: "welcomed")
            showCard("Font Auto Installer is on", "New fonts in Downloads will install automatically. Find the Aa icon in the menu bar.", [])
        }
    }

    // MARK: jobs

    private func process(_ path: String) {
        let report = FontJob.run(path, dryRun: false)
        guard report.found > 0 else { return }
        let entries = report.entries()
        DispatchQueue.main.async { self.showCard(report.title, report.subtitle, entries) }
    }

    private func showCard(_ title: String, _ subtitle: String, _ entries: [FontEntry]) {
        if frontAppIsFullscreen() {
            let front = NSWorkspace.shared.frontmostApplication?.localizedName ?? "?"
            Log.write("Popup skipped: \(front) is fullscreen. See Recently installed fonts.")
            return
        }
        toast?.close()
        Log.write("Card: \(title)")
        let t = Toast(title: title, subtitle: subtitle, entries: entries)
        t.onClose = { [weak self, weak t] in if self?.toast === t { self?.toast = nil } }
        toast = t
        t.show()
    }

    /// Fullscreen games, videos and presentations: the front app has a normal-level window covering the screen.
    private func frontAppIsFullscreen() -> Bool {
        guard let app = NSWorkspace.shared.frontmostApplication, let screen = NSScreen.main,
              app.bundleIdentifier != "com.apple.finder",
              let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return false }
        for w in list {
            guard (w[kCGWindowOwnerPID as String] as? Int) == Int(app.processIdentifier),
                  (w[kCGWindowLayer as String] as? Int) == 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary,
                  let rect = CGRect(dictionaryRepresentation: b as CFDictionary) else { continue }
            if rect.width >= screen.frame.width && rect.height >= screen.frame.height { return true }
        }
        return false
    }

    /// Double-clicking the app while it runs doesn't start a second copy: macOS sends this "reopen" instead.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showRunning()
        return false
    }

    @objc private func showRunning() {
        showCard("Font Auto Installer is already running",
                 (watcher.isPaused ? "Paused. " : "Watching Downloads. ") + "Find the Aa icon in the menu bar.", [])
    }

    // MARK: menu

    func menuNeedsUpdate(_ menu: NSMenu) {
        guard menu === statusItem.menu else { return }
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off

        let sub = NSMenu()
        let recent = InstallHistory.recent(50)
        if recent.isEmpty {
            let empty = NSMenuItem(title: "Nothing yet. Download a font and it shows up here.", action: nil, keyEquivalent: "")
            empty.isEnabled = false
            sub.addItem(empty)
        } else {
            let hint = NSMenuItem(title: "Newest first. Click a name to copy it.", action: nil, keyEquivalent: "")
            hint.isEnabled = false
            sub.addItem(hint)
            for entry in recent {
                let item = NSMenuItem(title: entry.family, action: #selector(copyName(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = entry.family
                let title = NSMutableAttributedString(string: entry.family,
                                                      attributes: [.font: Toast.previewFont(entry, size: 15)])
                title.append(NSAttributedString(string: "   " + entry.detail,
                                                attributes: [.font: NSFont.systemFont(ofSize: 11),
                                                             .foregroundColor: NSColor.secondaryLabelColor]))
                item.attributedTitle = title
                sub.addItem(item)
            }
        }
        recentItem.submenu = sub
    }

    @objc private func copyName(_ sender: NSMenuItem) {
        guard let name = sender.representedObject as? String else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(name, forType: .string)
    }

    @objc private func togglePause() {
        watcher.isPaused.toggle()
        let paused = watcher.isPaused
        pauseItem.title = paused ? "Resume watching" : "Pause watching"
        statusItem.button?.appearsDisabled = paused
        statusItem.button?.toolTip = paused ? "Font Auto Installer (paused)" : "Font Auto Installer"
        Log.write(paused ? "Paused." : "Resumed.")
    }

    @objc private func openLog() {
        if !FileManager.default.fileExists(atPath: AppPaths.logFile.path) { Log.write("Log opened.") }
        NSWorkspace.shared.open(AppPaths.logFile)
    }

    @objc private func openFonts() {
        try? FileManager.default.createDirectory(at: AppPaths.userFonts, withIntermediateDirectories: true)
        NSWorkspace.shared.open(AppPaths.userFonts)
    }

    @objc private func openSupport() { NSWorkspace.shared.open(supportURL) }

    /// Starts at login by default, like the Windows version, unless the user turned it off.
    private func applyLoginDefault() {
        if UserDefaults.standard.bool(forKey: "loginDisabled") { return }
        if SMAppService.mainApp.status != .enabled {
            do { try SMAppService.mainApp.register() } catch { Log.write("Start at login failed: \(error.localizedDescription)") }
        }
    }

    @objc private func toggleLogin() {
        let on = SMAppService.mainApp.status == .enabled
        do {
            if on { try SMAppService.mainApp.unregister() } else { try SMAppService.mainApp.register() }
            UserDefaults.standard.set(on, forKey: "loginDisabled")
        } catch {
            Log.write("Start at login change failed: \(error.localizedDescription)")
        }
    }

    @objc private func quit() {
        Log.write("Quit.")
        NSApp.terminate(nil)
    }
}

// MARK: entry point

let args = CommandLine.arguments
if let i = args.firstIndex(of: "--scan"), i + 1 < args.count {
    exit(ScanReport.run(args[i + 1]))
}

// One copy only: a second launch just asks the running one to say hello.
let others = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
    .filter { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
if !others.isEmpty && !args.contains("--test-card") {
    DistributedNotificationCenter.default().postNotificationName(showNotice, object: nil, userInfo: nil, deliverImmediately: true)
    exit(0)
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
