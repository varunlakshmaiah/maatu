import AppKit
import SwiftUI
import UniformTypeIdentifiers

// App-local preferences that "Save to gateway" carries to another Mac. Never the token or the endpoint.
private let syncedKeys = [
    "dictateKey", "commandKey", "cycleKey", "mouseButton", "language", "altLanguage", "cleanup", "historyOn", "sounds", "lowerVolume",
    "autoSend", "typeInsteadOfPaste", "useContext", "detectSite", "learnCorrections", "ollamaCleanup", "ollamaModel", "localModel", "meetingTemplate",
]

private final class GatewayState: ObservableObject {
    @Published var values: [String: String] = [:]
    @Published var keys: [String: Bool] = [:]
    @Published var savedKeys: [String] = []
    @Published var loaded = false
    @Published var error: String?
    @Published var saved: String?
    @Published var otherModel = false
    var pending: [String: String] = [:]
    var saveTask: Task<Void, Never>?
}

/// A provider the gateway can call, and the Worker secret it needs (nil when it needs none).
private struct Provider {
    let id: String
    let name: String
    let about: String
    let secret: String?
    var models: [String] = []
    /// Where GET /settings reports this provider's key, when it differs from `id`.
    var keyID: String?
    var keyStatus: String { keyID ?? id }
}

private let speechProviders = [
    Provider(id: "cloudflare", name: "Cloudflare Whisper", about: "Free, runs on your Worker", secret: nil),
    Provider(id: "groq", name: "Groq Whisper", about: "The quickest to answer", secret: "GROQ_API_KEY"),
    Provider(id: "elevenlabs", name: "ElevenLabs Scribe", about: "Recommended for Kannada", secret: "ELEVENLABS_API_KEY"),
    Provider(id: "openai", name: "OpenAI-compatible", about: "OpenAI, or any server with the same API", secret: "OPENAI_STT_KEY", keyID: "openai_stt"),
]

/// Every key the app can save, in the order the API keys section lists them.
private let keyRows: [(String, String, LocalizedStringKey, LocalizedStringKey)] = [
    ("ELEVENLABS_API_KEY", "elevenlabs", "ElevenLabs", "Speech"),
    ("GROQ_API_KEY", "groq", "Groq", "Speech and cleanup"),
    ("OPENAI_API_KEY", "openai", "OpenAI", "Cleanup, and OpenAI speech when no speech key is set"),
    ("GEMINI_API_KEY", "gemini", "Gemini", "Cleanup"),
    ("ANTHROPIC_API_KEY", "anthropic", "Claude", "Cleanup"),
    ("OPENAI_STT_KEY", "openai_stt", "OpenAI-compatible speech", "The server set below"),
]

// shortcut: suggested model names are typed in by hand; "Other…" covers anything newer.
private let cleanupHosts = [
    Provider(id: "cloudflare", name: "Cloudflare Workers AI", about: "Free", secret: nil,
             models: ["@cf/meta/llama-3.3-70b-instruct-fp8-fast", "@cf/meta/llama-3.1-8b-instruct-fast"]),
    Provider(id: "anthropic", name: "Claude", about: "", secret: "ANTHROPIC_API_KEY", models: ["claude-haiku-5-5", "claude-sonnet-5-5"]),
    Provider(id: "openai", name: "OpenAI", about: "", secret: "OPENAI_API_KEY", models: ["gpt-4.1-mini", "gpt-4.1"]),
    Provider(id: "gemini", name: "Gemini", about: "", secret: "GEMINI_API_KEY", models: ["gemini-2.5-flash", "gemini-2.5-pro"]),
    Provider(id: "groq", name: "Groq", about: "", secret: "GROQ_API_KEY", models: ["llama-3.3-70b-versatile"]),
]

/// Settings that live on the gateway and so apply to every device. Each change saves itself.
struct GatewayScreen: View {
    @StateObject private var state = GatewayState()

