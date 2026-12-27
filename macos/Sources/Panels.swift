import AppKit
import AVFoundation

/// Settings that survive a restart.
enum Settings {
    private static let store = UserDefaults.standard
    static var target: String {
        get { store.string(forKey: "target") ?? "de" }
        set { store.set(newValue, forKey: "target") }
    }
    static let models = [("translategemma:4b", "Model 4B (Faster)"), ("translategemma:12b", "Model 12B (More Accurate)")]
    static var model: String {
        get { store.string(forKey: "model") ?? ProcessInfo.processInfo.environment["LOCAL_TRANSLATOR_MODEL"] 
            ?? (ProcessInfo.processInfo.physicalMemory >= 16 << 30 ? "translategemma:12b" : "translategemma:4b") }
        set { store.set(newValue, forKey: "model") }
    }
    static var alternative: String { store.string(forKey: "alternative") ?? "en" }
    static var showButton: Bool {
        get { store.object(forKey: "showButton") as? Bool ?? true }
        set { store.set(newValue, forKey: "showButton") }
    }
}

private func makePanel(_ size: NSSize) -> NSPanel {
    // Non-activating: the app with the marked text stays in front.
    let panel = NSPanel(contentRect: NSRect(origin: .zero, size: size),
                        styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
    panel.level = .popUpMenu
    panel.isOpaque = false
    panel.backgroundColor = .clear
    panel.hasShadow = true
    panel.hidesOnDeactivate = false
    panel.isReleasedWhenClosed = false
    panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
    return panel
}

/// Places a panel below a point and keeps it on the screen of that point.
private func place(_ panel: NSPanel, below point: NSPoint) {
    let screen = NSScreen.screens.first { NSMouseInRect(point, $0.frame, false) } ?? NSScreen.main
    guard let area = screen?.visibleFrame else { return }
    let size = panel.frame.size
    var origin = NSPoint(x: point.x + 8, y: point.y - size.height - 10)
    if origin.y < area.minY { origin.y = point.y + 14 }
    origin.x = max(area.minX + 4, min(origin.x, area.maxX - size.width - 4))
    origin.y = max(area.minY + 4, min(origin.y, area.maxY - size.height - 4))
    panel.setFrameOrigin(origin)
}

/// The small round button that appears next to marked text.
final class FloatingButton: NSObject {
    private let panel = makePanel(NSSize(width: 32, height: 32))
    private var timer: Timer?
    var onClick: (() -> Void)?
    var isVisible: Bool { panel.isVisible }
    var frame: NSRect { panel.frame }

    override init() {
        super.init()
        let image = NSImage(systemSymbolName: "character.bubble", accessibilityDescription: "Translate") ?? NSImage()
        let button = NSButton(image: image, target: self, action: #selector(click))
        button.isBordered = false
        button.contentTintColor = .white
        button.toolTip = "Translate"
        button.frame = NSRect(x: 0, y: 0, width: 32, height: 32)
        button.wantsLayer = true
        button.layer?.cornerRadius = 16
        button.layer?.backgroundColor = NSColor.systemBlue.cgColor
        panel.contentView = button
    }

    @objc private func click() { onClick?() }

    func show(at point: NSPoint) {
        place(panel, below: point)
        panel.orderFrontRegardless()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 6, repeats: false) { [weak self] _ in self?.hide() }
    }

    func hide() {
        timer?.invalidate()
        panel.orderOut(nil)
    }
}

/// The window with the translation.
final class ResultPanel: NSObject {
    private let panel = makePanel(NSSize(width: 400, height: 220))
    private let from = NSPopUpButton()
    private let to = NSPopUpButton()
    private let textView = NSTextView()
    private var copyButton = NSButton()
    private var readButton = NSButton()
    private let speaker = AVSpeechSynthesizer()
    private var translation: Translation?
    private var text = ""
    /// Called when Ollama or the model is missing.
    var onSetupNeeded: (() -> Void)?
    var isTranslating: Bool { translation != nil }
    var isVisible: Bool { panel.isVisible }
    var frame: NSRect { panel.frame }

    override init() {
        super.init()
        from.addItem(withTitle: "Automatic")
        from.lastItem?.representedObject = "auto"
        for language in Core.languages {
            for popup in [from, to] {
                popup.addItem(withTitle: language.name)
                popup.lastItem?.representedObject = language.code
            }
        }
        for popup in [from, to] {
            popup.target = self
            popup.action = #selector(changeLanguage)
        }

        let arrow = NSTextField(labelWithString: "→")
        let close = NSButton(title: "✕", target: self, action: #selector(hide))
        close.isBordered = false
        close.toolTip = "Close (Esc)"
        let header = NSStackView(views: [from, arrow, to, NSView(), close])

        textView.isEditable = false
        textView.drawsBackground = false
        textView.font = .systemFont(ofSize: 15)
        textView.textColor = .labelColor
        textView.autoresizingMask = [.width]
        textView.isVerticallyResizable = true
        textView.textContainer?.widthTracksTextView = true
        let scroll = NSScrollView()
        scroll.documentView = textView
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true

        copyButton = NSButton(title: "Copy", target: self, action: #selector(copyResult))
        copyButton.bezelStyle = .rounded
        readButton = NSButton(title: "Read Aloud", target: self, action: #selector(readAloud))
        readButton.bezelStyle = .rounded
        let footer = NSStackView(views: [NSView(), readButton, copyButton])

        let stack = NSStackView(views: [header, scroll, footer])
        stack.orientation = .vertical
        stack.edgeInsets = NSEdgeInsets(top: 12, left: 14, bottom: 12, right: 14)
        stack.translatesAutoresizingMaskIntoConstraints = false

        let background = NSVisualEffectView()
        background.material = .popover
        background.state = .active
        background.wantsLayer = true
        background.layer?.cornerRadius = 12
        background.layer?.masksToBounds = true
        background.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            stack.topAnchor.constraint(equalTo: background.topAnchor),
            stack.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            header.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
            scroll.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
            footer.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -28),
        ])
        panel.contentView = background
    }

    func show(_ text: String, at point: NSPoint) {
        self.text = text
        select(from, "auto")
        select(to, Settings.target)
        place(panel, below: point)
        panel.orderFrontRegardless()
        translate()
    }

    @objc func hide() {
        translation?.cancel()
        translation = nil
        speaker.stopSpeaking(at: .immediate)
        panel.orderOut(nil)
    }

    @objc private func changeLanguage(_ sender: NSPopUpButton) {
        if sender === to { Settings.target = code(to) }
        translate()
    }

    @objc private func copyResult() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(textView.string, forType: .string)
        hide()
    }

    /// A second click stops.
    @objc private func readAloud() {
        if speaker.stopSpeaking(at: .immediate) { return }
        let speech = AVSpeechUtterance(string: textView.string)
        speech.voice = AVSpeechSynthesisVoice(language: code(to))
        speaker.speak(speech)
    }

    private func translate() {
        translation?.cancel()
        speaker.stopSpeaking(at: .immediate)
        textView.string = "Translating …"
        copyButton.isEnabled = false
        readButton.isEnabled = false
        from.item(at: 0)?.title = "Automatic"
        var result = ""
        let run = Translation()
        translation = run
        run.start(["translate", "--json", "--from", code(from), "--to", code(to),
                   "--alt", Settings.alternative, "--model", Settings.model], input: text) { [weak self] event in
            guard let self, self.translation === run else { return }
            switch event.type {
            case "start":
                if self.code(self.from) == "auto", let found = event.from {
                    self.from.item(at: 0)?.title = "\(Core.name(found)) (detected)"
                }
                if let target = event.to { self.select(self.to, target) }
            case "delta":
                result += event.text ?? ""
                self.textView.string = result
            case "done":
                self.translation = nil
                self.copyButton.isEnabled = true
                let language = self.code(self.to)
                self.readButton.isEnabled = AVSpeechSynthesisVoice(language: language) != nil
                self.readButton.toolTip = self.readButton.isEnabled
                    ? "Click again to stop" : "This Mac has no voice for \(Core.name(language))"
            case "error":
                self.translation = nil
                if event.code == "no_engine" || event.code == "no_model" {
                    self.hide()
                    self.onSetupNeeded?()
                }
                self.textView.string = event.message ?? "Unknown error."
            default:
                break
            }
        }
    }

    private func code(_ popup: NSPopUpButton) -> String {
        popup.selectedItem?.representedObject as? String ?? "auto"
    }

    private func select(_ popup: NSPopUpButton, _ code: String) {
        let index = popup.indexOfItem(withRepresentedObject: code)
        if index >= 0 { popup.selectItem(at: index) }
    }
}
