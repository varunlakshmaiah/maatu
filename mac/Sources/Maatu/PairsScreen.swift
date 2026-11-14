import AppKit
import SwiftUI
import UniformTypeIdentifiers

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

struct PairsScreen: View {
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