    var body: some View {
        PaperForm {
            GatewayConnection(connected: load)
            if state.loaded {
                remote
            } else if state.error == nil {
                Section { ProgressView().frame(maxWidth: .infinity) }
            } else {
                Section { ErrorLine(text: state.error) } footer: { Note("Connect above to choose providers and models.") }
            }
        }
        .navigationTitle("Gateway")
        .toolbar {
            ToolbarItem {
                if let saved = state.saved { Label(saved, systemImage: "checkmark").labelStyle(.titleAndIcon).foregroundStyle(Ink.secondary) }
            }
        }
        .task { load() }
    }

    private func load() {
        attempt($state.error) { gateway in
            let object = try await gateway.object("GET", "settings")
            state.keys = object["keys"] as? [String: Bool] ?? [:]
            state.savedKeys = object["saved_keys"] as? [String] ?? []
            state.values = object.compactMapValues { $0 as? String }
            state.loaded = true
        }
    }

    @ViewBuilder private var remote: some View {
        SpeechOrder(title: "English and auto-detect", order: list("providers_en"), keys: state.keys) { save("providers_en", $0.joined(separator: ",")) }
        SpeechOrder(title: "Kannada and mixed", order: list("providers_kn"), keys: state.keys) { save("providers_kn", $0.joined(separator: ",")) }
        cleanup
        apiKeys
        Section {
            TextEditor(text: Binding(get: { state.values["voice_samples"] ?? "" }, set: { save("voice_samples", $0) }))
                .frame(minHeight: 80)
                .scrollContentBackground(.hidden)
                .scrollIndicators(.never)
        } header: {
            Text("How you write")
        } footer: {
            Note("Paste a few messages you wrote. Cleanup copies their phrasing and punctuation habits, never their content.")
        }
        anotherMac
        if let error = state.error { Section { ErrorLine(text: error) } }
    }

    // MARK: Cleanup

    /// The stored value is "" (the built-in default), a Workers AI id, or "host:model".
    private var model: (host: String, name: String) {
        let value = state.values["cleanup_model"] ?? ""
        if value.isEmpty { return ("cloudflare", cleanupHosts[0].models[0]) }
        if value.hasPrefix("@cf/") { return ("cloudflare", value) }
        let parts = value.split(separator: ":", maxSplits: 1).map(String.init)
        return parts.count == 2 ? (parts[0], parts[1]) : ("cloudflare", value)
    }

    private func setModel(host: String, name: String) {
        let value = host == "cloudflare" ? (name == cleanupHosts[0].models[0] ? "" : name) : "\(host):\(name)"
        save("cleanup_model", value, now: true)
    }

    private var cleanup: some View {
        let current = model
        let host = cleanupHosts.first { $0.id == current.host } ?? cleanupHosts[0]
        let names = host.models.contains(current.name) ? host.models : host.models + [current.name]
        return Section {
            Picker("Provider", selection: Binding(get: { host.id }, set: { id in
                state.otherModel = false
                if let next = cleanupHosts.first(where: { $0.id == id }) { setModel(host: next.id, name: next.models[0]) }
            })) {
                ForEach(cleanupHosts, id: \.id) { option in
                    Text(option.secret == nil ? "\(option.name) · \(option.about)" : option.name).tag(option.id)
                }
            }
            Picker("Model", selection: Binding(get: { state.otherModel ? "" : current.name }, set: { name in
                state.otherModel = name.isEmpty
                if !name.isEmpty { setModel(host: host.id, name: name) }
            })) {
                ForEach(names, id: \.self) { Text($0).tag($0) }
                Divider()
                Text("Other…").tag("")
            }
            if state.otherModel {
                ModelField(host: host.id) { setModel(host: host.id, name: $0); state.otherModel = false }
            }
            if host.secret != nil, !state.keys.isEmpty, state.keys[host.id] != true {
                KeyNeeded(consequence: "Until it is set, cleanup falls back to the words as spoken.")
            }
        } header: {
            Text("Cleanup")
        } footer: {
            Note("Turns what you said into finished text: punctuation, fillers removed, your tone. A mode can pick its own model.")
        }
    }

    // MARK: API keys

