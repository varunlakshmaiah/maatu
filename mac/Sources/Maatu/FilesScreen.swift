import AppKit
import SwiftUI
import UniformTypeIdentifiers

private final class DropState: ObservableObject {
    @Published var targeted = false
}

struct FilesScreen: View {
    @ObservedObject private var transcription = FileTranscription.shared
    @StateObject private var drop = DropState()

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(spacing: 10) {
                Image(systemName: "waveform.badge.magnifyingglass").font(.system(size: 28, weight: .light)).foregroundStyle(Ink.tint)
                Text("Drop an audio or video file here").font(.headline).foregroundStyle(Ink.text)
                Button("Choose a file…", action: choose)
                Note("It is sent to your gateway a minute at a time and written with your current language and cleanup. Nothing is saved to history.")
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity)
            .padding(24)
            .background(drop.targeted ? Ink.tint.opacity(0.08) : Ink.sheet, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(drop.targeted ? Ink.tint : Ink.rule, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
            .onDrop(of: [.fileURL], isTargeted: $drop.targeted) { providers in
                _ = providers.first?.loadObject(ofClass: URL.self) { url, _ in
                    if let url { Task { @MainActor in transcription.run(url: url) } }
                }
                return true
            }
            StatusLine(text: transcription.status, color: Ink.secondary)
            TextEditor(text: $transcription.text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(8)
                .background(Ink.sheet, in: RoundedRectangle(cornerRadius: 8))
            HStack {
                Button("Copy") { copyToClipboard(transcription.text) }.disabled(transcription.text.isEmpty)
                Spacer()
            }
        }
        .padding(20)
        .navigationTitle("Files")
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.audio, .movie]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        transcription.run(url: url)
    }
}
