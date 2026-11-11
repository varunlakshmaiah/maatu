import AppKit

/// Text goes in and out of other apps through the clipboard, which is put back afterwards.
@MainActor
enum Inserter {
    private typealias Snapshot = [[NSPasteboard.PasteboardType: Data]]
    private static let pasteboard = NSPasteboard.general

    private static func snapshot() -> Snapshot {
        (pasteboard.pasteboardItems ?? []).map { item in
            Dictionary(uniqueKeysWithValues: item.types.compactMap { type in item.data(forType: type).map { (type, $0) } })
        }
    }

    private static func restore(_ snapshot: Snapshot) {
        pasteboard.clearContents()
        pasteboard.writeObjects(snapshot.map { contents in
            let item = NSPasteboardItem()
            for (type, data) in contents { item.setData(data, forType: type) }
            return item
        })
    }

    private static func press(_ key: CGKeyCode, flags: CGEventFlags = .maskCommand) {
        let source = CGEventSource(stateID: .hidSystemState)
        for down in [true, false] {
            let event = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: down)
            // Explicit flags: the user may still be holding the dictation modifier.
            event?.flags = flags
            event?.post(tap: .cghidEventTap)
        }
    }

    /// Return, to send the message that was just pasted.
    static func pressReturn() { press(36, flags: []) }

    /// Puts text at the cursor: by pasting, or by typing it for apps and fields that refuse a paste.
    static func insert(_ text: String) async {
        if Settings.bool("typeInsteadOfPaste") { type(text) } else { await paste(text) }
    }

    /// Types the text as keystrokes. Slower than pasting and leaves the clipboard untouched.
    static func type(_ text: String) {
        let source = CGEventSource(stateID: .hidSystemState)
        for (index, line) in text.components(separatedBy: "\n").enumerated() {
            if index > 0 { press(36, flags: []) }
            // Events carry a short string each; long ones are silently truncated by some apps.
            var units = Array(line.utf16)
            while !units.isEmpty {
                let chunk = Array(units.prefix(16))
                units.removeFirst(chunk.count)
                for down in [true, false] {
                    let event = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: down)
                    event?.flags = []
                    event?.keyboardSetUnicodeString(stringLength: chunk.count, unicodeString: chunk)
                    event?.post(tap: .cghidEventTap)
                }
                usleep(4000)
            }
        }
    }

    /// Cmd+Z in the focused app.
    static func undo() { press(6) }

    static func paste(_ text: String) async {
        let saved = snapshot()
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        press(9) // V
        // The target app reads the clipboard asynchronously; restoring sooner pastes the old contents.
        try? await Task.sleep(for: .milliseconds(400))
        restore(saved)
        Context.ignoreClipboardChange()
    }

    /// The current selection in the focused app, via Cmd+C. Nil when nothing is selected.
    static func copySelection() async -> String? {
        let saved = snapshot()
        pasteboard.clearContents()
        let before = pasteboard.changeCount
        press(8) // C
        for _ in 0..<10 where pasteboard.changeCount == before {
            try? await Task.sleep(for: .milliseconds(40))
        }
        let selection = pasteboard.changeCount == before ? nil : pasteboard.string(forType: .string)
        restore(saved)
        Context.ignoreClipboardChange()
        return selection?.isEmpty == false ? selection : nil
    }
}
