import AppKit
import AVFoundation
import SwiftUI

/// Whether Maatu can dictate right now, and if not, the first thing missing.
@MainActor
final class Readiness: ObservableObject {
    static let shared = Readiness()

    enum Missing: Equatable { case gateway, microphone, accessibility }

    @Published private(set) var microphone = false
    @Published private(set) var accessibility = false
    @Published private(set) var gateway = false
    private var timer: Timer?

    var missing: Missing? {
        if !gateway { return .gateway }
        if !microphone { return .microphone }
        if !accessibility { return .accessibility }
        return nil
    }

    func refresh() {
        microphone = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        accessibility = AXIsProcessTrusted()
        gateway = !Settings.string("endpoint").isEmpty && !Settings.token.isEmpty
    }

    /// Checks every second while a setup screen is open, so a permission granted in System Settings shows at once.
    func watch(_ on: Bool) {
        timer?.invalidate()
        timer = nil
        refresh()
        guard on else { return }
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { _ in Task { @MainActor in Readiness.shared.refresh() } }
    }
}

/// The menu bar panel: status, the two choices made most often, the last delivery, and the way to everything else.
struct MenuPanel: View {
    @ObservedObject private var dictation = Dictation.shared
    @ObservedObject private var library = Library.shared
    @ObservedObject private var readiness = Readiness.shared
    @AppStorage("language") private var language = "auto"
    @AppStorage("modeId") private var modeId = ""
    @AppStorage("privateMode") private var privateMode = false
    @AppStorage("dictateKey") private var dictateKey = HotKey.rightOption.rawValue
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header.padding(.horizontal, 16).padding(.top, 14).padding(.bottom, 12)
            if let held = dictation.held { HeldRow(message: held).padding(.horizontal, 12).padding(.bottom, 12) }
            Divider().overlay(Ink.rule)
            choices.padding(16)
            Divider().overlay(Ink.rule)
            LastDelivery().padding(16)
            Divider().overlay(Ink.rule)
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Private mode").foregroundStyle(Ink.text)
                    Text("Speech is turned into text on this Mac").font(.caption).foregroundStyle(Ink.secondary)
                }
                Spacer()
                Toggle("Private mode", isOn: $privateMode).toggleStyle(.switch).controlSize(.small).labelsHidden()
                    .onChange(of: privateMode) { if privateMode { LocalSpeech.shared.warmUp() } }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            Divider().overlay(Ink.rule)
            footer.padding(.vertical, 6)
        }
        .frame(width: 340)
        .paper()
        .onAppear {
            readiness.refresh()
            library.loadModes()
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Wordmark(size: 16)
            switch readiness.missing {
            case .gateway:
                setupLine("Connect your gateway to start")
            case .microphone:
                setupLine("Allow the microphone to start")
            case .accessibility:
                setupLine("Allow Accessibility so text can be typed for you")
            case nil:
                StatusLine(
                    text: privateMode ? "Ready on this Mac · hold \(HotKey.dictate.symbol) to talk" : "Ready · hold \(HotKey.dictate.symbol) to talk",
                    color: Ink.tint
                )
            }
        }
    }

    private func setupLine(_ text: String) -> some View {
        HStack {
            // Unfinished setup is not a failure: amber stays reserved for a dictation that did not land.
            StatusLine(text: text, color: Ink.secondary)
            Spacer()
            Button("Set up") { open("welcome") }.controlSize(.small).buttonStyle(.borderedProminent)
        }
    }

    private var choices: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Speak in").font(.callout.weight(.medium)).foregroundStyle(Ink.secondary)
                Picker("Speak in", selection: $language) {
                    Text("Auto").tag("auto")
                    Text("English").tag("en")
                    Text("ಕನ್ನಡ").tag("kn")
                    Text("Mixed").tag("mixed")
                    // A language chosen in Settings stays visible here instead of looking unselected.
                    if !["auto", "en", "kn", "mixed"].contains(language) { Text(Dictation.languageName(language)).tag(language) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            HStack {
                Text("Mode").font(.callout.weight(.medium)).foregroundStyle(Ink.secondary)
                Spacer()
                Picker("Mode", selection: $modeId) {
                    Text("Automatic").tag("")
                    if !library.modes.isEmpty { Divider() }
                    ForEach(library.modes, id: \.id) { Text($0.name).tag($0.id) }
                }
                .labelsHidden()
                .fixedSize()
                .help("Automatic picks a mode by the app you are typing in")
            }
        }
    }

    private var footer: some View {
        VStack(spacing: 0) {
            PanelAction(title: "Open Maatu", symbol: "macwindow", shortcut: "History, words, settings") { library.section = .history; open("library") }
            PanelAction(title: "Meetings", symbol: "person.2", shortcut: nil) { library.section = .meetings; open("library") }
            PanelAction(title: "Transcribe a file…", symbol: "waveform.badge.magnifyingglass", shortcut: nil) { library.section = .files; open("library") }
            PanelAction(title: "Settings…", symbol: "gearshape", shortcut: nil) { library.section = .general; open("library") }
            PanelAction(title: "Quit Maatu", symbol: "power", shortcut: "⌘Q") { NSApp.terminate(nil) }
        }
    }
}

