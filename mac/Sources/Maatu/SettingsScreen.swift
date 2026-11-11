import AppKit
import ServiceManagement
import SwiftUI

// View-local state lives in objects: SwiftUI's state macro needs Xcode's plugins, which this build does not have.
private final class SettingsState: ObservableObject {
    @Published var token = Settings.token
    @Published var connection: String?
    @Published var connectionOK = false
    @Published var testing = false
    @Published var modelStatus = ""
    @Published var microphones = Recorder.inputDevices()
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginError: String?
}

/// Tests the gateway: reachable, and the token accepted.
@MainActor
private func testConnection(_ state: SettingsState) {
    state.testing = true
    state.connection = nil
    Task {
        defer { state.testing = false }
        do {
            let stats = try await Gateway.current().object("GET", "stats")
            let words = (stats["all_time"] as? [String: Any])?["words"] as? Int ?? 0
            state.connectionOK = true
            state.connection = "Connected. \(words.formatted()) words dictated so far."
        } catch {
            state.connectionOK = false
            state.connection = error.localizedDescription
        }
    }
}

/// Settings, in the toolbar-tab layout every Mac preferences window uses.
private final class SettingsTab: ObservableObject {
    @Published var tab = "General"
}

/// Settings, one section at a time. A segmented control rather than TabView: TabView's strip ignores the paper
/// ground and drew blank in dark appearance.
struct SettingsView: View {
    @StateObject private var selection = SettingsTab()
    private let tabs = ["General", "Dictation", "Language", "Sound", "Privacy", "On this Mac"]

