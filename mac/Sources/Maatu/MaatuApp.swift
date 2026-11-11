import SwiftUI

@main
struct MaatuApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var dictation = Dictation.shared
    @AppStorage("language") private var language = "auto"
    @AppStorage("privateMode") private var privateMode = false
    @Environment(\.openWindow) private var openWindow

    var body: some Scene {
        MenuBarExtra("Maatu", systemImage: dictation.phase == .idle ? "mic" : "mic.fill") {
            LanguagePicker(title: "Language", selection: $language)
            Toggle("Private mode (on-device)", isOn: $privateMode)
            Divider()
            Button("Dictionary, Snippets, History…") { open("library") }
            Button("Settings…") { open("settings") }
            Divider()
            Button("Quit Maatu") { NSApp.terminate(nil) }
        }
        Window("Maatu Settings", id: "settings") { SettingsView() }.windowResizability(.contentSize)
        Window("Maatu Library", id: "library") { LibraryView() }
    }

    private func open(_ id: String) {
        openWindow(id: id)
        // A menu bar app is not active by default, so its windows would open behind everything.
        NSApp.activate(ignoringOtherApps: true)
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Settings.register()
        Dictation.shared.start()
    }
}
