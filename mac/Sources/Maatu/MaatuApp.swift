import SwiftUI
import UniformTypeIdentifiers

@main
struct MaatuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var dictation = Dictation.shared
    @ObservedObject private var library = Library.shared
    @AppStorage("language") private var language = "auto"
    @AppStorage("modeId") private var modeId = ""
    @AppStorage("privateMode") private var privateMode = false
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        MenuBarExtra("Maatu", systemImage: icon) {
            Picker("Mode", selection: $modeId) {
                Text("Automatic").tag("")
                ForEach(library.modes, id: \.id) { Text($0.name).tag($0.id) }
            }
            LanguagePicker(title: "Language", selection: $language)
            Toggle("Private mode (on-device)", isOn: $privateMode)
            Divider()
            Button("Start or Stop Dictation") { dictation.toggle() }
            Button("Retry Last Dictation") { dictation.retry() }.disabled(!dictation.canRetry)
            Button("Paste Raw Text of Last Dictation") { dictation.pasteRaw() }.disabled(dictation.lastResult == nil)
            Button("Replace Last Dictation with Raw Text") { dictation.replaceWithRaw() }.disabled(dictation.lastResult == nil)
            Divider()
            Button("Transcribe File…") { transcribeFile() }
            Button("Meetings…") { open("meetings") }
            Button("History, Modes, Dictionary…") { open("library") }
            Button("Settings…") { open("settings") }
            Button("Copy Diagnostics") { Diagnostics.copy() }
            Divider()
            Button("Quit Maatu") { NSApp.terminate(nil) }
        }
        Window("Maatu Settings", id: "settings") { SettingsView() }.windowResizability(.contentSize)
        Window("Maatu Library", id: "library") { LibraryView() }
        Window("Maatu Meetings", id: "meetings") { MeetingsView() }
        Window("Maatu File Transcription", id: "transcript") { FileTranscriptionView() }
    }

    private var icon: String {
        switch dictation.phase {
        case .idle: "mic"
        case .recording: "mic.fill"
        case .working: "ellipsis.circle"
        case .failed: "exclamationmark.triangle"
        }
    }

    private func open(_ id: String) {
        openWindow(id: id)
        // A menu bar app is not active by default, so its windows would open behind everything.
        NSApp.activate(ignoringOtherApps: true)
    }

    private func transcribeFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        NSApp.activate(ignoringOtherApps: true)
        guard panel.runModal() == .OK, let url = panel.url else { return }
        FileTranscription.shared.run(url: url)
        open("transcript")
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
