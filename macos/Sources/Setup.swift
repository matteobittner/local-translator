import AppKit

/// Guides through everything the app needs: Ollama, the model, the permission.
final class SetupWindow: NSObject {
    private enum Step: Equatable { case waiting, ollama, model, permission, ready, failed(String) }

    private let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 440, height: 210),
                                  styleMask: [.titled, .closable], backing: .buffered, defer: false)
    private let heading = NSTextField(labelWithString: "")
    private let body = NSTextField(wrappingLabelWithString: "")
    private let progress = NSProgressIndicator()
    private let button = NSButton(title: "", target: nil, action: nil)
    private var step = Step.waiting
    private var check: Translation?
    private var download: Translation?
    private var timer: Timer?
    private var trusted = Selection.isTrusted
    var onTrusted: (() -> Void)?

    private var ollama: URL? { NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.electron.ollama") }

    override init() {
        super.init()
        window.title = "Set Up Local Translator"
        window.isReleasedWhenClosed = false
        heading.font = .boldSystemFont(ofSize: 16)
        progress.isIndeterminate = false
        button.target = self
        button.action = #selector(act)
        button.keyEquivalent = "\r"
        let stack = NSStackView(views: [heading, body, progress, button])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 14
        stack.edgeInsets = NSEdgeInsets(top: 20, left: 24, bottom: 20, right: 24)
        window.contentView = stack
        body.widthAnchor.constraint(equalToConstant: 392).isActive = true
        progress.widthAnchor.constraint(equalToConstant: 392).isActive = true
    }

    func show() {
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        watch()
    }

    /// At login Ollama may start later than this app, so it gets some time.
    func showIfNeeded(tries: Int = 10) {
        look { [weak self] step in
            guard let self, step != .ready else { return }
            if step == .ollama, let ollama = self.ollama, tries > 0 {
                if tries == 10 { self.open(ollama) }
                DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.showIfNeeded(tries: tries - 1) }
            } else {
                self.show()
            }
        }
    }

    private func watch() {
        refresh()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] timer in
            guard let self, self.window.isVisible || self.download != nil else { return timer.invalidate() }
            self.refresh()
        }
    }

    private func look(_ found: @escaping (Step) -> Void) {
        let run = Translation()
        check = run
        run.start(["check", "--json", "--model", Settings.model]) { [weak self] event in
            guard let self, self.check === run else { return }
            switch (event.type, event.code) {
            case ("done", _): found(Selection.isTrusted ? .ready : .permission)
            case (_, "no_engine"): found(.ollama)
            case (_, "no_model"): found(.model)
            default: found(.failed(event.message ?? "Unknown error."))
            }
        }
    }

    private func refresh() {
        if Selection.isTrusted, !trusted {
            trusted = true
            onTrusted?()
        }
        guard download == nil else { return }
        look { [weak self] step in
            guard let self, self.download == nil, step != self.step else { return }
            self.show(step)
        }
    }

    private func show(_ step: Step) {
        self.step = step
        progress.isHidden = true
        button.isEnabled = true
        let small = Settings.model.hasSuffix(":4b")
        switch step {
        case .waiting:
            break
        case .ollama where ollama != nil:
            set("Step 1 of 3: Start Ollama", "Ollama is installed, but it is not running.", "Start Ollama")
        case .ollama:
            set("Step 1 of 3: Install Ollama",
                "Ollama is a free program that runs the translation model on your Mac. Download it, open it once, and come back. This window continues by itself.",
                "Download Ollama")
        case .model:
            set("Step 2 of 3: Download the language model",
                "This is needed only once and takes a while (about \(small ? "3.3" : "8.1") GB). After that, translations work without the internet.",
                "Download")
        case .permission:
            set("Step 3 of 3: Allow access to selected text",
                "Click the button and turn on “Local Translator” in the list. If it is already on, remove it with the minus button and add it again.",
                "Open System Settings")
        case .ready:
            set("Everything is ready",
                "Select text in any app and click the small button next to it, or press ⌃⌥T (Control + Option + T). You find the app at the top right in the menu bar.",
                "Done")
        case .failed(let message):
            set("Something is not working", message, "Try Again")
        }
    }

    private func set(_ title: String, _ text: String, _ action: String) {
        heading.stringValue = title
        body.stringValue = text
        button.title = action
    }

    @objc private func act() {
        switch step {
        case .waiting:
            break
        case .ollama:
            if let ollama { open(ollama) } else { NSWorkspace.shared.open(URL(string: "https://ollama.com/download/mac")!) }
        case .model:
            startDownload()
        case .permission:
            Selection.askForPermission() // puts the app into the list
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
        case .ready:
            window.close()
        case .failed:
            step = .waiting
            refresh()
        }
    }

    private func open(_ ollama: URL) {
        let options = NSWorkspace.OpenConfiguration()
        options.activates = false
        options.arguments = ["hidden"]
        NSWorkspace.shared.openApplication(at: ollama, configuration: options)
    }

    private func startDownload() {
        let run = Translation()
        download = run
        progress.doubleValue = 0
        progress.isHidden = false
        button.isEnabled = false
        run.start(["setup", "--json", "--model", Settings.model]) { [weak self] event in
            guard let self else { return }
            switch event.type {
            case "progress":
                self.progress.doubleValue = Double(event.percent ?? 0)
                self.body.stringValue = "Downloading … \(event.percent ?? 0) %. You can keep using your Mac."
            case "done":
                self.download = nil
                self.step = .waiting
                self.show()
            default:
                self.download = nil
                self.progress.isHidden = true
                self.button.isEnabled = true
                self.button.title = "Try Again"
                self.body.stringValue = event.message ?? "The download did not finish."
                self.show()
            }
        }
    }
}
