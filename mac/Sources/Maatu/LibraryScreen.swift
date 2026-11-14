import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The one Maatu window: what you have said, how Maatu writes, and every setting, in one sidebar.
struct LibraryView: View {
    @ObservedObject private var library = Library.shared

    var body: some View {
        NavigationSplitView {
            List(selection: $library.section) {
                Section("Your words") {
                    ForEach([Library.Section.history, .notes, .meetings, .files]) { row($0) }
                }
                Section("How Maatu writes") {
                    ForEach([Library.Section.modes, .dictionary, .snippets, .tone]) { row($0) }
                }
                Section("Settings") {
                    ForEach([Library.Section.general, .dictation, .language, .sound, .privacy, .onDevice, .gateway]) { row($0) }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .scrollContentBackground(.hidden)
            .background(Ink.rail)
        } detail: {
            Group {
                switch library.section ?? .history {
                case .history: HistoryScreen()
                case .notes: NotesScreen()
                case .meetings: MeetingsScreen()
                case .files: FilesScreen()
                case .modes: ModesScreen()
                case .dictionary:
                    PairsScreen(resource: "dictionary", keys: ("spoken", "written"), headers: ("Heard as", "Write as"),
                                firstOptional: true, importable: true,
                                empty: ("character.book.closed", "Teach Maatu your words",
                                        "Add a name or term it gets wrong. Leave “Heard as” empty to just help it recognise the word, or fill it to fix a mishearing every time."),
                                footnote: "Words also learned from corrections you type appear here with no “heard as”.")
                case .snippets:
                    PairsScreen(resource: "snippets", keys: ("trigger", "content"), headers: ("Say", "Insert"),
                                empty: ("text.insert", "Say a phrase, insert a block",
                                        "Your address, a sign-off, a link. Say only the phrase to insert the text as saved, or use it inside a sentence."),
                                footnote: "Pick phrases you would not say by accident: every time one is spoken, it is replaced.")
                case .tone: ToneScreen()
                case .gateway: GatewayScreen()
                case .general, .dictation, .language, .sound, .privacy, .onDevice: SettingsPage(section: library.section ?? .general)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .paper()
        }
        .frame(minWidth: 820, minHeight: 540)
        .tint(Ink.tint)
    }

    private func row(_ section: Library.Section) -> some View {
        Label(section.title, systemImage: section.symbol).tag(section)
    }
}

// MARK: History

private final class HistoryState: ObservableObject {
    @Published var items: [[String: Any]] = []
    @Published var query = ""
    @Published var stats: [String: Any] = [:]
    @Published var loaded = false
    @Published var error: String?
}

private struct HistoryScreen: View {
    @StateObject private var state = HistoryState()
    @ObservedObject private var library = Library.shared

    var body: some View {
        VStack(spacing: 0) {
            if !state.stats.isEmpty {
                StatsLine(stats: state.stats).padding(.horizontal, 20).padding(.vertical, 10)
                Divider().overlay(Ink.rule)
            }
            if let error = state.error, state.items.isEmpty {
                // With nothing to show, the reason is the screen: "nothing dictated yet" would be a guess.
                EmptyState(symbol: "exclamationmark.triangle", title: "History could not be read", message: LocalizedStringKey(error),
                           action: ("Gateway settings", { library.section = .gateway }))
            } else if !state.loaded {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if state.items.isEmpty {
                if state.query.isEmpty {
                    EmptyState(symbol: "clock", title: "Nothing dictated yet",
                               message: "Hold \(HotKey.dictate.symbol) in any app and speak. Each dictation lands here, stamped with where it went.")
                } else {
                    EmptyState(symbol: "magnifyingglass", title: "No dictations match “\(state.query)”", message: "Search looks at both the cleaned text and the words as spoken.")
                }
            } else {
                List {
                    // One section a day, newest first: the day is said once, the time sits in each postmark.
                    // The day is a plain row rather than a section header: macOS draws sticky headers on a material that ignores the paper.
                    ForEach(days, id: \.0) { day, rows in
                        Text(day)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(Ink.secondary)
                            .padding(.top, 10)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
                            .accessibilityAddTraits(.isHeader)
                        ForEach(rows.indices, id: \.self) { index in
                            HistoryRow(item: rows[index], modes: library.modes) { change in load(after: change) }
                                .listRowBackground(Color.clear)
                                .listRowSeparatorTint(Ink.rule)
                        }
                    }
                }
                .scrollContentBackground(.hidden)
            }
            if !state.items.isEmpty { ErrorLine(text: state.error).padding(8) }
        }
        .navigationTitle("History")
        .searchable(text: $state.query, prompt: "Search dictations")
        .onSubmit(of: .search) { load() }
        .onChange(of: state.query) { if state.query.isEmpty { load() } }
        .toolbar {
            ToolbarItem {
                Button { load() } label: { Label("Refresh", systemImage: "arrow.clockwise") }.help("Refresh")
            }
            ToolbarItem {
                Menu {
                    Button("Delete all history", role: .destructive) { load { try await $0.json("DELETE", "history") } }
                } label: { Label("More", systemImage: "ellipsis.circle") }
            }
        }
        .task {
            library.loadModes()
            load()
        }
    }

    private var days: [(String, [[String: Any]])] {
        var groups: [(String, [[String: Any]])] = []
        for item in state.items {
            let date = gatewayDate(item["created_at"]) ?? Date()
            let label = Calendar.current.isDateInToday(date) ? "Today"
                : Calendar.current.isDateInYesterday(date) ? "Yesterday"
                : date.formatted(.dateTime.weekday(.wide).day().month(.wide))
            if groups.last?.0 == label { groups[groups.count - 1].1.append(item) } else { groups.append((label, [item])) }
        }
        return groups
    }

    private func load(after change: @escaping (Gateway) async throws -> Void = { _ in }) {
        attempt($state.error) { gateway in
            defer { state.loaded = true }
            try await change(gateway)
            let query = state.query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
            state.items = try await gateway.json("GET", "history?limit=200&q=\(query)")
            state.stats = try await gateway.object("GET", "stats")
        }
    }
}

/// One sentence of numbers, not a dashboard: this week, then all time.
private struct StatsLine: View {
    let stats: [String: Any]

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            part("This week", stats["this_week"] as? [String: Any])
            part("All time", stats["all_time"] as? [String: Any])
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func part(_ label: String, _ values: [String: Any]?) -> some View {
        let words = values?["words"] as? Int ?? 0
        let count = values?["dictations"] as? Int ?? 0
        let speed = (values?["words_per_minute"] as? Int).map { " · \($0) words a minute" } ?? ""
        let saved = (values?["minutes_saved"] as? Int).flatMap { $0 > 0 ? " · about \($0) min saved" : nil } ?? ""
        return HStack(spacing: 5) {
            Text(label).fontWeight(.semibold).foregroundStyle(Ink.text).frame(width: 72, alignment: .leading)
            Text("\(count.formatted()) dictations · \(words.formatted()) words\(speed)\(saved)").foregroundStyle(Ink.secondary).monospacedDigit()
        }
    }
}

/// A dictation: time, text and where it came from in fixed columns, the postmark on the right.
private struct HistoryRow: View {
    let item: [String: Any]
    let modes: [(id: String, name: String)]
    let reload: (@escaping (Gateway) async throws -> Void) -> Void
    @StateObject private var hover = HoverState()

    private var id: Int { item["id"] as? Int ?? 0 }
    private var text: String { item["text"] as? String ?? "" }
    private var date: Date { gatewayDate(item["created_at"]) ?? Date() }
    private var app: String { appName(item["app"] as? String) }

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            VStack(alignment: .leading, spacing: 5) {
                Text(text).font(.body).foregroundStyle(Ink.text).lineLimit(4).textSelection(.enabled)
                Text(meta).font(.caption).foregroundStyle(Ink.secondary)
                if hover.inside {
                    HStack(spacing: 8) {
                        Button("Copy") { copyToClipboard(text) }
                        redoMenu
                        Button("Delete", role: .destructive) { reload { try await $0.json("DELETE", "history/\(id)") } }
                    }
                    .controlSize(.small)
                }
            }
            Spacer(minLength: 8)
            Postmark(destination: app, date: date, size: 58, caption: (item["language"] as? String).map(Dictation.languageName))
        }
        .padding(.vertical, 8)
        .contentShape(Rectangle())
        .onHover { hover.inside = $0 }
        .contextMenu {
            Button("Copy") { copyToClipboard(text) }
            redoMenu
            Divider()
            Button("Delete", role: .destructive) { reload { try await $0.json("DELETE", "history/\(id)") } }
        }
    }

    private var meta: String {
        let language = (item["language"] as? String).map(Dictation.languageName)
        let mode = item["mode"] as? String
        let words = (item["words"] as? Int).map { "\($0) words" }
        return [app, language, mode, words, item["device"] as? String == "android" ? "from your phone" : nil].compactMap { $0 }.joined(separator: " · ")
    }

    private var redoMenu: some View {
        Menu("Redo as") {
            Button("Standard cleanup") { reload { _ = try await $0.object("POST", "history/\(id)/reprocess") } }
            ForEach(modes, id: \.id) { mode in
                Button(mode.name) { reload { _ = try await $0.object("POST", "history/\(id)/reprocess", body: ["mode_id": mode.id]) } }
            }
        }
        .fixedSize()
    }
}

/// A readable name for a bundle id or site.
private func appName(_ id: String?) -> String {
    guard let id, !id.isEmpty else { return "Unknown app" }
    if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: id),
       let name = Bundle(url: url)?.object(forInfoDictionaryKey: "CFBundleName") as? String {
        return name
    }
    // A site stays as it is; an app from another device keeps the last part of its id, capitalised.
    let known = ["com.whatsapp": "WhatsApp", "com.google.android.apps.messaging": "Messages", "com.google.android.gm": "Gmail",
                 "org.telegram.messenger": "Telegram", "com.android.chrome": "Chrome", "com.slack": "Slack"]
    if let name = known[id] { return name }
    let parts = id.split(separator: ".")
    if parts.count <= 2 || !["com", "org", "net", "app", "io", "dev"].contains(String(parts[0])) { return id }
    return parts.last.map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? id
}

// MARK: Two-column lists: dictionary and snippets

private struct Pair: Identifiable {
    let id: String
    var first: String
    var second: String
}

private final class PairsState: ObservableObject {
    @Published var rows: [Pair] = []
    @Published var first = ""
    @Published var second = ""
    @Published var loaded = false
    @Published var error: String?
    @Published var saved: String?
}

private struct PairsScreen: View {
    let resource: String
    let keys: (String, String)
    let headers: (LocalizedStringKey, LocalizedStringKey)
    var firstOptional = false
    var importable = false
    let empty: (String, LocalizedStringKey, LocalizedStringKey)
    let footnote: LocalizedStringKey

    @StateObject private var state = PairsState()

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Text(headers.0).frame(maxWidth: .infinity, alignment: .leading)
                Text(headers.1).frame(maxWidth: .infinity, alignment: .leading)
                Color.clear.frame(width: 24, height: 1)
            }
            .font(.callout.weight(.semibold))
            .foregroundStyle(Ink.secondary)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            Divider().overlay(Ink.rule)
            if state.loaded && state.rows.isEmpty {
                EmptyState(symbol: empty.0, title: empty.1, message: empty.2)
            } else {
                List {
                    ForEach($state.rows) { $row in
                        PairRow(row: $row, firstPlaceholder: firstOptional ? "Only recognise it" : headers.0) { save(row) } remove: {
                            run { try await $0.json("DELETE", "\(resource)/\(row.id)") }
                        }
                        .listRowBackground(Color.clear)
                        .listRowSeparatorTint(Ink.rule)
                    }
                }
                .scrollContentBackground(.hidden)
            }
            Divider().overlay(Ink.rule)
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 12) {
                    TextField(headers.0, text: $state.first, prompt: Text(firstOptional ? "Heard as (optional)" : headers.0))
                    TextField(headers.1, text: $state.second, prompt: Text(headers.1)).onSubmit(add)
                    Button("Add", action: add)
                        .buttonStyle(.borderedProminent)
                        .disabled(state.second.trimmingCharacters(in: .whitespaces).isEmpty || (state.first.isEmpty && !firstOptional))
                        .keyboardShortcut(.defaultAction)
                    if importable { Button("Import CSV…", action: importCSV) }
                }
                HStack(alignment: .top) {
                    Note(footnote).frame(maxWidth: .infinity, alignment: .leading)
                    if let saved = state.saved { Label(saved, systemImage: "checkmark").font(.callout).foregroundStyle(Ink.tint) }
                    ErrorLine(text: state.error)
                }
            }
            .padding(16)
            .background(Ink.sheet)
        }
        .navigationTitle(resource == "dictionary" ? "Dictionary" : "Snippets")
        .task { run { _ in } }
    }

    private func add() {
        guard !state.second.trimmingCharacters(in: .whitespaces).isEmpty else { return }
        let body = [keys.0: state.first, keys.1: state.second]
        run {
            try await $0.json("POST", resource, body: body)
            state.first = ""
            state.second = ""
        }
    }

    private func save(_ row: Pair) {
        run { try await $0.json("PUT", "\(resource)/\(row.id)", body: [keys.0: row.first, keys.1: row.second]) }
        state.saved = "Saved"
    }

    private func importCSV() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.commaSeparatedText, .plainText]
        guard panel.runModal() == .OK, let url = panel.url, let csv = try? String(contentsOf: url, encoding: .utf8) else { return }
        run { gateway in
            let result = try await gateway.object("POST", "\(resource)/import", body: ["csv": csv])
            state.saved = "Imported \(result["imported"] as? Int ?? 0)"
        }
    }

    /// Runs a change, then reloads the list.
    private func run(_ change: @escaping (Gateway) async throws -> Void) {
        attempt($state.error) { gateway in
            defer { state.loaded = true }
            try await change(gateway)
            state.rows = try await gateway.json("GET", resource).map { item in
                Pair(id: (item["id"] as? Int).map(String.init) ?? "", first: item[keys.0] as? String ?? "", second: item[keys.1] as? String ?? "")
            }
        }
    }
}