    var body: some View {
        VStack(spacing: 0) {
            Picker("Section", selection: $selection.tab) {
                ForEach(tabs, id: \.self) { Text($0).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .padding(.horizontal, 20)
            .padding(.top, 14)
            .padding(.bottom, 4)
            switch selection.tab {
            case "Dictation": DictationTab()
            case "Language": LanguageTab()
            case "Sound": SoundTab()
            case "Privacy": PrivacyTab()
            case "On this Mac": OnDeviceTab()
            default: GeneralTab()
            }
        }
        .frame(width: 580, height: 560)
        .paper()
    }
}

private struct GeneralTab: View {
    @AppStorage("endpoint") private var endpoint = ""
    @AppStorage("historyOn") private var historyOn = true
    @StateObject private var state = SettingsState()

    var body: some View {
        PaperForm {
            Section {
                TextField("Gateway address", text: $endpoint, prompt: Text("https://maatu.example.workers.dev"))
                SecureField("Token", text: $state.token)
                    .onChange(of: state.token) { Settings.token = state.token; Readiness.shared.refresh() }
                HStack {
                    Button(state.testing ? "Testing…" : "Test connection") { testConnection(state) }.disabled(state.testing)
                    if let connection = state.connection {
                        Label(connection, systemImage: state.connectionOK ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                            .font(.callout)
                            .foregroundStyle(state.connectionOK ? Ink.tint : Ink.held)
                            .lineLimit(2)
                    }
                }
            } header: {
                Text("Gateway")
            } footer: {
                Note("Your own Cloudflare Worker. The token is kept in the Keychain on this Mac.")
            }
            Section {
                Toggle("Keep a text history of dictations", isOn: $historyOn)
                Toggle("Open Maatu at login", isOn: $state.launchAtLogin).onChange(of: state.launchAtLogin) {
                    do {
                        if state.launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        state.loginError = nil
                    } catch {
                        state.loginError = error.localizedDescription
                    }
                }
                ErrorLine(text: state.loginError)
            } footer: {
                Note("History holds text only, on your gateway. Audio is never kept anywhere.")
            }
            Section {
                HStack {
                    Text("Maatu \(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")")
                    Spacer()
                    Button("Copy diagnostics") { Diagnostics.copy() }
                }
            } footer: {
                Note("Diagnostics lists permissions, settings and recent errors. It never includes the token or anything you dictated.")
            }
        }
    }
}

private struct DictationTab: View {
    @AppStorage("dictateKey") private var dictateKey = HotKey.rightOption.rawValue
    @AppStorage("commandKey") private var commandKey = HotKey.rightCommand.rawValue
    @AppStorage("cycleKey") private var cycleKey = HotKey.none.rawValue
    @AppStorage("mouseButton") private var mouseButton = 0
    @AppStorage("autoSend") private var autoSend = false
    @AppStorage("typeInsteadOfPaste") private var typeInsteadOfPaste = false

    var body: some View {
        PaperForm {
            Section("Keys") {
                Picker("Dictate", selection: $dictateKey) {
                    ForEach(HotKey.allCases.filter { $0 != .none }) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Edit selected text", selection: $commandKey) {
                    ForEach(HotKey.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Switch mode", selection: $cycleKey) {
                    ForEach(HotKey.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Mouse button", selection: $mouseButton) {
                    Text("Off").tag(0); Text("Middle button").tag(2); Text("Side button 1").tag(3); Text("Side button 2").tag(4)
                }
            }
            Section("Gestures") {
                GestureRow(keys: "Hold", meaning: "Talk while held, release to send")
                GestureRow(keys: "Double-tap", meaning: "Hands-free: talk, then press once more to send")
                GestureRow(keys: "esc", meaning: "Cancel without sending")
                GestureRow(keys: "+ ⇧", meaning: "Use your second language this time")
                GestureRow(keys: "⌃ on release", meaning: "Press Return after the text lands")
            }
            Section {
                Toggle("Press Return after every dictation", isOn: $autoSend)
                Toggle("Type the text instead of pasting it", isOn: $typeInsteadOfPaste)
            } header: {
                Text("Delivery")
            } footer: {
                Note("Typing is slower, but works in fields that refuse a paste. Pasting puts your clipboard back afterwards.")
            }
        }
    }
}

/// One row of the gestures legend: the keys on the left, what they do on the right.
private struct GestureRow: View {
    let keys: String
    let meaning: String

    var body: some View {
        HStack {
            Text(keys)
                .font(.callout.weight(.semibold).monospacedDigit())
                .foregroundStyle(Ink.text)
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .background(Ink.paper, in: RoundedRectangle(cornerRadius: 5))
                .overlay(RoundedRectangle(cornerRadius: 5).strokeBorder(Ink.rule))
            Spacer()
            Text(meaning).foregroundStyle(Ink.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct LanguageTab: View {
    @AppStorage("language") private var language = "auto"
    @AppStorage("altLanguage") private var altLanguage = "kn"
    @AppStorage("cleanup") private var cleanup = "full"

    var body: some View {
        PaperForm {
            Section {
                LanguagePicker(title: "I usually speak", selection: $language)
                LanguagePicker(title: "Second language, with ⇧", selection: $altLanguage)
            } header: {
                Text("Languages")
            } footer: {
                Note("Mixed keeps Kannada words in Kannada script and English words in English. Nothing is translated unless a mode asks for it.")
            }
            Section {
                Picker("Cleanup", selection: $cleanup) {
                    Text("Full").tag("full")
                    Text("Light").tag("light")
                    Text("Off").tag("off")
                }
                .pickerStyle(.segmented)
                Note(cleanupNote)
            } header: {
                Text("Cleanup")
            }
        }
    }

    private var cleanupNote: String {
        switch cleanup {
        case "light": "Punctuation and capitals only. Every word you said stays."
        case "off": "Exactly what was heard, as fast as possible."
        default: "Removes um and uh, keeps only your correction when you change your mind, and fixes punctuation. Short phrases skip it for speed."
        }
    }
}

/// Live microphone level for the Sound tab, so the chosen microphone can be checked without dictating.
@MainActor
private final class MicTest: ObservableObject {
    @Published var running = false
    @Published var level: Float = 0
    @Published var error: String?
    private let recorder = Recorder()
    private var task: Task<Void, Never>?

    func toggle() {
        if running { return stop() }
        do {
            try recorder.start()
            running = true
            error = nil
            task = Task {
                while !Task.isCancelled {
                    level = recorder.level
                    try? await Task.sleep(for: .milliseconds(80))
                }
            }
        } catch {
            self.error = error.localizedDescription
        }
    }

    func stop() {
        guard running else { return }
        task?.cancel()
        _ = recorder.stop()
        running = false
        level = 0
    }
}

private struct SoundTab: View {
    @AppStorage("micUID") private var micUID = ""
    @AppStorage("sounds") private var sounds = true
    @AppStorage("lowerVolume") private var lowerVolume = false
    @StateObject private var state = SettingsState()
    @StateObject private var test = MicTest()

    var body: some View {
        PaperForm {
            Section("Microphone") {
                Picker("Microphone", selection: $micUID) {
                    Text("System default").tag("")
                    ForEach(state.microphones, id: \.uid) { Text($0.name).tag($0.uid) }
                }
                .onChange(of: micUID) { if test.running { test.stop(); test.toggle() } }
                HStack(spacing: 12) {
                    Button(test.running ? "Stop" : "Test microphone") { test.toggle() }
                    // The level bar is the only thing on these screens drawn in the live red, and only while the microphone is on.
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            Capsule().fill(Ink.rule.opacity(0.6))
                            Capsule().fill(test.running ? Ink.live : Ink.rule)
                                .frame(width: max(6, geometry.size.width * CGFloat(test.level)))
                                .animation(.easeOut(duration: 0.08), value: test.level)
                        }
                    }
                    .frame(height: 6)
                    .accessibilityLabel("Microphone level")
                    .accessibilityValue("\(Int(test.level * 100)) percent")
                }
                ErrorLine(text: test.error)
            }
            Section("While you speak") {
                Toggle("Play a sound when listening starts and stops", isOn: $sounds)
                Toggle("Lower other audio", isOn: $lowerVolume)
            }
        }
        .onDisappear { test.stop() }
    }
}

private struct PrivacyTab: View {
    @AppStorage("useContext") private var useContext = true
    @AppStorage("detectSite") private var detectSite = true
    @AppStorage("learnCorrections") private var learnCorrections = true
    @AppStorage("historyOn") private var historyOn = true
    @AppStorage("privateMode") private var privateMode = false

    var body: some View {
        PaperForm {
            Section("Where your words go") {
                Route(step: "Microphone", detail: "Recorded into memory on this Mac. Never written to disk.")
                Route(step: privateMode ? "This Mac" : "Your gateway", detail: privateMode
                      ? "Private mode is on: speech becomes text here and nothing is sent."
                      : "Your Cloudflare Worker sends the audio to the speech model and keeps none of it.")
                Route(step: "The app you were typing in", detail: "Receives the finished text.")
                Route(step: "History", detail: historyOn ? "Keeps the text on your gateway. Delete it any time in the Library." : "Off. Nothing is kept.", last: true)
            }
            Section {
                Toggle("Use the text around the cursor to spell names and continue your sentence", isOn: $useContext)
                Toggle("Notice which website is open in your browser", isOn: $detectSite)
                Toggle("Learn spellings from corrections you type afterwards", isOn: $learnCorrections)
            } header: {
                Text("Context")
            } footer: {
                Note("Password fields are never read. Context travels with the audio for that one dictation and is not stored. Websites only pick a mode or tone; macOS asks once per browser.")
            }
        }
    }
}

/// One stop on the route a dictation takes, drawn as a line of stops like a postal route.
private struct Route: View {
    let step: String
    let detail: String
    var last = false

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Circle().strokeBorder(Ink.tint, lineWidth: 2).frame(width: 11, height: 11).padding(.top, 3)
                if !last { Rectangle().fill(Ink.rule).frame(width: 2).frame(maxHeight: .infinity) }
            }
            .frame(width: 11)
            VStack(alignment: .leading, spacing: 2) {
                Text(step).font(.body.weight(.semibold)).foregroundStyle(Ink.text)
                Text(detail).font(.callout).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.bottom, last ? 0 : 6)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct OnDeviceTab: View {
    @AppStorage("privateMode") private var privateMode = false
    @AppStorage("ollamaCleanup") private var ollamaCleanup = false
    @AppStorage("ollamaModel") private var ollamaModel = "qwen3.5:4b"
    @AppStorage("localModel") private var localModel = "openai_whisper-large-v3-v20240930_turbo_632MB"
    @StateObject private var state = SettingsState()

    var body: some View {
        PaperForm {
            Section {
                Toggle("Private mode", isOn: $privateMode)
                Picker("Speech model", selection: $localModel) {
                    Text("Large v3 Turbo · 630 MB · most accurate").tag("openai_whisper-large-v3-v20240930_turbo_632MB")
                    Text("Small · faster").tag("openai_whisper-small")
                    Text("Base · fastest").tag("openai_whisper-base")
                }
                HStack {
                    Button("Download model") {
                        state.modelStatus = "Downloading…"
                        Task {
                            do { try await LocalSpeech.shared.prepare(); state.modelStatus = "Ready to use offline" }
                            catch { state.modelStatus = error.localizedDescription }
                        }
                    }
                    Text(state.modelStatus).font(.callout).foregroundStyle(Ink.secondary)
                }
            } header: {
                Text("Speech on this Mac")
            } footer: {
                Note("Used whenever private mode is on, and automatically when the gateway cannot be reached. A new model takes effect after Maatu restarts.")
            }
            Section {
                Toggle("Clean up with Ollama", isOn: $ollamaCleanup)
                TextField("Ollama model", text: $ollamaModel)
            } header: {
                Text("Cleanup on this Mac")
            } footer: {
                Note("Needs Ollama running locally. Without it, private mode pastes exactly what was heard. Your dictionary, snippets, modes and tone live on the gateway and are not used offline.")
            }
        }
    }
}
