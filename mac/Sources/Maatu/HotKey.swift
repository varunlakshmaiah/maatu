import AppKit

/// Modifier keys that can be held to record: the ones a MacBook keyboard has. Raw value is the virtual key code.
enum HotKey: Int, CaseIterable, Identifiable {
    case none = -1, rightOption = 61, rightCommand = 54, rightShift = 60, fn = 63

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .none: "Off"
        case .rightOption: "Right Option"
        case .rightCommand: "Right Command"
        case .rightShift: "Right Shift"
        case .fn: "Fn (Globe)"
        }
    }

    private var flag: NSEvent.ModifierFlags {
        switch self {
        case .rightOption: .option
        case .rightCommand: .command
        case .rightShift: .shift
        case .fn: .function
        case .none: []
        }
    }

    fileprivate func isDown(in event: NSEvent) -> Bool { event.modifierFlags.contains(flag) }
}

/// Watches modifier keys system-wide and reports hold and release.
@MainActor
final class HotKeyMonitor {
    private var monitors: [Any] = []
    private var held: HotKey?
    var onDown: (HotKey, _ shift: Bool) -> Void = { _, _ in }
    /// `control` is whether Control was down at release (send after pasting).
    var onUp: (_ control: Bool) -> Void = { _ in }
    var onEscape: () -> Void = {}
    /// Another key was pressed while the dictate key is held: the user is typing a shortcut, not dictating.
    var onChord: () -> Void = {}
    var onCycle: () -> Void = {}

    func start() {
        // Esc cancels a recording from any app.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            Task { @MainActor in self?.handleKey(event) }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { [weak self] event in
            self?.handleKey(event)
            return event
        }) { monitors.append(monitor) }
        // A mouse button can stand in for the dictate key: hold to talk, double-click for hands-free.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: [.otherMouseDown, .otherMouseUp], handler: { [weak self] event in
            Task { @MainActor in self?.handleMouse(event) }
        }) { monitors.append(monitor) }
        // Global for other apps, local for our own windows.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            self?.handle(event)
            return event
        }) { monitors.append(monitor) }
    }

    func handleKey(_ event: NSEvent) {
        // The Cmd+C and Cmd+V that Maatu itself presses arrive here too.
        guard event.cgEvent?.getIntegerValueField(.eventSourceUnixProcessID) != Int64(getpid()) else { return }
        pressed(event.keyCode)
    }

    func pressed(_ code: UInt16) {
        if code == 53 { onEscape() } else if held != nil { onChord() }
    }

    private func handleMouse(_ event: NSEvent) {
        let button = UserDefaults.standard.integer(forKey: "mouseButton")
        guard button > 0, event.buttonNumber == button else { return }
        let dictate = HotKey(rawValue: UserDefaults.standard.integer(forKey: "dictateKey")) ?? .rightOption
        if event.type == .otherMouseDown { onDown(dictate, false) } else { onUp(event.modifierFlags.contains(.control)) }
    }

    func handle(_ event: NSEvent) {
        if let key = held {
            if Int(event.keyCode) == key.rawValue, !key.isDown(in: event) {
                held = nil
                onUp(event.modifierFlags.contains(.control))
            }
            return
        }
        let cycle = HotKey(rawValue: UserDefaults.standard.integer(forKey: "cycleKey")) ?? .none
        if cycle != .none, cycle.rawValue == Int(event.keyCode) {
            if cycle.isDown(in: event) { onCycle() }
            return
        }
        let dictate = HotKey(rawValue: UserDefaults.standard.integer(forKey: "dictateKey")) ?? .none
        let command = HotKey(rawValue: UserDefaults.standard.integer(forKey: "commandKey")) ?? .none
        guard let key = [dictate, command].first(where: { $0 != .none && $0.rawValue == Int(event.keyCode) }),
              key.isDown(in: event) else { return }
        held = key
        onDown(key, key != .rightShift && event.modifierFlags.contains(.shift))
    }
}