/// An editable pair. Press Return in either field to save it.
private struct PairRow: View {
    @Binding var row: Pair
    let firstPlaceholder: LocalizedStringKey
    let save: () -> Void
    let remove: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        HStack(spacing: 12) {
            TextField("", text: $row.first, prompt: Text(firstPlaceholder)).textFieldStyle(.plain).onSubmit(save)
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField("", text: $row.second).textFieldStyle(.plain).onSubmit(save)
                .frame(maxWidth: .infinity, alignment: .leading)
            Button(action: remove) { Image(systemName: "trash") }
                .buttonStyle(.borderless)
                .foregroundStyle(Ink.secondary)
                .opacity(hover.inside ? 1 : 0)
                .help("Delete")
                .accessibilityLabel("Delete")
                .frame(width: 24)
        }
        .foregroundStyle(Ink.text)
        .padding(.vertical, 3)
        .onHover { hover.inside = $0 }
    }
}

// MARK: App tone

private final class ToneState: ObservableObject {
    @Published var rows: [(app: String, style: String)] = []
    @Published var categories: [String: String] = [:]
    @Published var newApp = ""
    @Published var newStyle = "casual"
    @Published var error: String?
}

private struct ToneScreen: View {
    @StateObject private var state = ToneState()

    var body: some View {
        PaperForm {
            Section {
                ForEach(["personal", "work", "email", "other"], id: \.self) { category in
                    Picker(categoryTitle(category), selection: categoryBinding(category)) {
                        ForEach(styles, id: \.0) { Text($0.1).tag($0.0) }
                    }
                }
            } header: {
                Text("By kind of app")
            } footer: {
                Note("WhatsApp, Messages and Telegram are personal. Slack, Teams and Linear are work. Mail apps are email. Editors and terminals always get the code style, which keeps file names and commands exact.")
            }
            Section {
                ForEach(state.rows, id: \.app) { row in
                    HStack {
                        Text(row.app).foregroundStyle(Ink.text)
                        Spacer()
                        Picker(row.app, selection: Binding(get: { row.style }, set: { style in set(row.app, style) })) {
                            ForEach(styles, id: \.0) { Text($0.1).tag($0.0) }
                        }
                        .labelsHidden()
                        .fixedSize()
                        Button { run { try await $0.json("DELETE", "app-styles/\(escape(row.app))") } } label: { Image(systemName: "minus.circle") }
                            .buttonStyle(.borderless)
                            .help("Remove")
                            .accessibilityLabel("Remove \(row.app)")
                    }
                }
                HStack {
                    TextField("App or site", text: $state.newApp, prompt: Text("com.apple.Notes or mail.google.com"))
                    Picker("Style", selection: $state.newStyle) { ForEach(styles, id: \.0) { Text($0.1).tag($0.0) } }
                        .labelsHidden()
                        .fixedSize()
                    Button("Add") { set(state.newApp, state.newStyle); state.newApp = "" }
                        .disabled(state.newApp.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                ErrorLine(text: state.error)
            } header: {
                Text("For one app or site")
            } footer: {
                Note("Wins over the kind of app. Find an app's bundle ID with: osascript -e 'id of app \"Notes\"'.")
            }
        }
        .navigationTitle("App tone")
        .task { run { _ in } }
    }

    private func categoryTitle(_ category: String) -> String {
        ["personal": "Messages to friends", "work": "Work chat", "email": "Email", "other": "Everything else"][category] ?? category
    }

    private func categoryBinding(_ category: String) -> Binding<String> {
        Binding(get: { state.categories["style_\(category)"] ?? "neutral" }, set: { style in
            state.categories["style_\(category)"] = style
            attempt($state.error) { _ = try await $0.object("PUT", "settings", body: ["style_\(category)": style]) }
        })
    }

    private func escape(_ app: String) -> String { app.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? app }

    private func set(_ app: String, _ style: String) {
        let app = app.trimmingCharacters(in: .whitespaces)
        guard !app.isEmpty else { return }
        run { try await $0.json("PUT", "app-styles/\(escape(app))", body: ["style": style]) }
    }

    private func run(_ change: @escaping (Gateway) async throws -> Void) {
        attempt($state.error) { gateway in
            try await change(gateway)
            state.rows = try await gateway.json("GET", "app-styles").map { ($0["app"] as? String ?? "", $0["style"] as? String ?? "neutral") }
            state.categories = (try await gateway.object("GET", "settings")).compactMapValues { $0 as? String }
        }
    }
}

// MARK: Modes

private final class ModesState: ObservableObject {
    @Published var modes: [[String: Any]] = []
    @Published var selected: Int?
    @Published var creating = false
    @Published var name = ""
    @Published var instructions = ""
    @Published var apps = ""
    @Published var language = ""
    @Published var model = ""
    @Published var translate = false
    @Published var examples = ""
    @Published var error: String?
    @Published var saved = false

    func edit(_ mode: [String: Any]?) {
        selected = mode?["id"] as? Int
        creating = mode == nil
        name = mode?["name"] as? String ?? ""
        instructions = mode?["instructions"] as? String ?? ""
        apps = mode?["apps"] as? String ?? ""
        language = mode?["language"] as? String ?? ""
        model = mode?["model"] as? String ?? ""
        translate = mode?["translate"] as? String == "1"
        examples = mode?["examples"] as? String ?? ""
        saved = false
    }
}

private struct ModesScreen: View {
    @StateObject private var state = ModesState()

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: Binding(get: { state.selected }, set: { id in state.edit(state.modes.first { $0["id"] as? Int == id }) })) {
                    ForEach(state.modes.indices, id: \.self) { index in
                        let mode = state.modes[index]
                        VStack(alignment: .leading, spacing: 2) {
                            Text(mode["name"] as? String ?? "").foregroundStyle(Ink.text)
                            Text(summary(mode)).font(.caption).foregroundStyle(Ink.secondary).lineLimit(1)
                        }
                        .tag(mode["id"] as? Int)
                    }
                }
                .scrollContentBackground(.hidden)
                Divider().overlay(Ink.rule)
                HStack {
                    Button { state.edit(nil) } label: { Label("New mode", systemImage: "plus") }.buttonStyle(.borderless)
                    Spacer()
                }
                .padding(10)
            }
            .frame(width: 240)
            .background(Ink.sheet)
            Divider().overlay(Ink.rule)

