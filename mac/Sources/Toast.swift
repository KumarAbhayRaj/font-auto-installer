import AppKit
import CoreText

/// Panel that can never become key or main, so it never takes focus from the app you're typing in.
final class ToastPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Rounded card with a 1 px border. Colours resolve per appearance, so it follows light and dark mode.
final class CardView: NSView {
    var onHover: ((Bool) -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 12
        layer?.borderWidth = 1
        layer?.masksToBounds = true
    }
    required init?(coder: NSCoder) { fatalError() }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = NSColor.windowBackgroundColor.cgColor
        layer?.borderColor = NSColor.separatorColor.cgColor
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { onHover?(true) }
    override func mouseExited(with event: NSEvent) { onHover?(false) }
}

/// A row or button that reacts on the first click even though our app is never active.
final class ClickView: NSView {
    var onClick: (() -> Void)?

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = 8
    }
    required init?(coder: NSCoder) { fatalError() }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { onClick?() }
    override func resetCursorRects() { addCursorRect(bounds, cursor: .pointingHand) }
    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
    }
    override func mouseEntered(with event: NSEvent) { layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor }
    override func mouseExited(with event: NSEvent) { layer?.backgroundColor = nil }
}

/// Bottom-right card listing installed families, each name drawn in its own typeface. Click a name to copy it.
/// Port of windows/src/FontToast.cs. Fades after 5 s; hovering keeps it open.
final class Toast {
    static let width: CGFloat = 340, pad: CGFloat = 16, maxRows = 5
    private let panel: ToastPanel
    private var fadeTimer: Timer?
    private var hovering = false
    var onClose: (() -> Void)?

