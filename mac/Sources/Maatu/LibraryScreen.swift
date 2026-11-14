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
