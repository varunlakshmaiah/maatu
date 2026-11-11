import AppKit
import SwiftUI

/// Small floating pill at the bottom of the screen while recording, waiting, or showing an error.
@MainActor
final class Indicator {
    static let shared = Indicator()
    private lazy var panel: NSPanel = {
        let panel = NSPanel(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        panel.level = .statusBar
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.ignoresMouseEvents = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        return panel
    }()

    private var noteID = 0

    /// A short message while idle, such as the mode just switched to.
    func note(_ text: String) {
        noteID += 1
        let id = noteID
        present(Pill(phase: .idle, note: text))
        Task {
            try? await Task.sleep(for: .milliseconds(1400))
            if id == noteID, Dictation.shared.phase == .idle { panel.orderOut(nil) }
        }
    }

    func show(_ phase: Dictation.Phase) {
        guard phase != .idle else { return panel.orderOut(nil) }
        present(Pill(phase: phase))
    }

    private func present(_ pill: Pill) {
        let view = NSHostingView(rootView: pill)
        let size = view.fittingSize
        let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        panel.contentView = view
        panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 60, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }
}

/// Microphone level, published a few times a second while recording.
@MainActor
final class LevelMeter: ObservableObject {
    static let shared = LevelMeter()
    @Published var level: Float = 0
}

private struct Bars: View {
    @ObservedObject private var meter = LevelMeter.shared
    // Middle bars are taller, like a waveform.
    private let shape: [CGFloat] = [0.5, 0.8, 1, 0.8, 0.5]

    var body: some View {
        HStack(spacing: 2) {
            ForEach(shape.indices, id: \.self) { index in
                Capsule().fill(.red).frame(width: 3, height: 4 + 14 * CGFloat(meter.level) * shape[index])
            }
        }
        .frame(height: 18)
        .animation(.linear(duration: 0.1), value: meter.level)
        .accessibilityHidden(true)
    }
}

private struct Pill: View {
    let phase: Dictation.Phase
    var note: String?

    var body: some View {
        HStack(spacing: 8) {
            switch phase {
            case .recording(let label):
                Bars()
                Text("Listening · \(label)")
            case .working:
                ProgressView().controlSize(.small)
                Text("Transcribing")
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                Text(message).lineLimit(2).frame(maxWidth: 420)
            case .idle:
                if let note { Text(note) }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .background(.black.opacity(0.82), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}
