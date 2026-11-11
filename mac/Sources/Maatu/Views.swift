import SwiftUI

private let languages = [("auto", "Auto-detect"), ("en", "English"), ("kn", "Kannada"), ("mixed", "Mixed")]

struct LanguagePicker: View {
    let title: String
    @Binding var selection: String
    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(languages, id: \.0) { Text($0.1).tag($0.0) }
        }
    }
}

// @State is a macro whose plugin ships only with full Xcode. These observable objects do the same job
// and build with the command line tools alone.
private final class FormState: ObservableObject {
    @Published var token = Settings.token
    @Published var modelStatus = ""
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
                Text("Command Mode: select text, hold the key, say the edit. Add Shift to the dictate key for the second language.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Language and cleanup") {
                LanguagePicker(title: "Language", selection: $language)
                LanguagePicker(title: "Second language (with Shift)", selection: $altLanguage)
                Picker("Cleanup", selection: $cleanup) {
                    Text("Full").tag("full"); Text("Light").tag("light"); Text("Off").tag("off")
                }
                Toggle("Save text history on the gateway", isOn: $historyOn)
            }
            Section("Private mode") {
                Toggle("Transcribe on this Mac (no audio leaves it)", isOn: $privateMode)
                Toggle("Clean up with Ollama", isOn: $ollamaCleanup)
                TextField("Ollama model", text: $ollamaModel)
                HStack {
                    Button("Download on-device model") {
                        state.modelStatus = "Downloading (about 630 MB)…"
                        Task {
                            do { try await LocalSpeech.shared.prepare(); state.modelStatus = "Ready" }
                            catch { state.modelStatus = error.localizedDescription }
                        }
                    }
                    Text(state.modelStatus).font(.caption).foregroundStyle(.secondary)
                }
                Text("Also used automatically when the gateway is unreachable. The dictionary, snippets and per-app tone need the gateway.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 480)
    }
}

struct LibraryView: View {
    var body: some View {
        TabView {
            RowsEditor(resource: "dictionary", keys: ("spoken", "written"), labels: ("Heard as", "Write as"))
                .tabItem { Text("Dictionary") }
            RowsEditor(resource: "snippets", keys: ("trigger", "content"), labels: ("Say", "Insert"))
                .tabItem { Text("Snippets") }
            RowsEditor(resource: "app-styles", keys: ("app", "style"), labels: ("App bundle ID", "Style"), options: ["casual", "neutral", "formal", "code"])
                .tabItem { Text("App tone") }
            HistoryView().tabItem { Text("History") }
        }
        .padding()
        .frame(minWidth: 620, minHeight: 420)
    }
}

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
                    }
                }
                .disabled(state.first.isEmpty || state.second.isEmpty)
            }
            if let error = state.error { Text(error).foregroundStyle(.red).font(.caption) }
        }
        .task {
            state.second = options?.first ?? ""
            run { _ in }
        }
    }

    private func escaped(_ id: String) -> String { id.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? id }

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

    /// Runs a change, then reloads the list.
    private func run(_ change: @escaping (Gateway) async throws -> Void) {
        Task {
            do {
                let gateway = try Gateway.current()
                try await change(gateway)
                state.rows = try await gateway.json("GET", resource).map { item in
                    let first = item[keys.0] as? String ?? ""
                    return Row(id: (item["id"] as? Int).map(String.init) ?? first, first: first, second: item[keys.1] as? String ?? "")
                }
                state.error = nil
            } catch {
                state.error = error.localizedDescription
            }
        }
    }
}

private struct HistoryView: View {
    @StateObject private var state = HistoryState()

    var body: some View {
        VStack(alignment: .leading) {
            List(state.items.indices, id: \.self) { index in
                let item = state.items[index]
                VStack(alignment: .leading, spacing: 2) {
                    Text(item["text"] as? String ?? "").textSelection(.enabled)
                    Text([item["created_at"], item["provider"], item["language"], item["device"], item["app"]]
                        .compactMap { $0 as? String }.joined(separator: " · "))
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack {
                Button("Refresh") { load() }
                Button("Delete all", role: .destructive) { load(clear: true) }
                if let error = state.error { Text(error).foregroundStyle(.red).font(.caption) }
            }
        }
        .task { load() }
    }

    private func load(clear: Bool = false) {
        Task {
            do {
                let gateway = try Gateway.current()
                if clear { try await gateway.json("DELETE", "history") }
                state.items = try await gateway.json("GET", "history?limit=200")
                state.error = nil
            } catch {
                state.error = error.localizedDescription
            }
        }
    }
}

private final class HistoryState: ObservableObject {
    @Published var items: [[String: Any]] = []
    @Published var error: String?
}
