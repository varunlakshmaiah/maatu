import AppKit
import SwiftUI

// Shared pieces of the Mac app's windows. Each window lives in its own file:
// Panel.swift (menu bar), SettingsScreen.swift, LibraryScreen.swift, Welcome.swift.

/// Auto-detect, then each language in its own name. The gateway accepts any other two- or three-letter code too.
let languages = [
    ("auto", "Auto-detect"), ("en", "English"), ("es", "Español"), ("fr", "Français"), ("de", "Deutsch"), ("it", "Italiano"),
    ("pt", "Português"), ("nl", "Nederlands"), ("pl", "Polski"), ("sv", "Svenska"), ("tr", "Türkçe"), ("ru", "Русский"),
    ("uk", "Українська"), ("ar", "العربية"), ("hi", "हिन्दी"), ("id", "Bahasa Indonesia"), ("vi", "Tiếng Việt"),
    ("ja", "日本語"), ("ko", "한국어"), ("zh", "中文"),
]
let styles = [("casual", "Casual"), ("neutral", "Neutral"), ("formal", "Formal"), ("code", "Code")]

struct LanguagePicker: View {
    let title: LocalizedStringKey
    @Binding var selection: String
    var body: some View {
        Picker(title, selection: $selection) {
            ForEach(languages, id: \.0) { Text($0.1).tag($0.0) }
            // A code saved earlier, or not in the list, stays visible instead of looking unselected.
            if !languages.contains(where: { $0.0 == selection }) { Text(Dictation.languageName(selection)).tag(selection) }
        }
    }
}

/// Where the Maatu window is, and the modes the menus offer. Shared so the menu bar can open a section directly.
@MainActor
final class Library: ObservableObject {
    static let shared = Library()

    enum Section: String, CaseIterable, Identifiable {
        case history, notes, meetings, files, modes, dictionary, snippets, tone, general, dictation, language, sound, privacy, onDevice, gateway
        var id: String { rawValue }

        var title: LocalizedStringKey {
            switch self {
            case .history: "History"
            case .notes: "Notes"
            case .meetings: "Meetings"
            case .files: "Files"
            case .modes: "Modes"
            case .dictionary: "Dictionary"
            case .snippets: "Snippets"
            case .tone: "App tone"
            case .general: "General"
            case .dictation: "Dictation"
            case .language: "Language"
            case .sound: "Sound"
            case .privacy: "Privacy"
            case .onDevice: "On this Mac"
            case .gateway: "Gateway"
            }
        }

        var symbol: String {
            switch self {
            case .history: "clock"
            case .notes: "note.text"
            case .meetings: "person.2"
            case .files: "waveform.badge.magnifyingglass"
            case .modes: "slider.horizontal.3"
            case .dictionary: "character.book.closed"
            case .snippets: "text.insert"
            case .tone: "textformat"
            case .general: "gearshape"
            case .dictation: "keyboard"
            case .language: "globe"
            case .sound: "mic"
            case .privacy: "lock"
            case .onDevice: "laptopcomputer"
            case .gateway: "server.rack"
            }
        }
    }

    @Published var section: Section? = .history
    @Published private(set) var modes: [(id: String, name: String)] = []

    func loadModes() {
        Task {
            guard let rows = try? await Gateway.current().json("GET", "modes") else { return }
            modes = rows.compactMap { row in (row["id"] as? Int).map { (String($0), row["name"] as? String ?? "") } }
        }
    }
}

/// Runs a gateway change and reports failure into `error`.
@MainActor
func attempt(_ error: Binding<String?>, _ work: @escaping (Gateway) async throws -> Void) {
    Task {
        do {
            try await work(try Gateway.current())
            error.wrappedValue = nil
        } catch let failure {
            error.wrappedValue = failure.localizedDescription
        }
    }
}

/// Asks before something that cannot be undone. True when the user confirms.
@MainActor
func confirmDelete(_ title: LocalizedStringResource, _ message: LocalizedStringResource, button: LocalizedStringResource = "Delete") -> Bool {
    let alert = NSAlert()
    alert.messageText = String(localized: title)
    alert.informativeText = String(localized: message)
    alert.alertStyle = .warning
    alert.addButton(withTitle: String(localized: button)).hasDestructiveAction = true
    alert.addButton(withTitle: String(localized: "Cancel"))
    return alert.runModal() == .alertFirstButtonReturn
}

/// Copies text without it counting as something the user copied for context.
@MainActor
func copyToClipboard(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
    Context.ignoreClipboardChange()
}

/// The gateway stores times as UTC "YYYY-MM-DD HH:MM:SS".
func gatewayDate(_ value: Any?) -> Date? {
    guard let text = value as? String else { return nil }
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(identifier: "UTC")
    formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
    return formatter.date(from: text)
}

/// A problem line under a form or list: what failed, in the product's words.
struct ErrorLine: View {
    let text: String?
    var body: some View {
        if let text {
            Label(text, systemImage: "exclamationmark.triangle.fill")
                .font(.callout)
                .foregroundStyle(Ink.held)
                .symbolRenderingMode(.monochrome)
        }
    }
}

/// An empty list that says how to fill it.
struct EmptyState: View {
    let symbol: String
    let title: LocalizedStringKey
    let message: LocalizedStringKey
    /// The one thing that fixes it, when there is one.
    var action: (title: LocalizedStringKey, run: () -> Void)?

    var body: some View {
        VStack(spacing: 10) {
            Image(systemName: symbol).font(.system(size: 30, weight: .light)).foregroundStyle(Ink.secondary)
            Text(title).font(.title3.weight(.semibold)).foregroundStyle(Ink.text)
            Text(message).font(.body).foregroundStyle(Ink.secondary).multilineTextAlignment(.center).frame(maxWidth: 360)
            if let action { Button(action.title, action: action.run).padding(.top, 6) }
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

/// Whether the pointer is over a row, so its actions can appear. An object, because view state needs Xcode's macro plugin.
final class HoverState: ObservableObject {
    @Published var inside = false
}
