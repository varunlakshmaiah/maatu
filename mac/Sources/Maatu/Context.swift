import AppKit
import ApplicationServices

/// What surrounds the cursor: the field's text, the selection, the site, and anything just copied.
/// Sent to the gateway so cleanup can match names and tone. Password fields are never read.
@MainActor
enum Context {
    struct Field {
        let element: AXUIElement
        /// Text before the cursor, nil when the app does not expose it.
        let text: String?
        let selected: String?
    }

    private static func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
        var value: CFTypeRef?
        return AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success ? value : nil
    }

    static func focusedElement() -> AXUIElement? {
        guard let focused = attribute(AXUIElementCreateSystemWide(), kAXFocusedUIElementAttribute) else { return nil }
        // swiftlint:disable:next force_cast
        return (focused as! AXUIElement)
    }

    static func value(of element: AXUIElement) -> String? {
        if attribute(element, kAXSubroleAttribute) as? String == (kAXSecureTextFieldSubrole as String) { return nil }
        return attribute(element, kAXValueAttribute) as? String
    }

    static func field() -> Field? {
        guard let element = focusedElement() else { return nil }
        if attribute(element, kAXSubroleAttribute) as? String == (kAXSecureTextFieldSubrole as String) { return nil }
        var text = attribute(element, kAXValueAttribute) as? String
        // Keep only what comes before the cursor, when the app reports where the cursor is.
        if let full = text, let rangeValue = attribute(element, kAXSelectedTextRangeAttribute) {
            var range = CFRange()
            // swiftlint:disable:next force_cast
            if AXValueGetValue(rangeValue as! AXValue, .cfRange, &range), range.location >= 0, range.location <= (full as NSString).length {
                text = (full as NSString).substring(to: range.location)
            }
        }
        let selected = attribute(element, kAXSelectedTextAttribute) as? String
        return Field(element: element, text: text.map { String($0.suffix(1500)) }, selected: selected?.isEmpty == false ? selected : nil)
    }

    // MARK: Website

    // Browsers that answer "what is the front tab's URL" over AppleScript.
    nonisolated private static let browsers: [String: String] = [
        "com.apple.Safari": "tell application \"Safari\" to get URL of front document",
        "com.google.Chrome": "tell application \"Google Chrome\" to get URL of active tab of front window",
        "com.brave.Browser": "tell application \"Brave Browser\" to get URL of active tab of front window",
        "com.microsoft.edgemac": "tell application \"Microsoft Edge\" to get URL of active tab of front window",
        "company.thebrowser.Browser": "tell application \"Arc\" to get URL of active tab of front window",
        "com.vivaldi.Vivaldi": "tell application \"Vivaldi\" to get URL of active tab of front window",
    ]

    /// Host of the front tab when the focused app is a known browser. macOS asks once per browser for permission.
    nonisolated static func site(bundleID: String?) async -> String? {
        guard let bundleID, let source = browsers[bundleID] else { return nil }
        return await Task.detached {
            var error: NSDictionary?
            guard let url = NSAppleScript(source: source)?.executeAndReturnError(&error).stringValue else { return nil }
            return URL(string: url)?.host
        }.value
    }

    // MARK: Clipboard

    private static var lastChangeCount = NSPasteboard.general.changeCount
    private static var lastChange = Date.distantPast
    private static var timer: Timer?

    static func startWatchingClipboard() {
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in
            Task { @MainActor in
                let count = NSPasteboard.general.changeCount
                if count != lastChangeCount {
                    lastChangeCount = count
                    lastChange = Date()
                }
            }
        }
    }

    /// Maatu's own paste and copy must not count as the user copying something.
    static func ignoreClipboardChange() {
        lastChangeCount = NSPasteboard.general.changeCount
    }

    /// Text the user copied shortly before or during the recording.
    static func recentClipboard(since start: Date) -> String? {
        guard lastChange > start.addingTimeInterval(-3), let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else { return nil }
        return String(text.prefix(2000))
    }
}

/// Start and stop sounds, and ducking other audio while recording.
@MainActor
enum Audio {
    private static var savedVolume: Int?

    static func play(_ name: String) {
        guard Settings.bool("sounds") else { return }
        NSSound(named: name)?.play()
    }

    private static func script(_ source: String) -> NSAppleEventDescriptor? {
        var error: NSDictionary?
        return NSAppleScript(source: source)?.executeAndReturnError(&error)
    }

    static func duck() {
        guard Settings.bool("lowerVolume"), savedVolume == nil,
              let volume = script("output volume of (get volume settings)")?.int32Value else { return }
        savedVolume = Int(volume)
        _ = script("set volume output volume \(Int(Double(volume) * 0.25))")
    }

    static func restore() {
        guard let volume = savedVolume else { return }
        savedVolume = nil
        _ = script("set volume output volume \(volume)")
    }
}