    private var apiKeys: some View {
        Section {
            ForEach(keyRows, id: \.0) { name, status, title, use in
                KeyRow(name: name, title: title, use: use, set: state.keys[status] == true, savedHere: state.savedKeys.contains(name)) {
                    save(name, $0, now: true)
                }
            }
            TextField("Speech server", text: Binding(get: { state.values["OPENAI_STT_URL"] ?? "" }, set: { save("OPENAI_STT_URL", $0) }),
                      prompt: Text("https://api.openai.com/v1/audio/transcriptions"))
            TextField("Speech model", text: Binding(get: { state.values["OPENAI_STT_MODEL"] ?? "" }, set: { save("OPENAI_STT_MODEL", $0) }),
                      prompt: Text("whisper-1"))
        } header: {
            Text("API keys")
        } footer: {
            Note("Keys are saved on your gateway and used by every device; the app never shows them again. The speech server and model are for the OpenAI-compatible provider; leave them empty for OpenAI's own. A key saved here replaces one set with wrangler.")
        }
    }

    // MARK: Another Mac

    private var anotherMac: some View {
        Section {
            HStack {
                Button("Save this Mac's preferences") {
                    let prefs = Dictionary(uniqueKeysWithValues: syncedKeys.compactMap { key in UserDefaults.standard.object(forKey: key).map { (key, "\($0)") } })
                    let json = (try? JSONSerialization.data(withJSONObject: prefs)).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
                    save("client_prefs", json, now: true)
                }
                Button("Load them here") {
                    guard let data = state.values["client_prefs"]?.data(using: .utf8),
                          let prefs = (try? JSONSerialization.jsonObject(with: data)) as? [String: String] else { return }
                    for (key, value) in prefs where syncedKeys.contains(key) {
                        // Stored as text; put back as the type each preference had.
                        if let number = Int(value) { UserDefaults.standard.set(number, forKey: key) } else { UserDefaults.standard.set(value, forKey: key) }
                    }
                    state.saved = "Preferences loaded"
                }
                .disabled(state.values["client_prefs"]?.isEmpty ?? true)
            }
        } header: {
            Text("Another Mac")
        } footer: {
            Note("Shortcut keys, languages, cleanup and the other choices in Settings. The token and API keys are never included.")
        }
    }

    // MARK: Saving

    private func list(_ key: String) -> [String] {
        (state.values[key] ?? "").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
    }

    /// Choices save at once; typing waits until it pauses.
    private func save(_ key: String, _ value: String, now: Bool = false) {
        state.values[key] = value
        state.pending[key] = value
        state.saved = nil
        state.saveTask?.cancel()
        state.saveTask = Task { @MainActor in
            if !now { try? await Task.sleep(for: .milliseconds(700)) }
            guard !Task.isCancelled else { return }
            let changes = state.pending
            state.pending = [:]
            attempt($state.error) { gateway in
                let object = try await gateway.object("PUT", "settings", body: changes)
                state.keys = object["keys"] as? [String: Bool] ?? state.keys
                state.savedKeys = object["saved_keys"] as? [String] ?? state.savedKeys
                state.saved = "Saved for every device"
            }
        }
    }
}

/// One language's speech providers: the ones in use, numbered in the order they are tried, then the rest.
private struct SpeechOrder: View {
    let title: LocalizedStringKey
    let order: [String]
    let keys: [String: Bool]
    let change: ([String]) -> Void

    var body: some View {
        Section {
            ForEach(order + speechProviders.map(\.id).filter { !order.contains($0) }, id: \.self) { id in
                if let provider = speechProviders.first(where: { $0.id == id }) { row(provider) }
            }
        } header: {
            Text(title)
        } footer: {
            Note("Tried from the top. When one fails or has no key, the next takes over.")
        }
    }

