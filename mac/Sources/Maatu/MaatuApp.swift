import SwiftUI

@main
struct MaatuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var dictation = Dictation.shared

    var body: some Scene {
        MenuBarExtra {
            OpenerView { open in MenuPanel(open: open) }
        } label: {
            OpenerView { open in StatusIcon(phase: dictation.phase, held: dictation.held != nil, open: open) }
        }
        .menuBarExtraStyle(.window)
        Window("Maatu Settings", id: "settings") { SettingsView() }
            .windowResizability(.contentSize)
        Window("Maatu", id: "library") { LibraryView() }
            .defaultSize(width: 980, height: 640)
        Window("Welcome to Maatu", id: "welcome") { OpenerView { _ in WelcomeView { NSApp.keyWindow?.close() } } }
            .windowResizability(.contentSize)
            .windowStyle(.hiddenTitleBar)
    }
}

/// Hands its content a way to open a window and bring Maatu forward: a menu bar app is not active by default,
/// so its windows would otherwise open behind everything.
struct OpenerView<Content: View>: View {
    @Environment(\.openWindow) private var openWindow
    @ViewBuilder let content: (@escaping (String) -> Void) -> Content

    var body: some View {
        content { id in
            openWindow(id: id)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}

/// The menu bar icon. A held delivery keeps its warning until it is retried or discarded.
private struct StatusIcon: View {
    let phase: Dictation.Phase
    let held: Bool
    let open: (String) -> Void

    var body: some View {
        Image(systemName: symbol)
            .accessibilityLabel(label)
            .task {
                // First run: show the setup window once, before the user has to find the menu bar icon.
                Readiness.shared.refresh()
                if Readiness.shared.missing != nil, !CommandLine.arguments.contains("--snapshot") { open("welcome") }
            }
    }

    private var symbol: String {
        switch phase {
        case .recording: "mic.fill"
        case .working: "ellipsis.bubble"
        case .delivered: "checkmark.bubble"
        case .failed: "exclamationmark.bubble"
        case .idle: held ? "exclamationmark.bubble" : "mic"
        }
    }

    private var label: String {
        switch phase {
        case .recording: "Maatu, listening"
        case .working: "Maatu, writing"
        case .delivered: "Maatu, sent"
        case .failed: "Maatu, not sent"
        case .idle: held ? "Maatu, a dictation is waiting to be retried" : "Maatu"
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Registered by hand: with the SwiftUI app lifecycle, URL opens do not reliably reach the delegate.
        NSAppleEventManager.shared().setEventHandler(self, andSelector: #selector(handleURL(_:reply:)), forEventClass: AEEventClass(kInternetEventClass), andEventID: AEEventID(kAEGetURL))
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        if CommandLine.arguments.contains("--self-test") { exit(Diagnostics.selfTest() ? 0 : 1) }
        Settings.register()
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), index + 1 < CommandLine.arguments.count {
            Library.shared.loadModes()
            Task { @MainActor in await Snapshots.run(into: CommandLine.arguments[index + 1]); exit(0) }
            return
        }
        Dictation.shared.start()
        Library.shared.loadModes()
    }

    /// Deep links: maatu://record (toggle), maatu://stop, maatu://mode?name=Mail (empty name = automatic).
    @objc private func handleURL(_ event: NSAppleEventDescriptor, reply: NSAppleEventDescriptor) {
        guard let text = event.paramDescriptor(forKeyword: keyDirectObject)?.stringValue, let url = URL(string: text), url.scheme == "maatu" else { return }
        Task { @MainActor in
            switch url.host {
            case "record": Dictation.shared.toggle()
            case "stop": Dictation.shared.stopIfRecording()
            case "mode":
                let name = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "name" }?.value ?? ""
                // Asked fresh, so a link works even before the menu has loaded the modes.
                let rows = name.isEmpty ? [] : ((try? await Gateway.current().json("GET", "modes")) ?? [])
                let match = rows.first { ($0["name"] as? String)?.caseInsensitiveCompare(name) == .orderedSame }
                UserDefaults.standard.set((match?["id"] as? Int).map(String.init) ?? "", forKey: "modeId")
            default: break
            }
        }
    }
}
