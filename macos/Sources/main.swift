import AppKit
import Carbon.HIToolbox
import ServiceManagement

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    private var statusItem: NSStatusItem!
    private var button: FloatingButton!
    private var result: ResultPanel!
    private var monitors: [Any] = []
    private var mouseDown = NSPoint.zero
    private var hotKey: EventHotKeyRef?
    private let setup = SetupWindow()
    private let loginItem = NSMenuItem(title: "Open at Login", action: #selector(toggleLogin), keyEquivalent: "")
    private let buttonItem = NSMenuItem(title: "Show Button Next to Selected Text", action: #selector(toggleButton), keyEquivalent: "")

    private let modelItems = Settings.models.map { model, title in
        let item = NSMenuItem(title: title, action: #selector(chooseModel), keyEquivalent: "")
        item.representedObject = model
        return item
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        button = FloatingButton()
        result = ResultPanel()
        button.onClick = { [weak self] in self?.translateSelection() }
        buildMenu()
        registerHotKey()
        watchMouseAndKeys()
        result.onSetupNeeded = { [weak self] in self?.setup.show() }
        // Key events arrive only on monitors added after the permission.
        setup.onTrusted = { [weak self] in self?.watchMouseAndKeys() }
        setup.showIfNeeded()
    }

    /// Opening the app again is what people do who cannot find its icon.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        setup.show()
        return false
    }

    // MARK: Menu

    private func buildMenu() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = NSImage(systemSymbolName: "character.bubble", accessibilityDescription: "Local Translator")
        let menu = NSMenu()
        menu.delegate = self
        menu.addItem(withTitle: "Translate Selection (⌃⌥T)", action: #selector(translateSelection), keyEquivalent: "")
        menu.addItem(buttonItem)
        menu.addItem(loginItem)
        menu.addItem(withTitle: "Set Up …", action: #selector(openSetup), keyEquivalent: "")
        menu.addItem(.separator())
        modelItems.forEach(menu.addItem)
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit", action: #selector(quit), keyEquivalent: "q")
        for item in menu.items { item.target = self }
        statusItem.menu = menu
    }

    func menuWillOpen(_ menu: NSMenu) {
        buttonItem.state = Settings.showButton ? .on : .off
        loginItem.state = SMAppService.mainApp.status == .enabled ? .on : .off
        for item in modelItems { item.state = item.representedObject as? String == Settings.model ? .on : .off }
    }

    @objc private func chooseModel(_ sender: NSMenuItem) {
        if let model = sender.representedObject as? String { Settings.model = model }
    }

    @objc private func toggleButton() {
        Settings.showButton.toggle()
        button.hide()
    }

    @objc private func toggleLogin() {
        do {
            if SMAppService.mainApp.status == .enabled {
                try SMAppService.mainApp.unregister()
            } else {
                try SMAppService.mainApp.register()
            }
        } catch {
            NSApp.activate(ignoringOtherApps: true)
            NSAlert(error: error).runModal()
        }
    }

    @objc private func openSetup() { setup.show() }
    @objc private func quit() { NSApp.terminate(nil) }

    // MARK: Noticing a selection

    private func watchMouseAndKeys() {
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        // Global monitors see only events that go to other apps, so clicks on
        // our own panels never end up here.
        let add = { (mask: NSEvent.EventTypeMask, handler: @escaping (NSEvent) -> Void) in
            if let monitor = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: handler) {
                self.monitors.append(monitor)
            }
        }
        add(.leftMouseDown) { [weak self] _ in
            self?.mouseDown = NSEvent.mouseLocation
            self?.button.hide()
            // The model can take ten seconds to load; a click must not cancel that.
            if self?.result.isTranslating == false { self?.result.hide() }
        }
        add(.leftMouseUp) { [weak self] event in
            guard let self, Settings.showButton, Selection.isTrusted else { return }
            let point = NSEvent.mouseLocation
            let dragged = hypot(point.x - self.mouseDown.x, point.y - self.mouseDown.y) > 4
            guard dragged || event.clickCount >= 2 else { return }
            // Give the app a moment to update its selection.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                if Selection.marked() != nil { self.button.show(at: point) }
            }
        }
        add(.keyDown) { [weak self] event in
            self?.button.hide()
            if event.keyCode == UInt16(kVK_Escape) { self?.result.hide() }
        }
    }

    // MARK: Translating

    @objc func translateSelection() {
        let point = button.isVisible
            ? NSPoint(x: button.frame.minX, y: button.frame.maxY) : NSEvent.mouseLocation
        button.hide()
        guard Selection.isTrusted else { return setup.show() }
        if let text = Selection.marked() {
            result.show(text, at: point)
        } else {
            Selection.viaClipboard { [weak self] text in self?.result.show(text ?? "", at: point) }
        }
    }

    private func registerHotKey() {
        var type = EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32(kEventHotKeyReleased))
        let me = Unmanaged.passUnretained(self).toOpaque()
        InstallEventHandler(GetApplicationEventTarget(), { _, _, context in
            guard let context else { return noErr }
            Unmanaged<AppDelegate>.fromOpaque(context).takeUnretainedValue().translateSelection()
            return noErr
        }, 1, &type, me, nil)
        let id = EventHotKeyID(signature: OSType(0x4C545241), id: 1) // "LTRA"
        RegisterEventHotKey(UInt32(kVK_ANSI_T), UInt32(controlKey | optionKey), id,
                            GetApplicationEventTarget(), 0, &hotKey)
    }
}

// Otherwise the app dies when the core stops reading a very long text early.
signal(SIGPIPE, SIG_IGN)
let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
app.setActivationPolicy(.accessory)
app.run()