    private func row(_ provider: Provider) -> some View {
        let position = order.firstIndex(of: provider.id)
        // An older gateway sends no key list: say nothing rather than guess.
        let ready = provider.secret == nil || keys.isEmpty || keys[provider.keyStatus] == true
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                Text(position.map { "\($0 + 1)" } ?? "")
                    .font(.callout.weight(.semibold).monospacedDigit())
                    .foregroundStyle(position == nil ? Ink.secondary : Ink.paper)
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(position == nil ? Color.clear : Ink.tint))
                    .overlay(Circle().strokeBorder(position == nil ? Ink.rule : Color.clear, lineWidth: 1.5))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(provider.name).foregroundStyle(position == nil ? Ink.secondary : Ink.text)
                    Text(provider.about).font(.caption).foregroundStyle(Ink.secondary)
                }
                Spacer()
                if let position, order.count > 1 {
                    ControlGroup {
                        Button { move(position, by: -1) } label: { Image(systemName: "chevron.up") }
                            .disabled(position == 0).help("Try earlier")
                        Button { move(position, by: 1) } label: { Image(systemName: "chevron.down") }
                            .disabled(position == order.count - 1).help("Try later")
                    }
                    .controlSize(.small)
                    .fixedSize()
                }
                Toggle("Use \(provider.name)", isOn: Binding(get: { position != nil }, set: { on in
                    change(on ? order + [provider.id] : order.filter { $0 != provider.id })
                }))
                .toggleStyle(.switch)
                .controlSize(.small)
                .labelsHidden()
                // At least one provider must stay on, or nothing could hear you.
                .disabled(position != nil && order.count == 1)
            }
            if !ready, position != nil {
                KeyNeeded(consequence: "Skipped until it is set.").padding(.leading, 34)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(position.map { "\(provider.name), tried \($0 + 1)\($0 == 0 ? "st" : $0 == 1 ? "nd" : "rd")" } ?? "\(provider.name), not used")
    }

    private func move(_ index: Int, by offset: Int) {
        var next = order
        next.swapAt(index, index + offset)
        change(next)
    }
}

/// A provider that is on but has no key yet.
private struct KeyNeeded: View {
    let consequence: String

    var body: some View {
        Label("Needs a key: add it under API keys. \(consequence)", systemImage: "key")
            .font(.caption)
            .foregroundStyle(Ink.secondary)
    }
}

/// One provider key: whether it is set, a field to paste a new one, and Remove for a key saved from the app.
private struct KeyRow: View {
    let name: String
    let title: LocalizedStringKey
    let use: LocalizedStringKey
    let set: Bool
    let savedHere: Bool
    let save: (String) -> Void
    @StateObject private var text = TextState()

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(Ink.text)
                    Text(use).font(.caption).foregroundStyle(Ink.secondary)
                }
                Spacer()
                Label(set ? (savedHere ? "Set" : "Set on the Worker") : "Not set", systemImage: set ? "checkmark.circle.fill" : "circle")
                    .font(.callout)
                    .foregroundStyle(set ? Ink.tint : Ink.secondary)
            }
            HStack {
                SecureField(title, text: $text.value, prompt: Text(set ? "Paste a new key to replace it" : "Paste key"))
                    .labelsHidden()
                    .onSubmit(commit)
                Button("Save", action: commit).disabled(text.value.trimmingCharacters(in: .whitespaces).isEmpty)
                if savedHere { Button("Remove", role: .destructive) { save("") }.help("Remove the key saved from this app") }
            }
            .controlSize(.small)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("\(title) key, \(set ? "set" : "not set")")
    }

    private func commit() {
        let key = text.value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !key.isEmpty else { return }
        save(key)
        text.value = ""
    }
}

/// A model name the suggestions don't list, saved when Return is pressed.
private struct ModelField: View {
    let host: String
    let commit: (String) -> Void
    @StateObject private var text = TextState()

    var body: some View {
        TextField("Model name", text: $text.value, prompt: Text(host == "cloudflare" ? "@cf/…" : "model id"))
            .onSubmit { if !text.value.trimmingCharacters(in: .whitespaces).isEmpty { commit(text.value.trimmingCharacters(in: .whitespaces)) } }
    }
}

private final class TextState: ObservableObject {
    @Published var value = ""
}
