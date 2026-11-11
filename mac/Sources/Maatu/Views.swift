import AppKit
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers

private let languages = [
    ("auto", "Auto-detect"), ("en", "English"), ("kn", "Kannada"), ("mixed", "Mixed"),
    ("hi", "Hindi"), ("ta", "Tamil"), ("te", "Telugu"), ("ml", "Malayalam"), ("mr", "Marathi"), ("bn", "Bengali"),
    ("es", "Spanish"), ("fr", "French"), ("de", "German"), ("ja", "Japanese"),
]
private let styles = ["casual", "neutral", "formal", "code"]

struct LanguagePicker: View {
    let title: String
    @Binding var selection: String
    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(languages, id: \.0) { Text($0.1).tag($0.0) }
        }
    }
}

/// Modes shared by the menu bar picker and the editors.
@MainActor
final class Library: ObservableObject {
    static let shared = Library()
    @Published private(set) var modes: [(id: String, name: String)] = []

    func loadModes() {
        Task {
            guard let rows = try? await Gateway.current().json("GET", "modes") else { return }
            modes = rows.compactMap { row in (row["id"] as? Int).map { (String($0), row["name"] as? String ?? "") } }
        }
    }
}

// @State is a macro whose plugin ships only with full Xcode. These observable objects do the same job
// and build with the command line tools alone.
private final class FormState: ObservableObject {
    @Published var token = Settings.token
    @Published var modelStatus = ""
    @Published var microphones = Recorder.inputDevices()
    @Published var launchAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginError = ""
}

struct SettingsView: View {
    @AppStorage("endpoint") private var endpoint = ""
    @AppStorage("dictateKey") private var dictateKey = HotKey.rightOption.rawValue
    @AppStorage("commandKey") private var commandKey = HotKey.rightCommand.rawValue
    @AppStorage("language") private var language = "auto"
    @AppStorage("altLanguage") private var altLanguage = "kn"
    @AppStorage("cleanup") private var cleanup = "full"
    @AppStorage("historyOn") private var historyOn = true
    @AppStorage("privateMode") private var privateMode = false
    @AppStorage("ollamaCleanup") private var ollamaCleanup = false
    @AppStorage("ollamaModel") private var ollamaModel = "qwen3.5:4b"
    @AppStorage("localModel") private var localModel = "openai_whisper-large-v3-v20240930_turbo_632MB"
    @AppStorage("micUID") private var micUID = ""
    @AppStorage("sounds") private var sounds = true
    @AppStorage("lowerVolume") private var lowerVolume = false
    @AppStorage("autoSend") private var autoSend = false
    @AppStorage("useContext") private var useContext = true
    @AppStorage("detectSite") private var detectSite = true
    @AppStorage("learnCorrections") private var learnCorrections = true
    @AppStorage("cycleKey") private var cycleKey = HotKey.none.rawValue
    @AppStorage("mouseButton") private var mouseButton = 0
    @AppStorage("typeInsteadOfPaste") private var typeInsteadOfPaste = false
    @StateObject private var state = FormState()