    init(title: String, subtitle: String, entries: [FontEntry]) {
        panel = ToastPanel(contentRect: NSRect(x: 0, y: 0, width: Toast.width, height: 100),
                           styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]

        let inner = Toast.width - Toast.pad * 2
        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false

        // Title row with a close button.
        let titleLabel = Toast.label(title, .systemFont(ofSize: 13, weight: .semibold), .labelColor)
        let close = ClickView()
        let x = Toast.label("✕", .systemFont(ofSize: 12), .secondaryLabelColor)
        Toast.pin(x, in: close, inset: 4)
        close.widthAnchor.constraint(equalToConstant: 24).isActive = true
        close.heightAnchor.constraint(equalToConstant: 22).isActive = true
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let top = NSStackView(views: [titleLabel, spacer, close])
        top.orientation = .horizontal
        top.widthAnchor.constraint(equalToConstant: inner).isActive = true
        stack.addArrangedSubview(Toast.indent(top))

        if !subtitle.isEmpty {
            let sub = Toast.indent(Toast.label(subtitle, .systemFont(ofSize: 11), .secondaryLabelColor, wrap: inner))
            stack.addArrangedSubview(sub)
            stack.setCustomSpacing(10, after: sub)
        }

        let shown = Array(entries.prefix(Toast.maxRows))
        for entry in shown { stack.addArrangedSubview(Toast.row(entry, width: inner + 16)) }
        if !shown.isEmpty {
            var hint = "Click a name to copy it"
            if entries.count > shown.count {
                hint = "+\(entries.count - shown.count) more in the menu bar under Recently installed fonts. " + hint + "."
            }
            stack.addArrangedSubview(Toast.indent(Toast.label(hint, .systemFont(ofSize: 10.5), .secondaryLabelColor, wrap: inner)))
        }

        let card = CardView()
        card.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor, constant: Toast.pad - 8),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor, constant: -(Toast.pad - 8)),
            stack.topAnchor.constraint(equalTo: card.topAnchor, constant: Toast.pad - 4),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor, constant: -Toast.pad),
            card.widthAnchor.constraint(equalToConstant: Toast.width),
        ])
        panel.contentView = card
        panel.setContentSize(card.fittingSize)

        close.onClick = { [weak self] in self?.close() }
        card.onHover = { [weak self] inside in self?.hover(inside) }
    }

    func show() {
        let screen = NSScreen.main ?? NSScreen.screens[0]
        let vf = screen.visibleFrame
        let size = panel.frame.size
        panel.setFrameOrigin(NSPoint(x: vf.maxX - size.width - 12, y: vf.minY + 12))
        panel.alphaValue = 1
        panel.orderFrontRegardless()
        scheduleFade()
        Log.write("Card shown: frame \(Toast.rect(panel.frame)), visible \(panel.isVisible), onscreen \(panel.occlusionState.contains(.visible)), screen \(Toast.rect(vf))")
    }

    private static func rect(_ r: NSRect) -> String { "\(Int(r.minX)),\(Int(r.minY)) \(Int(r.width))x\(Int(r.height))" }

    func close() {
        fadeTimer?.invalidate()
        panel.orderOut(nil)
        onClose?()
    }

    private func scheduleFade() {
        fadeTimer?.invalidate()
        fadeTimer = Timer.scheduledTimer(withTimeInterval: 5, repeats: false) { [weak self] _ in self?.fade() }
    }

    private func fade() {
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.5
            self.panel.animator().alphaValue = 0
        }, completionHandler: { [weak self] in
            guard let self = self, !self.hovering else { return }
            self.close()
        })
    }

    private func hover(_ inside: Bool) {
        hovering = inside
        if inside { fadeTimer?.invalidate(); panel.alphaValue = 1 } else { scheduleFade() }
    }

    // MARK: building blocks

    static func label(_ text: String, _ font: NSFont, _ color: NSColor, wrap: CGFloat? = nil) -> NSTextField {
        let l = wrap == nil ? NSTextField(labelWithString: text) : NSTextField(wrappingLabelWithString: text)
        l.font = font
        l.textColor = color
        l.lineBreakMode = wrap == nil ? .byTruncatingTail : .byWordWrapping
        l.translatesAutoresizingMaskIntoConstraints = false
        if let w = wrap {
            l.preferredMaxLayoutWidth = w
            l.widthAnchor.constraint(equalToConstant: w).isActive = true
        }
        return l
    }

    /// Lines text up with the font names, which sit 8 pt inside their hover rows.
    static func indent(_ view: NSView) -> NSView {
        let box = NSView()
        box.translatesAutoresizingMaskIntoConstraints = false
        view.translatesAutoresizingMaskIntoConstraints = false
        box.addSubview(view)
        NSLayoutConstraint.activate([
            view.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 8),
            view.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -8),
            view.topAnchor.constraint(equalTo: box.topAnchor),
            view.bottomAnchor.constraint(equalTo: box.bottomAnchor),
        ])
        return box
    }

    static func pin(_ child: NSView, in parent: NSView, inset: CGFloat) {
        child.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(child)
        NSLayoutConstraint.activate([
            child.centerXAnchor.constraint(equalTo: parent.centerXAnchor),
            child.centerYAnchor.constraint(equalTo: parent.centerYAnchor),
        ])
    }

    static func row(_ entry: FontEntry, width: CGFloat) -> NSView {
        let row = ClickView()
        row.translatesAutoresizingMaskIntoConstraints = false
        let name = label(entry.family, previewFont(entry, size: 20), .labelColor)
        let detail = label(entry.detail, .systemFont(ofSize: 11), .secondaryLabelColor)
        row.addSubview(name)
        row.addSubview(detail)
        NSLayoutConstraint.activate([
            row.widthAnchor.constraint(equalToConstant: width),
            name.leadingAnchor.constraint(equalTo: row.leadingAnchor, constant: 8),
            name.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -8),
            name.topAnchor.constraint(equalTo: row.topAnchor, constant: 6),
            detail.leadingAnchor.constraint(equalTo: name.leadingAnchor),
            detail.trailingAnchor.constraint(lessThanOrEqualTo: row.trailingAnchor, constant: -8),
            detail.topAnchor.constraint(equalTo: name.bottomAnchor, constant: 1),
            detail.bottomAnchor.constraint(equalTo: row.bottomAnchor, constant: -6),
        ])
        row.onClick = {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(entry.family, forType: .string)
            detail.stringValue = "Copied \u{201C}\(entry.family)\u{201D}"
            detail.textColor = .controlAccentColor
        }
        return row
    }

    /// Draws the name in its own typeface straight from the installed file (works before macOS activates it),
    /// then by family name, then falls back to the system font.
    static func previewFont(_ entry: FontEntry, size: CGFloat) -> NSFont {
        if let p = entry.filePath,
           let descriptors = CTFontManagerCreateFontDescriptorsFromURL(URL(fileURLWithPath: p) as CFURL) as? [CTFontDescriptor],
           let d = descriptors.first {
            return CTFontCreateWithFontDescriptor(d, size, nil) as NSFont
        }
        if let f = NSFontManager.shared.font(withFamily: entry.family, traits: [], weight: 5, size: size) { return f }
        return .systemFont(ofSize: size * 0.85)
    }
}