            if state.selected == nil && !state.creating {
                EmptyState(symbol: "slider.horizontal.3", title: "A mode is a way of writing",
                           message: "Choose one to edit, or make a new one: an email, meeting notes, a commit message. Tie it to apps and sites and it switches on by itself.")
            } else {
                editor
            }
        }
        .navigationTitle("Modes")
        .task { run { _ in } }
    }

    private var editor: some View {
        PaperForm {
            Section {
                TextField("Name", text: $state.name, prompt: Text("Standup update"))
                VStack(alignment: .leading, spacing: 6) {
                    Text("What to do with what you say").foregroundStyle(Ink.text)
                    TextEditor(text: $state.instructions)
                        .font(.body)
                        .frame(minHeight: 110)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(Ink.paper, in: RoundedRectangle(cornerRadius: 6))
                    Note("Leave empty for the standard cleanup. Example: “Write three bullets: done, doing, blocked.”")
                }
                VStack(alignment: .leading, spacing: 6) {
                    Text("A sample of the result").foregroundStyle(Ink.text)
                    TextEditor(text: $state.examples)
                        .font(.body)
                        .frame(minHeight: 60)
                        .scrollContentBackground(.hidden)
                        .padding(6)
                        .background(Ink.paper, in: RoundedRectangle(cornerRadius: 6))
                    Note("Optional. Its shape is copied, never its words.")
                }
            }
            Section {
                TextField("Switch on in", text: $state.apps, prompt: Text("com.apple.mail, mail.google.com"))
                Picker("Language", selection: $state.language) {
                    Text("Whatever I chose").tag("")
                    ForEach(languages, id: \.0) { Text($0.1).tag($0.0) }
                }
                Toggle("Write the result in English", isOn: $state.translate)
                TextField("Model", text: $state.model, prompt: Text("Default"))
            } footer: {
                Note("Apps by bundle ID, sites by domain, separated by commas. Model takes a Workers AI id, or anthropic:, openai:, gemini: or groq: and a model name.")
            }
            Section {
                HStack {
                    Button(state.creating ? "Create mode" : "Save") { save() }
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut("s")
                        .disabled(state.name.trimmingCharacters(in: .whitespaces).isEmpty)
                    if state.saved { Label("Saved", systemImage: "checkmark").foregroundStyle(Ink.tint) }
                    Spacer()
                    if let id = state.selected {
                        Button("Delete mode", role: .destructive) { run { try await $0.json("DELETE", "modes/\(id)"); state.edit(nil); state.creating = false } }
                    }
                }
                ErrorLine(text: state.error)
            }
        }
    }

    private func summary(_ mode: [String: Any]) -> String {
        if mode["translate"] as? String == "1" { return "Writes in English" }
        if let apps = mode["apps"] as? String, !apps.isEmpty { return "On in \(apps)" }
        let instructions = mode["instructions"] as? String ?? ""
        return instructions.isEmpty ? "Standard cleanup" : instructions
    }

    private func save() {
        let body = ["name": state.name, "instructions": state.instructions, "apps": state.apps, "language": state.language,
                    "model": state.model, "translate": state.translate ? "1" : "", "examples": state.examples]
        let path = state.selected.map { "modes/\($0)" } ?? "modes"
        let method = state.selected == nil ? "POST" : "PUT"
        run { gateway in
            let saved = try await gateway.object(method, path, body: body)
            state.selected = saved["id"] as? Int ?? state.selected
            state.creating = false
            state.saved = true
        }
    }

    private func run(_ change: @escaping (Gateway) async throws -> Void) {
        attempt($state.error) { gateway in
            try await change(gateway)
            state.modes = try await gateway.json("GET", "modes")
            Library.shared.loadModes()
        }
    }
}