    var body: some View {
        Form {
            Section("Gateway") {
                TextField("Endpoint URL", text: $endpoint, prompt: Text("https://maatu.example.workers.dev"))
                SecureField("Token", text: $state.token).onChange(of: state.token) { Settings.token = state.token }
            }
            Section("Keys") {
                Picker("Hold to dictate", selection: $dictateKey) {
                    ForEach(HotKey.allCases.filter { $0 != .none }) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Hold for Command Mode", selection: $commandKey) {
                    ForEach(HotKey.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Tap to switch mode", selection: $cycleKey) {
                    ForEach(HotKey.allCases) { Text($0.label).tag($0.rawValue) }
                }
                Picker("Mouse button to dictate", selection: $mouseButton) {
                    Text("Off").tag(0); Text("Middle button").tag(2); Text("Side button 1").tag(3); Text("Side button 2").tag(4)
                }
                Text("Hold to talk, or double-tap to go hands-free and press once more to finish. Esc cancels. Add Shift for the second language. Hold Control while releasing to press Return after pasting. Command Mode: select text, hold its key, say the edit.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Language and cleanup") {
                LanguagePicker(title: "Language", selection: $language)
                LanguagePicker(title: "Second language (with Shift)", selection: $altLanguage)
                Picker("Cleanup", selection: $cleanup) {
                    Text("Full").tag("full"); Text("Light").tag("light"); Text("Off").tag("off")
                }
                Toggle("Press Return after every dictation", isOn: $autoSend)
                Toggle("Type the text instead of pasting (for fields that block paste)", isOn: $typeInsteadOfPaste)
                Toggle("Save text history on the gateway", isOn: $historyOn)
            }
            Section("Sound") {
                Picker("Microphone", selection: $micUID) {
                    Text("System default").tag("")
                    ForEach(state.microphones, id: \.uid) { Text($0.name).tag($0.uid) }
                }
                Toggle("Play start and stop sounds", isOn: $sounds)
                Toggle("Lower other audio while recording", isOn: $lowerVolume)
            }
            Section("Context") {
                Toggle("Use the text around the cursor and recent copies to spell names and match tone", isOn: $useContext)
                Toggle("Detect the website in browsers (macOS asks once per browser)", isOn: $detectSite)
                Toggle("Learn spellings from corrections I type after dictating", isOn: $learnCorrections)
                Text("Password fields are never read. Context goes to your gateway with the audio and is not stored.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Private mode") {
                Toggle("Transcribe on this Mac (no audio leaves it)", isOn: $privateMode)
                Picker("On-device model", selection: $localModel) {
                    Text("Large v3 Turbo (630 MB, best)").tag("openai_whisper-large-v3-v20240930_turbo_632MB")
                    Text("Small (multilingual, faster)").tag("openai_whisper-small")
                    Text("Base (fastest)").tag("openai_whisper-base")
                }
                Toggle("Clean up with Ollama", isOn: $ollamaCleanup)
                TextField("Ollama model", text: $ollamaModel)
                HStack {
                    Button("Download on-device model") {
                        state.modelStatus = "Downloading…"
                        Task {
                            do { try await LocalSpeech.shared.prepare(); state.modelStatus = "Ready" }
                            catch { state.modelStatus = error.localizedDescription }
                        }
                    }
                    Text(state.modelStatus).font(.caption).foregroundStyle(.secondary)
                }
                Text("Also used automatically when the gateway is unreachable. Changing the model takes effect after restarting Maatu. The dictionary, snippets, modes and tone need the gateway.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("App") {
                Toggle("Open Maatu at login", isOn: $state.launchAtLogin).onChange(of: state.launchAtLogin) {
                    do {
                        if state.launchAtLogin { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
                        state.loginError = ""
                    } catch {
                        state.loginError = error.localizedDescription
                    }
                }
                if !state.loginError.isEmpty { Text(state.loginError).font(.caption).foregroundStyle(.red) }
            }
        }
        .formStyle(.grouped)
        .frame(width: 520, height: 640)
    }
}

struct LibraryView: View {
    var body: some View {
        TabView {
            HistoryView().tabItem { Text("History") }
            ModesView().tabItem { Text("Modes") }
            RowsEditor(resource: "dictionary", keys: ("spoken", "written"), labels: ("Heard as (empty = just recognize it)", "Write as"), firstOptional: true, importable: true)
                .tabItem { Text("Dictionary") }
            RowsEditor(resource: "snippets", keys: ("trigger", "content"), labels: ("Say", "Insert"))
                .tabItem { Text("Snippets") }
            RowsEditor(resource: "app-styles", keys: ("app", "style"), labels: ("App bundle ID or site", "Style"), options: styles)
                .tabItem { Text("App tone") }
            NotesView().tabItem { Text("Notes") }
            GatewaySettingsView().tabItem { Text("Gateway") }
        }
        .padding()
        .frame(minWidth: 760, minHeight: 480)
    }
}

/// Runs a gateway change and reports failure into `error`.
@MainActor
private func attempt(_ error: Binding<String?>, _ work: @escaping (Gateway) async throws -> Void) {
    Task {
        do {
            try await work(try Gateway.current())
            error.wrappedValue = nil
        } catch let failure {
            error.wrappedValue = failure.localizedDescription
        }
    }
}

// MARK: Two-column tables

private struct Row: Identifiable {
    let id: String
    var first: String
    var second: String
}

private final class RowsState: ObservableObject {
    @Published var rows: [Row] = []
    @Published var first = ""
    @Published var second = ""
    @Published var error: String?
}

/// Editor for the gateway's two-column tables. `options` turns the second column into a fixed choice.
private struct RowsEditor: View {
    let resource: String
    let keys: (String, String)
    let labels: (String, String)
    var options: [String]?
    var firstOptional = false
    var importable = false

    @StateObject private var state = RowsState()

    var body: some View {
        VStack(alignment: .leading) {
            List {
                ForEach($state.rows) { $row in
                    HStack {
                        TextField(labels.0, text: $row.first).disabled(options != nil)
                        if let options {
                            Picker(labels.1, selection: $row.second) { ForEach(options, id: \.self) { Text($0) } }.labelsHidden()
                        } else {
                            TextField(labels.1, text: $row.second)
                        }
                        Button("Save") { run { _ in try await save(row) } }
                        Button("Delete", role: .destructive) { run { try await $0.json("DELETE", "\(resource)/\(escaped(row.id))") } }
                    }
                }
            }
            HStack {
                TextField(labels.0, text: $state.first)
                if let options {
                    Picker(labels.1, selection: $state.second) { ForEach(options, id: \.self) { Text($0) } }.labelsHidden()
                } else {
                    TextField(labels.1, text: $state.second)
                }
                Button("Add") {
                    run { _ in
                        try await save(Row(id: "", first: state.first, second: state.second))
                        state.first = ""
                        if options == nil { state.second = "" }
                    }
                }
                .disabled(state.second.isEmpty || (state.first.isEmpty && !firstOptional))
                if importable { Button("Import CSV…") { importCSV() } }
            }
            if let error = state.error { Text(error).foregroundStyle(.red).font(.caption) }
        }
        .task {
            state.second = options?.first ?? ""
            run { _ in }
        }
    }

    private func escaped(_ id: String) -> String { id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id }

    private func save(_ row: Row) async throws {
        let gateway = try Gateway.current()
        if options != nil {
            // app-styles is keyed by app: PUT upserts.
            try await gateway.json("PUT", "\(resource)/\(escaped(row.first))", body: [keys.1: row.second])
        } else {
            let body = [keys.0: row.first, keys.1: row.second]
            try await gateway.json(row.id.isEmpty ? "POST" : "PUT", row.id.isEmpty ? resource : "\(resource)/\(row.id)", body: body)
        }
    }

    private func importCSV() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        guard panel.runModal() == .OK, let url = panel.url, let csv = try? String(contentsOf: url, encoding: .utf8) else { return }
        run { try await $0.object("POST", "\(resource)/import", body: ["csv": csv]) }
    }

    /// Runs a change, then reloads the list.
    private func run(_ change: @escaping (Gateway) async throws -> Void) {
        attempt($state.error) { gateway in
            try await change(gateway)
            state.rows = try await gateway.json("GET", resource).map { item in
                let first = item[keys.0] as? String ?? ""
                return Row(id: (item["id"] as? Int).map(String.init) ?? first, first: first, second: item[keys.1] as? String ?? "")
            }
        }
    }
}

// MARK: Modes

private final class ModesState: ObservableObject {
    @Published var modes: [[String: Any]] = []
    @Published var selected: Int?
    @Published var name = ""
    @Published var instructions = ""
    @Published var apps = ""
    @Published var language = ""
    @Published var model = ""
    @Published var translate = false
    @Published var examples = ""
    @Published var error: String?

    func edit(_ mode: [String: Any]?) {
        examples = mode?["examples"] as? String ?? ""
        selected = mode?["id"] as? Int
        name = mode?["name"] as? String ?? ""
        instructions = mode?["instructions"] as? String ?? ""
        apps = mode?["apps"] as? String ?? ""
        language = mode?["language"] as? String ?? ""
        model = mode?["model"] as? String ?? ""
        translate = mode?["translate"] as? String == "1"
    }
}

/// A mode is a set of cleanup instructions, optionally tied to apps and sites.
private struct ModesView: View {
    @StateObject private var state = ModesState()

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading) {
                List(state.modes.indices, id: \.self) { index in
                    let mode = state.modes[index]
                    Button(mode["name"] as? String ?? "") { state.edit(mode) }
                        .buttonStyle(.plain)
                        .fontWeight(mode["id"] as? Int == state.selected ? .bold : .regular)
                }
                Button("New mode") { state.edit(nil) }
            }
            .frame(width: 180)
            Form {
                TextField("Name", text: $state.name)
                VStack(alignment: .leading) {
                    Text("Instructions (empty = standard cleanup)")
                    TextEditor(text: $state.instructions).frame(minHeight: 120).font(.body)
                }
                VStack(alignment: .leading) {
                    Text("Sample results (optional, shows the format you want)")
                    TextEditor(text: $state.examples).frame(minHeight: 60).font(.body)
                }
                TextField("Turn on in (bundle IDs and sites, comma-separated)", text: $state.apps, prompt: Text("com.apple.mail, mail.google.com"))
                Picker("Language", selection: $state.language) {
                    Text("Use my current language").tag("")
                    ForEach(languages, id: \.0) { Text($0.1).tag($0.0) }
                }
                TextField("Model (empty = default)", text: $state.model, prompt: Text("@cf/… , groq:… or openai:…"))
                Toggle("Write the result in English", isOn: $state.translate)
                HStack {
                    Button(state.selected == nil ? "Create" : "Save") { save() }.disabled(state.name.isEmpty)
                    if let id = state.selected {
                        Button("Delete", role: .destructive) { run { try await $0.json("DELETE", "modes/\(id)"); state.edit(nil) } }
                    }
                    if let error = state.error { Text(error).foregroundStyle(.red).font(.caption) }
                }
                Text("Pick a mode from the menu bar, or list apps and sites here to switch to it automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .task { run { _ in } }
    }

    private func save() {
        let body = ["name": state.name, "instructions": state.instructions, "apps": state.apps, "language": state.language, "model": state.model, "translate": state.translate ? "1" : "", "examples": state.examples]
        let path = state.selected.map { "modes/\($0)" } ?? "modes"
        let method = state.selected == nil ? "POST" : "PUT"
        run { try await $0.json(method, path, body: body) }
    }

    private func run(_ change: @escaping (Gateway) async throws -> Void) {
        attempt($state.error) { gateway in
            try await change(gateway)
            state.modes = try await gateway.json("GET", "modes")
            Library.shared.loadModes()
        }
    }
}

// MARK: History

private final class HistoryState: ObservableObject {
    @Published var items: [[String: Any]] = []
    @Published var query = ""
    @Published var stats = ""
    @Published var error: String?
}

private struct HistoryView: View {
    @StateObject private var state = HistoryState()
    @ObservedObject private var library = Library.shared

    var body: some View {
        VStack(alignment: .leading) {
            HStack {
                TextField("Search", text: $state.query).onSubmit { load() }
                Button("Search") { load() }
            }
            if !state.stats.isEmpty { Text(state.stats).font(.caption).foregroundStyle(.secondary) }
            List(state.items.indices, id: \.self) { index in
                let item = state.items[index]
                let id = item["id"] as? Int ?? 0
                VStack(alignment: .leading, spacing: 2) {
                    Text(item["text"] as? String ?? "").textSelection(.enabled)
                    HStack {
                        Text([item["created_at"], item["provider"], item["language"], item["mode"], item["app"]]
                            .compactMap { $0 as? String }.joined(separator: " · "))
                            .font(.caption).foregroundStyle(.secondary)
                        Spacer()
                        Button("Copy") {
                            NSPasteboard.general.clearContents()
                            NSPasteboard.general.setString(item["text"] as? String ?? "", forType: .string)
                            Context.ignoreClipboardChange()
                        }
                        Menu("Redo as") {
                            Button("Standard cleanup") { load { try await $0.object("POST", "history/\(id)/reprocess") } }
                            ForEach(library.modes, id: \.id) { mode in
                                Button(mode.name) { load { try await $0.object("POST", "history/\(id)/reprocess", body: ["mode_id": mode.id]) } }
                            }
                        }
                        .fixedSize()
                        Button("Delete", role: .destructive) { load { try await $0.json("DELETE", "history/\(id)") } }
                    }
                    .controlSize(.small)
                }
            }
            HStack {
                Button("Refresh") { load() }
                Button("Delete all", role: .destructive) { load { try await $0.json("DELETE", "history") } }
                if let error = state.error { Text(error).foregroundStyle(.red).font(.caption) }
            }
        }
        .task {
            library.loadModes()
            load()
        }
    }

    private func load(after change: @escaping (Gateway) async throws -> Void = { _ in }) {
        attempt($state.error) { gateway in
            try await change(gateway)
            let query = state.query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            state.items = try await gateway.json("GET", "history?limit=200&q=\(query)")
            let stats = try await gateway.object("GET", "stats")
            func line(_ key: String, _ label: String) -> String {
                let part = stats[key] as? [String: Any] ?? [:]
                let speed = (part["words_per_minute"] as? Int).map { ", \($0) words a minute" } ?? ""
                let saved = (part["minutes_saved"] as? Int).map { ", about \($0) min saved" } ?? ""
                return "\(label): \(part["dictations"] as? Int ?? 0) dictations, \(part["words"] as? Int ?? 0) words\(speed)\(saved)"
            }
            state.stats = line("this_week", "This week") + "   ·   " + line("all_time", "All time")
        }
    }
}

// MARK: Notes

private final class NotesState: ObservableObject {
    @Published var notes: [[String: Any]] = []
    @Published var selected: Int?
    @Published var content = ""
    @Published var error: String?
}

/// A scratchpad: click into the text and dictate like anywhere else.
private struct NotesView: View {
    @StateObject private var state = NotesState()

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading) {
                List(state.notes.indices, id: \.self) { index in
                    let note = state.notes[index]
                    Button((note["content"] as? String ?? "").prefix(40).description) {
                        state.selected = note["id"] as? Int
                        state.content = note["content"] as? String ?? ""
                    }
                    .buttonStyle(.plain)
                }
                Button("New note") {
                    state.selected = nil
                    state.content = ""
                }
            }
            .frame(width: 200)
            VStack(alignment: .leading) {
                TextEditor(text: $state.content).font(.body)
                HStack {
                    Button("Save") {
                        let path = state.selected.map { "notes/\($0)" } ?? "notes"
                        run { try await $0.json(state.selected == nil ? "POST" : "PUT", path, body: ["content": state.content]) }
                    }
                    .disabled(state.content.isEmpty)
                    if let id = state.selected {
                        Button("Delete", role: .destructive) {
                            run {
                                try await $0.json("DELETE", "notes/\(id)")
                                state.selected = nil
                                state.content = ""
                            }
                        }
                    }
                    if let error = state.error { Text(error).foregroundStyle(.red).font(.caption) }
                }
            }
        }
        .task { run { _ in } }
    }

    private func run(_ change: @escaping (Gateway) async throws -> Void) {
        attempt($state.error) { gateway in
            try await change(gateway)
            state.notes = try await gateway.json("GET", "notes").reversed()
        }
    }
}

// App-local preferences that "Save to gateway" carries to another Mac. Never the token or the endpoint.
private let syncedKeys = [
    "dictateKey", "commandKey", "cycleKey", "mouseButton", "language", "altLanguage", "cleanup", "historyOn", "sounds", "lowerVolume",
    "autoSend", "typeInsteadOfPaste", "useContext", "detectSite", "learnCorrections", "ollamaCleanup", "ollamaModel", "localModel", "meetingTemplate",
]

// MARK: Gateway settings

private final class GatewayState: ObservableObject {
    @Published var values: [String: String] = [:]
    @Published var error: String?
    @Published var saved = false
}

/// Settings that live on the gateway and so apply to every device.
private struct GatewaySettingsView: View {
    @StateObject private var state = GatewayState()

