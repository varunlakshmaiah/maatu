import AppKit

/// Modifier keys that can be held to record. Raw value is the virtual key code.
enum HotKey: Int, CaseIterable, Identifiable {
    case none = -1, rightOption = 61, rightCommand = 54, rightControl = 62, rightShift = 60, fn = 63

    var id: Int { rawValue }
    var label: String {
        switch self {
        case .none: "Off"
        case .rightOption: "Right Option"
        case .rightCommand: "Right Command"
        case .rightControl: "Right Control"
        case .rightShift: "Right Shift"
        case .fn: "Fn (Globe)"
        }
    }

    private var flag: NSEvent.ModifierFlags {
        switch self {
        case .rightOption: .option
        case .rightCommand: .command
        case .rightControl: .control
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
    var onUp: () -> Void = {}

    func start() {
        // Global for other apps, local for our own windows.
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }) { monitors.append(monitor) }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged, handler: { [weak self] event in
            self?.handle(event)
            return event
        }) { monitors.append(monitor) }
    }

    private func handle(_ event: NSEvent) {
        if let key = held {
            if Int(event.keyCode) == key.rawValue, !key.isDown(in: event) {
                held = nil
                onUp()
            }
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
