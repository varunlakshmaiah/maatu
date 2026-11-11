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

    func show(_ phase: Dictation.Phase) {
        guard phase != .idle else { return panel.orderOut(nil) }
        let view = NSHostingView(rootView: Pill(phase: phase))
        let size = view.fittingSize
        let screen = (NSScreen.main ?? NSScreen.screens[0]).visibleFrame
        panel.contentView = view
        panel.setFrame(NSRect(x: screen.midX - size.width / 2, y: screen.minY + 60, width: size.width, height: size.height), display: true)
        panel.orderFrontRegardless()
    }
}

private struct Pill: View {
    let phase: Dictation.Phase

    var body: some View {
        HStack(spacing: 8) {
            switch phase {
            case .recording(let label):
                Circle().fill(.red).frame(width: 10, height: 10)
                Text("Listening · \(label)")
            case .working:
                ProgressView().controlSize(.small)
                Text("Transcribing")
            case .failed(let message):
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
                Text(message).lineLimit(2).frame(maxWidth: 420)
            case .idle:
                EmptyView()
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