    private func binding(_ key: String) -> Binding<String> {
        Binding(get: { state.values[key] ?? "" }, set: { state.values[key] = $0; state.saved = false })
    }

    var body: some View {
        Form {
            Section("Speech providers, tried in order") {
                TextField("English and auto", text: binding("providers_en"), prompt: Text("cloudflare,groq,elevenlabs"))
                TextField("Kannada and mixed", text: binding("providers_kn"), prompt: Text("elevenlabs,cloudflare"))
                Text("cloudflare needs nothing. groq and elevenlabs need their key set as a Worker secret (GROQ_API_KEY, ELEVENLABS_API_KEY) and are skipped without it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Cleanup model") {
                TextField("Model (empty = default)", text: binding("cleanup_model"), prompt: Text("@cf/meta/llama-3.3-70b-instruct-fp8-fast"))
                Text("A Workers AI model id, or anthropic:, openai:, gemini: or groq: followed by a model name, with that provider's key set as a Worker secret (ANTHROPIC_API_KEY, OPENAI_API_KEY, GEMINI_API_KEY, GROQ_API_KEY).")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Tone by kind of app") {
                ForEach(["personal", "work", "email", "other"], id: \.self) { category in
                    Picker(category.capitalized, selection: binding("style_\(category)")) { ForEach(styles, id: \.self) { Text($0) } }
                }
                Text("Messaging apps are personal, Slack and Teams are work, mail apps are email. Editors and terminals always use the code style. The App tone tab overrides this per app or site.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Your writing") {
                TextEditor(text: binding("voice_samples")).frame(minHeight: 70)
                Text("Paste a few messages you wrote. Cleanup matches their phrasing and punctuation, not their content.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("History") {
                TextField("Delete history older than (days, 0 = never)", text: binding("retention_days"))
            }
            Section("This Mac's preferences") {
                HStack {
                    Button("Save to gateway") {
                        let prefs = Dictionary(uniqueKeysWithValues: syncedKeys.compactMap { key in UserDefaults.standard.object(forKey: key).map { (key, "\($0)") } })
                        let json = (try? JSONSerialization.data(withJSONObject: prefs)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
                        attempt($state.error) { _ = try await $0.object("PUT", "settings", body: ["client_prefs": json]); state.saved = true }
                    }
                    Button("Load from gateway") {
                        guard let data = state.values["client_prefs"]?.data(using: .utf8),
                              let prefs = (try? JSONSerialization.jsonObject(with: data)) as? [String: String] else { return }
                        for (key, value) in prefs where syncedKeys.contains(key) {
                            // Stored as text; put back as the type each preference had.
                            if let number = Int(value) { UserDefaults.standard.set(number, forKey: key) } else { UserDefaults.standard.set(value, forKey: key) }
                        }
                        state.saved = true
                    }
                }
                Text("Keys, language, cleanup level and the other choices from Settings, to carry to another Mac. The token is never included.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HStack {
                Button("Save") {
                    attempt($state.error) { gateway in
                        state.values = (try await gateway.object("PUT", "settings", body: state.values)).compactMapValues { $0 as? String }
                        state.saved = true
                    }
                }
                if state.saved { Text("Saved").font(.caption).foregroundStyle(.secondary) }
                if let error = state.error { Text(error).foregroundStyle(.red).font(.caption) }
            }
        }
        .formStyle(.grouped)
        .task {
            attempt($state.error) { state.values = (try await $0.object("GET", "settings")).compactMapValues { $0 as? String } }
        }
    }
}

// MARK: Meetings and files

struct MeetingsView: View {
    @ObservedObject private var meetings = Meetings.shared
    @AppStorage("meetingTemplate") private var customTemplate = ""

    var body: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading) {
                Text("Past meetings").font(.headline)
                List(meetings.past.indices, id: \.self) { index in
                    let meeting = meetings.past[index]
                    let id = meeting["id"] as? Int ?? 0
                    HStack {
                        Button(meeting["title"] as? String ?? "") { Task { await meetings.open(id: id) } }.buttonStyle(.plain)
                        Spacer()
                        Button("Delete", role: .destructive) { Task { await meetings.delete(id: id) } }.controlSize(.small)
                    }
                }
            }
            .frame(width: 240)
            VStack(alignment: .leading) {
                HStack {
                    TextField("Title", text: $meetings.title)
                    Picker("Summary", selection: $meetings.template) {
                        Text("Summary").tag("summary"); Text("Email follow-up").tag("email"); Text("Action items").tag("actions"); Text("My template").tag("custom")
                    }
                    .fixedSize()
                    Button(meetings.recording ? "Stop" : "Record") { meetings.recording ? meetings.stop() : meetings.start() }
                        .keyboardShortcut(.defaultAction)
                }
                Text(meetings.status).font(.caption).foregroundStyle(.secondary)
                if meetings.template == "custom" {
                    TextField("My template: what the summary should contain", text: $customTemplate, axis: .vertical).lineLimit(2...4)
                }
                HSplitView {
                    VStack(alignment: .leading) {
                        Text("Transcript").font(.headline)
                        ScrollView {
                            Text(meetings.lines.joined(separator: "\n\n")).textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        Text("My notes (used as facts in the summary)").font(.headline)
                        TextEditor(text: $meetings.notes).frame(height: 90)
                    }
                    VStack(alignment: .leading) {
                        HStack {
                            Text("Summary").font(.headline)
                            Spacer()
                            Button("Regenerate") { Task { await meetings.summarize() } }.disabled(meetings.recording || meetings.lines.isEmpty)
                            Button("Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(meetings.summary, forType: .string)
                            }
                            .disabled(meetings.summary.isEmpty)
                            Button("Export…") {
                                let panel = NSSavePanel()
                                panel.nameFieldStringValue = "\(meetings.title).md"
                                if panel.runModal() == .OK, let url = panel.url { try? meetings.markdown.write(to: url, atomically: true, encoding: .utf8) }
                            }
                            .disabled(meetings.lines.isEmpty)
                        }
                        TextEditor(text: $meetings.summary)
                    }
                }
                Text("Records your microphone as \"Me\" and the Mac's audio as \"Them\". Only text is kept. Tell the other people you are recording: nothing announces it for you.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .frame(minWidth: 860, minHeight: 520)
        .task { await meetings.loadPast() }
    }
}

struct FileTranscriptionView: View {
    @ObservedObject private var transcription = FileTranscription.shared

    var body: some View {
        VStack(alignment: .leading) {
            Text(transcription.status).font(.caption).foregroundStyle(.secondary)
            TextEditor(text: $transcription.text)
            Button("Copy") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(transcription.text, forType: .string)
            }
            .disabled(transcription.text.isEmpty)
        }
        .padding()
        .frame(minWidth: 560, minHeight: 360)
    }
}