// MARK: Notes

private final class NotesState: ObservableObject {
    @Published var notes: [[String: Any]] = []
    @Published var selected: Int?
    @Published var content = ""
    @Published var saved = true
    @Published var error: String?
}

/// A scratchpad: click into the page and dictate like anywhere else.
private struct NotesScreen: View {
    @StateObject private var state = NotesState()

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: Binding(get: { state.selected }, set: { id in open(id) })) {
                    ForEach(state.notes.indices, id: \.self) { index in
                        let note = state.notes[index]
                        VStack(alignment: .leading, spacing: 2) {
                            Text(firstLine(note["content"] as? String ?? "")).foregroundStyle(Ink.text).lineLimit(1)
                            Text(gatewayDate(note["created_at"])?.formatted(date: .abbreviated, time: .shortened) ?? "")
                                .font(.caption).foregroundStyle(Ink.secondary)
                        }
                        .tag(note["id"] as? Int)
                    }
                }
                .scrollContentBackground(.hidden)
                Divider().overlay(Ink.rule)
                HStack {
                    Button { open(nil) } label: { Label("New note", systemImage: "square.and.pencil") }.buttonStyle(.borderless)
                    Spacer()
                }
                .padding(10)
            }
            .frame(width: 240)
            .background(Ink.sheet)
            Divider().overlay(Ink.rule)

            VStack(spacing: 0) {
                TextEditor(text: $state.content)
                    .font(.system(size: 15))
                    .scrollContentBackground(.hidden)
                    .padding(20)
                    .onChange(of: state.content) { state.saved = false }
                    .overlay(alignment: .topLeading) {
                        if state.content.isEmpty {
                            Text("Click here and hold \(HotKey.dictate.symbol) to dictate a note.")
                                .foregroundStyle(Ink.secondary).padding(.horizontal, 25).padding(.vertical, 20).allowsHitTesting(false)
                        }
                    }
                Divider().overlay(Ink.rule)
                HStack {
                    Button("Save") { save() }.keyboardShortcut("s").disabled(state.content.isEmpty || state.saved)
                    Text(state.saved ? "Saved" : "Not saved").font(.callout).foregroundStyle(Ink.secondary)
                    Spacer()
                    ErrorLine(text: state.error)
                    if let id = state.selected {
                        Button("Delete", role: .destructive) {
                            run { try await $0.json("DELETE", "notes/\(id)"); open(nil) }
                        }
                    }
                }
                .padding(12)
            }
            .background(Ink.sheet)
        }
        .navigationTitle("Notes")
        .task { run { _ in } }
    }

    private func firstLine(_ text: String) -> String {
        text.split(separator: "\n").first.map(String.init) ?? "Empty note"
    }

    private func open(_ id: Int?) {
        state.selected = id
        state.content = state.notes.first { $0["id"] as? Int == id }?["content"] as? String ?? ""
        state.saved = true
    }

    private func save() {
        let path = state.selected.map { "notes/\($0)" } ?? "notes"
        let method = state.selected == nil ? "POST" : "PUT"
        run { gateway in
            let note = try await gateway.object(method, path, body: ["content": state.content])
            state.selected = note["id"] as? Int ?? state.selected
            state.saved = true
        }
    }

    private func run(_ change: @escaping (Gateway) async throws -> Void) {
        attempt($state.error) { gateway in
            try await change(gateway)
            state.notes = try await gateway.json("GET", "notes").reversed()
        }
    }
}