/// A failed delivery, kept in view until it is retried or discarded.
private struct HeldRow: View {
    let message: String
    @ObservedObject private var dictation = Dictation.shared

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Ink.held).font(.system(size: 16))
            VStack(alignment: .leading, spacing: 6) {
                Text("Your last dictation was not sent").font(.callout.weight(.semibold)).foregroundStyle(Ink.text)
                Text(message).font(.caption).foregroundStyle(Ink.secondary).lineLimit(3)
                HStack(spacing: 8) {
                    Button("Retry") { dictation.retry() }.buttonStyle(.borderedProminent).disabled(!dictation.canRetry)
                    Button("Discard") { dictation.discard() }
                }
                .controlSize(.small)
            }
            Spacer(minLength: 0)
        }
        .padding(10)
        .background(Ink.held.opacity(0.1), in: RoundedRectangle(cornerRadius: 8))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.held.opacity(0.35)))
    }
}

/// The last text that reached an app, with its postmark.
private struct LastDelivery: View {
    @ObservedObject private var dictation = Dictation.shared

    var body: some View {
        if let delivery = dictation.lastDelivery {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(delivery.text).font(.body).foregroundStyle(Ink.text).lineLimit(4).textSelection(.enabled)
                        Text("Sent to \(delivery.app) \(delivery.date.formatted(.relative(presentation: .named)))")
                            .font(.caption).foregroundStyle(Ink.secondary)
                    }
                    Spacer(minLength: 0)
                    Postmark(destination: delivery.app, date: delivery.date, size: 44)
                }
                HStack(spacing: 8) {
                    Button("Copy") { copyToClipboard(delivery.text) }
                    Button("Use what I said") { dictation.replaceWithRaw() }
                        .help("Replace the cleaned text in \(delivery.app) with the words exactly as spoken")
                        .disabled(delivery.raw == delivery.text)
                }
                .controlSize(.small)
            }
        } else {
            HStack(spacing: 12) {
                Postmark(destination: "", date: Date(), size: 44, color: Ink.rule, blank: true)
                Text("Your last dictation shows here with where it went. Hold \(HotKey.dictate.symbol) in any app and speak.")
                    .font(.callout).foregroundStyle(Ink.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// A row in the panel's footer that behaves like a menu item: full width, highlighted under the pointer.
private struct PanelAction: View {
    let title: LocalizedStringKey
    let symbol: String
    let shortcut: String?
    let action: () -> Void
    @StateObject private var hover = HoverState()

    var body: some View {
        Button(action: action) {
            HStack(spacing: 10) {
                Image(systemName: symbol).frame(width: 18).foregroundStyle(hover.inside ? Color.white : Ink.secondary)
                Text(title).foregroundStyle(hover.inside ? Color.white : Ink.text)
                Spacer()
                if let shortcut { Text(shortcut).font(.caption).foregroundStyle(hover.inside ? Color.white.opacity(0.8) : Ink.secondary) }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(hover.inside ? Ink.tint : Color.clear, in: RoundedRectangle(cornerRadius: 5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 6)
        .onHover { hover.inside = $0 }
    }
}
