import AppKit
import SwiftUI

/// The floating indicator at the bottom of the screen: listening, writing, delivered, or held.
/// It is the most-seen surface of the product, so every state reads in a glance and none needs the pointer.
@MainActor
final class Indicator {
    static let shared = Indicator()
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }()
    private var noteID = 0

    /// A short message while idle, such as the mode just switched to.
    func note(_ text: String) {
        noteID += 1
        let id = noteID
        present(Pill(state: .note(text)))
        Task {
            try? await Task.sleep(for: .milliseconds(1400))
            if id == noteID, Dictation.shared.phase == .idle { panel.orderOut(nil) }
        }
    }

    func show(_ phase: Dictation.Phase) {
        switch phase {
        case .idle: panel.orderOut(nil)
        case .recording(let label): present(Pill(state: .listening(label)))
        case .working: present(Pill(state: .writing))
        case .delivered(let app): present(Pill(state: .delivered(app, Date())))
        case .failed(let message): present(Pill(state: .held(message)))
        }
    }

    private func present(_ pill: Pill) {
        let view = NSHostingView(rootView: pill)
        let size = view.fittingSize
        let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        panel.contentView = view
        panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 56, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }
}

/// Microphone level, published a few times a second while recording.
@MainActor
final class LevelMeter: ObservableObject {
    static let shared = LevelMeter()
    @Published var level: Float = 0
}

/// The round seal at the left of the pill: red while the microphone is live, ink while writing, amber when held.
private struct Seal: View {
    enum Kind { case live, writing, held, quiet }
    let kind: Kind
    @ObservedObject private var meter = LevelMeter.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            if kind == .live {
                // The ring breathes with the voice, so a silent microphone is obvious before the text is empty.
                Circle()
                    .stroke(Ink.pillLive.opacity(0.45), lineWidth: 2)
                    .scaleEffect(1 + CGFloat(meter.level) * 0.42)
                    .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: meter.level)
            }
            Circle().fill(fill)
            icon
        }
        .frame(width: 26, height: 26)
        .accessibilityHidden(true)
    }

    private var fill: Color {
        switch kind {
        case .live: Ink.pillLive
        case .writing: Color(red: 0x2E / 255, green: 0x5C / 255, blue: 0xB0 / 255)
        case .quiet: Color.white.opacity(0.12)
        case .held: Ink.pillHeld
        }
    }

    @ViewBuilder private var icon: some View {
        switch kind {
        case .live: Image(systemName: "mic.fill").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white)
        case .writing: WritingArc()
        case .held: Image(systemName: "exclamationmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(Ink.pill)
        case .quiet: Image(systemName: "slider.horizontal.3").font(.system(size: 11, weight: .semibold)).foregroundStyle(Ink.pillText)
        }
    }
}

/// A white arc turning in the writing seal: legible at 26 pt, where the system spinner is a grey smudge.
private struct WritingArc: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(paused: reduceMotion)) { context in
            let turn = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9
            Circle()
                .trim(from: 0, to: 0.72)
                .stroke(Color.white, style: StrokeStyle(lineWidth: 2, lineCap: .round))
                .frame(width: 13, height: 13)
                .rotationEffect(.degrees(reduceMotion ? 0 : turn * 360))
        }
    }
}

/// Whether the postmark has landed. An object rather than view state: SwiftUI's state macro needs Xcode's plugins.
private final class StampState: ObservableObject {
    @Published var landed = false
}

struct Pill: View {
    enum State {
        case listening(String), writing, delivered(String, Date), held(String), note(String)
    }

    let state: State
    @ObservedObject private var dictation = Dictation.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var stamp = StampState()

    var body: some View {
        HStack(spacing: 11) {
            leading
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.pillText)
                if let detail {
                    Text(detail).font(.system(size: 11.5)).foregroundStyle(Ink.pillSecondary).lineLimit(3)
                }
            }
            // Short states hug their words; only a long error wraps, at a readable width.
            .frame(width: (detail?.count ?? 0) > 44 ? 300 : nil, alignment: .leading)
            .fixedSize(horizontal: (detail?.count ?? 0) <= 44, vertical: true)
            if let hint {
                Text(hint)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Ink.pillSecondary)
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 5))
                    .padding(.leading, 4)
            }
        }
        .padding(.leading, 9)
        .padding(.trailing, 14)
        .padding(.vertical, 8)
        .background(Ink.pill, in: Capsule())
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08)))
        .shadow(color: .black.opacity(0.28), radius: 14, y: 6)
        .padding(18)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.updatesFrequently)
    }

    @ViewBuilder private var leading: some View {
        switch state {
        case .listening: Seal(kind: .live)
        case .writing: Seal(kind: .writing)
        case .held: Seal(kind: .held)
        case .note: Seal(kind: .quiet)
        case .delivered(let app, let date):
            // The signature: the postmark lands with a short press, like a hand stamp. Big enough to carry its arcs.
            Postmark(destination: app, date: date, size: 50, color: Ink.pillText, caption: dictation.lastDelivery.map { Dictation.languageName($0.language) })
                .scaleEffect(stamp.landed || reduceMotion ? 1 : 1.3)
                .opacity(stamp.landed || reduceMotion ? 1 : 0)
                .onAppear { withAnimation(.easeOut(duration: 0.18)) { stamp.landed = true } }
                .padding(.vertical, -3)
        }
    }

    private var title: LocalizedStringKey {
        switch state {
        case .listening: dictation.handsFree ? "Listening, hands-free" : "Listening"
        case .writing: "Writing"
        case .delivered(let app, _): "Sent to \(app)"
        case .held: "Not sent"
        case .note(let text): "\(text)"
        }
    }

    private var detail: String? {
        switch state {
        case .listening(let label): label
        case .held(let message):
            // Every failure says what to do next: retry when the audio is kept, otherwise where to fix it.
            dictation.canRetry ? message : "\(message). Open Maatu in the menu bar to fix it."
        default: nil
        }
    }

    private var hint: String? {
        switch state {
        case .listening:
            dictation.handsFree ? "\(HotKey.dictate.symbol) to finish · esc" : "release to send · esc"
        case .held:
            dictation.canRetry ? "Retry from the menu bar" : nil
        default: nil
        }
    }
}
