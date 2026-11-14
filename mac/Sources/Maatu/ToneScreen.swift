import AppKit
import SwiftUI
import UniformTypeIdentifiers

private final class ToneState: ObservableObject {
    @Published var rows: [(app: String, style: String)] = []
    @Published var categories: [String: String] = [:]
    @Published var newApp = ""
    @Published var newStyle = "casual"
    @Published var error: String?
}

struct ToneScreen: View {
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