// MARK: Meetings

private struct MeetingsScreen: View {
    @ObservedObject private var meetings = Meetings.shared
    @AppStorage("meetingTemplate") private var customTemplate = ""

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List {
                    ForEach(meetings.past.indices, id: \.self) { index in
                        let meeting = meetings.past[index]
                        let id = meeting["id"] as? Int ?? 0
                        Button { Task { await meetings.open(id: id) } } label: {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(meeting["title"] as? String ?? "").foregroundStyle(Ink.text).lineLimit(1)
                                Text(gatewayDate(meeting["created_at"])?.formatted(date: .abbreviated, time: .shortened) ?? "")
                                    .font(.caption).foregroundStyle(Ink.secondary)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .contextMenu { Button("Delete", role: .destructive) { Task { await meetings.delete(id: id) } } }
                    }
                }
                .scrollContentBackground(.hidden)
                .overlay {
                    if meetings.past.isEmpty { Note("Recorded meetings appear here.").padding() }
                }
            }
            .frame(width: 240)
            .background(Ink.sheet)
            Divider().overlay(Ink.rule)

            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    TextField("Title", text: $meetings.title, prompt: Text("Untitled meeting"))
                        .textFieldStyle(.roundedBorder)
                    Picker("Summary", selection: $meetings.template) {
                        Text("Summary").tag("summary"); Text("Follow-up email").tag("email"); Text("Action items").tag("actions"); Text("My template").tag("custom")
                    }
                    .fixedSize()
                    Button {
                        meetings.recording ? meetings.stop() : meetings.start()
                    } label: {
                        Label(meetings.recording ? "Stop" : "Record", systemImage: meetings.recording ? "stop.fill" : "record.circle")
                            .frame(minWidth: 80)
                    }
                    .buttonStyle(.borderedProminent)
                    // A meeting being recorded is the live microphone, so it takes the live red.
                    .tint(meetings.recording ? Ink.live : Ink.tint)
                    .keyboardShortcut(.defaultAction)
                }
                if !meetings.status.isEmpty { StatusLine(text: meetings.status, color: meetings.recording ? Ink.live : Ink.secondary) }
                if meetings.template == "custom" {
                    TextField("What the summary should contain", text: $customTemplate, axis: .vertical).lineLimit(2...4).textFieldStyle(.roundedBorder)
                }
                HStack(alignment: .top, spacing: 20) {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Transcript").font(.headline).foregroundStyle(Ink.text)
                        ScrollView {
                            if meetings.lines.isEmpty {
                                Note("Press Record. Your microphone is written as “Me” and the Mac's sound as “Them”, a piece every 20 seconds.")
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            } else {
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(meetings.lines.indices, id: \.self) { index in TranscriptLine(line: meetings.lines[index]) }
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .textSelection(.enabled)
                            }
                        }
                        Text("My notes").font(.headline).foregroundStyle(Ink.text)
                        TextEditor(text: $meetings.notes)
                            .frame(height: 90)
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .background(Ink.sheet, in: RoundedRectangle(cornerRadius: 6))
                        Note("The summary treats your notes as facts.")
                    }
                    .frame(maxWidth: .infinity)
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Summary").font(.headline).foregroundStyle(Ink.text)
                            Spacer()
                            Button("Regenerate") { Task { await meetings.summarize() } }.disabled(meetings.recording || meetings.lines.isEmpty)
                            Button("Copy") { copyToClipboard(meetings.summary) }.disabled(meetings.summary.isEmpty)
                            Button("Export…") {
                                let panel = NSSavePanel()
                                panel.nameFieldStringValue = "\(meetings.title).md"
                                if panel.runModal() == .OK, let url = panel.url { try? meetings.markdown.write(to: url, atomically: true, encoding: .utf8) }
                            }
                            .disabled(meetings.lines.isEmpty)
                        }
                        .controlSize(.small)
                        TextEditor(text: $meetings.summary)
                            .scrollContentBackground(.hidden)
                            .padding(6)
                            .background(Ink.sheet, in: RoundedRectangle(cornerRadius: 6))
                    }
                    .frame(maxWidth: .infinity)
                }
                Note("Only text is kept. Tell the other people you are recording: nothing announces it for you.")
            }
            .padding(20)
        }
        .navigationTitle("Meetings")
        .task { await meetings.loadPast() }
    }
}

