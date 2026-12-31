import AppKit
import SwiftUI
import UniformTypeIdentifiers

private final class HistoryState: ObservableObject {
    @Published var items: [[String: Any]] = []
    @Published var query = ""
    @Published var stats: [String: Any] = [:]
    @Published var loaded = false
    @Published var error: String?
    // The last page was full, so older dictations may exist.
    @Published var more = false
}

private let pageSize = 200

struct HistoryScreen: View {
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
                    if state.more {
                        Button("Show older dictations") { loadOlder() }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .listRowBackground(Color.clear)
                            .listRowSeparator(.hidden)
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
                    Button("Delete all history", role: .destructive) {
                        guard confirmDelete("Delete all history?", "Every dictation kept on your gateway is deleted, from all your devices. This cannot be undone.", button: "Delete all") else { return }
                        load { try await $0.json("DELETE", "history") }
                    }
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
            state.items = try await gateway.json("GET", historyPath())
            state.more = state.items.count == pageSize
            state.stats = try await gateway.object("GET", "stats")
        }
    }

    /// The next page, older than the oldest row shown. Gateways before 0.9 ignore `before` and resend the first page.
    private func loadOlder() {
        guard let oldest = state.items.last?["id"] as? Int else { return }
        attempt($state.error) { gateway in
            let page = try await gateway.json("GET", historyPath(before: oldest))
            let older = page.filter { ($0["id"] as? Int ?? .max) < oldest }
            state.items += older
            state.more = page.count == pageSize && !older.isEmpty
        }
    }

    private func historyPath(before: Int? = nil) -> String {
        let query = state.query.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? ""
        return "history?limit=\(pageSize)&q=\(query)" + (before.map { "&before=\($0)" } ?? "")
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
