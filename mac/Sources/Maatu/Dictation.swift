import AppKit
import AVFoundation

/// The record → transcribe → paste loop.
@MainActor
final class Dictation: ObservableObject {
    static let shared = Dictation()

    enum Phase: Equatable {
        case idle, recording(String), working, failed(String)
    }

    @Published private(set) var phase: Phase = .idle {
        didSet { Indicator.shared.show(phase) }
    }

    private let recorder = Recorder()
    private let hotKeys = HotKeyMonitor()
    private var command = false
    private var language = "auto"
    private var app: String?
    private var selection: Task<String?, Never>?

    func start() {
        hotKeys.onDown = { [weak self] key, shift in
            let isCommand = key.rawValue == UserDefaults.standard.integer(forKey: "commandKey")
            self?.begin(command: isCommand, alternate: shift)
        }
        hotKeys.onUp = { [weak self] in self?.end() }
        hotKeys.start()
        // Ask on first launch rather than on the first dictation.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
    }

    private func begin(command: Bool, alternate: Bool) {
        guard phase == .idle || { if case .failed = phase { true } else { false } }() else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return fail(MaatuError.noMicrophone) }
        guard AXIsProcessTrusted() else { return fail(MaatuError.noAccessibility) }
        self.command = command
        language = Settings.string(alternate ? "altLanguage" : "language")
        app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        // Grab the selection now, while the user starts speaking.
        selection = command ? Task { await Inserter.copySelection() } : nil
        do {
            try recorder.start()
            phase = .recording(command ? "Command" : language.uppercased())
        } catch {
            fail(error)
        }
    }

    private func end() {
        guard case .recording = phase else { return }
        let samples = recorder.stop()
        // Under 0.3 s is an accidental tap, not speech.
        guard Double(samples.count) > Recorder.sampleRate * 0.3 else { return phase = .idle }
        phase = .working
        Task {
            do {
                let text = try await transcribe(samples)
                if !text.isEmpty { await Inserter.paste(text) }
                phase = .idle
            } catch {
                fail(error)
            }
        }
    }

    private func transcribe(_ samples: [Float]) async throws -> String {
        let selected = await selection?.value
        if command, selected == nil { throw MaatuError.nothingSelected }
        if Settings.bool("privateMode") { return try await transcribeLocally(samples, selected: selected) }

        var fields = [
            "language": language,
            "cleanup": Settings.string("cleanup"),
            "device": "mac",
            "history": Settings.bool("historyOn") ? "on" : "off",
            "mode": command ? "command" : "dictate",
        ]
        fields["app"] = app
        fields["selected_text"] = selected
        do {
            return try await Gateway.current().dictate(wav: Recorder.wav(samples), fields: fields).text
        } catch MaatuError.offline {
            // No network: fall back to the on-device model if it has been downloaded.
            return try await transcribeLocally(samples, selected: selected)
        }
    }

    private func transcribeLocally(_ samples: [Float], selected: String?) async throws -> String {
        let raw = try await LocalSpeech.shared.transcribe(samples, language: language).text
        if let selected {
            guard Settings.bool("ollamaCleanup"), let edited = await Ollama.edit(selected: selected, instruction: raw) else {
                throw MaatuError.local("Command Mode on-device needs Ollama cleanup turned on and running")
            }
            return edited
        }
        return Settings.bool("ollamaCleanup") && Settings.string("cleanup") != "off" ? await Ollama.cleanup(raw) : raw
    }

    private func fail(_ error: Error) {
        phase = .failed(error.localizedDescription)
        Task {
            try? await Task.sleep(for: .seconds(5))
            if case .failed = phase { phase = .idle }
        }
    }
}
