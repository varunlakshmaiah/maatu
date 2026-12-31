import AppKit
import SwiftUI
import UniformTypeIdentifiers

private final class NotesState: ObservableObject {
    @Published var notes: [[String: Any]] = []
    @Published var selected: Int?
    @Published var content = ""
    @Published var saved = true
    @Published var error: String?
}

/// A scratchpad: click into the page and dictate like anywhere else.
struct NotesScreen: View {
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
                            guard confirmDelete("Delete this note?", "The note is deleted from your gateway and all your devices. This cannot be undone.") else { return }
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
