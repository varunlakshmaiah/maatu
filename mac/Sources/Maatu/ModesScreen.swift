import AppKit
import SwiftUI
import UniformTypeIdentifiers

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

struct ModesScreen: View {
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
                        Button("Delete mode", role: .destructive) {
                            guard confirmDelete("Delete the mode “\(state.name)”?", "Apps and sites that switched it on go back to the standard cleanup.") else { return }
                            run { try await $0.json("DELETE", "modes/\(id)"); state.edit(nil); state.creating = false } }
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