/// "Me: …" or "Them: …", with the speaker set apart from what they said.
private struct TranscriptLine: View {
    let line: String

    var body: some View {
        let parts = line.split(separator: ":", maxSplits: 1).map(String.init)
        if parts.count == 2, ["Me", "Them"].contains(parts[0]) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(parts[0]).font(.callout.weight(.semibold)).foregroundStyle(parts[0] == "Me" ? Ink.tint : Ink.stamp).frame(width: 40, alignment: .leading)
                Text(parts[1].trimmingCharacters(in: .whitespaces)).foregroundStyle(Ink.text)
            }
        } else {
            Text(line).foregroundStyle(Ink.text)
        }
    }
}

// MARK: Files

private final class DropState: ObservableObject {
    @Published var targeted = false
}

private struct FilesScreen: View {
    @ObservedObject private var transcription = FileTranscription.shared
    @StateObject private var drop = DropState()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 10) {
                Image(systemName: "waveform.badge.magnifyingglass").font(.system(size: 28, weight: .light)).foregroundStyle(Ink.tint)
                Text("Drop an audio or video file here").font(.headline).foregroundStyle(Ink.text)
                Button("Choose a file…", action: choose)
                Note("It is sent to your gateway a minute at a time and written with your current language and cleanup. Nothing is saved to history.")
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(drop.targeted ? Ink.tint.opacity(0.08) : Ink.sheet, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(drop.targeted ? Ink.tint : Ink.rule, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
            .onDrop(of: [.fileURL], isTargeted: $drop.targeted) { providers in
                _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in transcription.run(url: url) } }
                }
                return true
            }
            StatusLine(text: transcription.status, color: Ink.secondary)
            TextEditor(text: $transcription.text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Ink.sheet, in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Button("Copy") { copyToClipboard(transcription.text) }.disabled(transcription.text.isEmpty)
                Spacer()
            }
        }
        .padding(20)
        .navigationTitle("Files")
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        transcription.run(url: url)
    }
}

// MARK: Gateway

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
private struct GatewayScreen: View {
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
