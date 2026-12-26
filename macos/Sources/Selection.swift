import AppKit
import ApplicationServices

/// Reads the marked text of whichever app is in front.
enum Selection {
    static var isTrusted: Bool { AXIsProcessTrusted() }

    static func askForPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([key: true] as CFDictionary)
    }

    /// Asks the front app through the accessibility interface.
    static func marked() -> String? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, 0.5)
        // Electron apps such as VS Code or Slack only answer after this.
        AXUIElementSetAttributeValue(element, "AXManualAccessibility" as CFString, kCFBooleanTrue)

        guard let focused = copy(element, kAXFocusedUIElementAttribute),
              CFGetTypeID(focused) == AXUIElementGetTypeID() else { return nil }
        let text = copy(focused as! AXUIElement, kAXSelectedTextAttribute) as? String
        return text.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : $0 }
    }

    private static func copy(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &value) == .success else { return nil }
        return value
    }

    /// For apps that do not answer: press ⌘C, read the text and put the old
    /// clipboard back. Used only when the user asked for a translation.
    static func viaClipboard(_ done: @escaping (String?) -> Void) {
        let board = NSPasteboard.general
        let saved: [NSPasteboardItem] = (board.pasteboardItems ?? []).map { item in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) { copy.setData(data, forType: type) }
            }
            return copy
        }
        let before = board.changeCount
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: 8, keyDown: down) // C
            event?.flags = .maskCommand
            event?.post(tap: .cghidEventTap)
        }
        func poll(_ tries: Int) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                if board.changeCount == before {
                    if tries > 0 { poll(tries - 1) } else { done(nil) }
                    return
                }
                let text = board.string(forType: .string)
                board.clearContents()
                if !saved.isEmpty { board.writeObjects(saved) }
                done(text)
            }
        }
        poll(40) // a late copy would replace the clipboard for good
    }
}
