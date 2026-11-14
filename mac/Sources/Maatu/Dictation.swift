import AppKit
import AVFoundation

/// The record → transcribe → paste loop.
@MainActor
final class Dictation: ObservableObject {
    static let shared = Dictation()

    enum Phase: Equatable {
        /// `recording` carries the language and mode shown beside the microphone; `delivered` the app the text went to.
        case idle, recording(String), working, delivered(String), failed(String)
    }

    struct Delivery {
        let text: String
        let raw: String
        let app: String
        let date: Date
        /// The language the speech model heard, not the one that was asked for.
        let language: String
    }

    /// Language codes as the indicator and menus print them.
    nonisolated static func languageName(_ code: String) -> String {
        ["auto": "Auto", "en": "English", "kn": "ಕನ್ನಡ", "mixed": "Mixed", "hi": "हिन्दी", "ta": "தமிழ்", "te": "తెలుగు", "ml": "മലയാളം",
         "mr": "मराठी", "bn": "বাংলা", "es": "Español", "fr": "Français", "de": "Deutsch", "ja": "日本語"][code] ?? code.uppercased()
    }

    /// How the current recording ends: on key release, on a second tap that may still come, or on the next key press.
    private enum Hold {
        case pushToTalk, awaitingSecondTap, locked
    }

    @Published private(set) var phase: Phase = .idle {
        didSet { Indicator.shared.show(phase) }
    }
    /// The last result, for "paste raw text".
    @Published private(set) var lastResult: DictateResult?
    @Published private(set) var canRetry = false
    /// The last text that reached an app, for the menu bar panel.
    @Published private(set) var lastDelivery: Delivery?
    /// Why the last dictation did not land. Stays set until it is retried or discarded, so a failure is never missed.
    @Published private(set) var held: String?
    @Published private(set) var handsFree = false

    private let recorder = Recorder()
    private let hotKeys = HotKeyMonitor()
    private var hold = Hold.pushToTalk
    private var pressedAt = Date.distantPast
    private var ignoreNextRelease = false
    private var label = ""

    // What the recording in progress will be sent with.
    private var command = false
    private var language = "auto"
    private var app: String?
    private var appName = "the app"
    private var field: Context.Field?
    private var selection: Task<String?, Never>?
    private var site: Task<String?, Never>?
    private var sendAfter = false
    // Kept in memory only, so a failed upload can be retried without speaking again.
    private var lastRequest: (samples: [Float], fields: [String: String])?
    // The last paste, checked later for corrections the user typed.
    private var pasted: (element: AXUIElement, text: String)?
    private var meter: Task<Void, Never>?

    func start() {
        hotKeys.onDown = { [weak self] key, shift in self?.keyDown(key, shift: shift) }
        hotKeys.onUp = { [weak self] control in self?.keyUp(control: control) }
        hotKeys.onEscape = { [weak self] in self?.cancel() }
        // Right Command + C is a shortcut, not a dictation. A locked hands-free recording keeps going while the user types.
        hotKeys.onChord = { [weak self] in if self?.hold != .locked { self?.cancel(silently: true) } }
        hotKeys.onCycle = { [weak self] in self?.cycleMode() }
        hotKeys.start()
        Context.startWatchingClipboard()
        // Ask on first launch rather than on the first dictation.
        _ = AXIsProcessTrustedWithOptions(["AXTrustedCheckOptionPrompt": true] as CFDictionary)
        AVCaptureDevice.requestAccess(for: .audio) { _ in }
    }

    /// Steps to the next mode (after the last one, back to automatic) and shows its name.
    private func cycleMode() {
        guard phase == .idle else { return }
        let ids = [""] + Library.shared.modes.map(\.id)
        let current = ids.firstIndex(of: Settings.string("modeId")) ?? 0
        let next = ids[(current + 1) % ids.count]
        UserDefaults.standard.set(next, forKey: "modeId")
        Indicator.shared.note("Mode: \(Library.shared.modes.first { $0.id == next }?.name ?? "Automatic")")
    }

    // MARK: Keys

    private var isRecording: Bool { if case .recording = phase { true } else { false } }

    private func keyDown(_ key: HotKey, shift: Bool) {
        if isRecording {
            // A second press: either the second tap that locks hands-free, or the press that ends a locked recording.
            ignoreNextRelease = true
            if hold == .awaitingSecondTap {
                hold = .locked
                handsFree = true
                phase = .recording(label)
            } else if hold == .locked {
                finish()
            }
            return
        }
        guard phase != .working else { return }
        let isCommand = key.rawValue == UserDefaults.standard.integer(forKey: "commandKey")
        begin(command: isCommand, alternate: shift)
    }

    private func keyUp(control: Bool) {
        if ignoreNextRelease { return ignoreNextRelease = false }
        guard isRecording, hold == .pushToTalk else { return }
        sendAfter = control
        // A quick tap may be the first half of a double tap; a real hold ends the recording.
        guard Date().timeIntervalSince(pressedAt) < 0.35 else { return finish() }
        hold = .awaitingSecondTap
        Task {
            try? await Task.sleep(for: .milliseconds(500))
            if hold == .awaitingSecondTap, isRecording { cancel(silently: true) }
        }
    }

    /// Deep links and the menu: start, or finish what is running.
    func toggle() {
        if isRecording { finish() } else if phase != .working {
            begin(command: false, alternate: false)
            hold = .locked
        }
    }

    func stopIfRecording() { if isRecording { finish() } }

    // MARK: Recording

    private func begin(command: Bool, alternate: Bool) {
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else { return fail(MaatuError.noMicrophone) }
        guard AXIsProcessTrusted() else { return fail(MaatuError.noAccessibility) }
        learnFromLastPaste()
        self.command = command
        language = Settings.string(alternate ? "altLanguage" : "language")
        app = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        appName = NSWorkspace.shared.frontmostApplication?.localizedName ?? "the app"
        field = Settings.bool("useContext") || command ? Context.field() : nil
        // Grab the selection now, while the user starts speaking. Accessibility first; Cmd+C for apps that hide it.
        let known = field?.selected
        selection = command ? Task { if let known { known } else { await Inserter.copySelection() } } : nil
        let bundleID = app
        site = Settings.bool("detectSite") ? Task { await Context.site(bundleID: bundleID) } : nil
        sendAfter = false
        hold = .pushToTalk
        handsFree = false
        pressedAt = Date()
        do {
            try recorder.start()
            Audio.play("Tink")
            Audio.duck()
            let mode = Library.shared.modes.first { $0.id == Settings.string("modeId") }?.name
            label = command ? "Edit selection" : [Self.languageName(language), mode].compactMap { $0 }.joined(separator: " · ")
            phase = .recording(label)
            meter = Task {
                while !Task.isCancelled {
                    LevelMeter.shared.level = recorder.level
                    try? await Task.sleep(for: .milliseconds(100))
                }
            }
        } catch {
            fail(error)
        }
    }

    func cancel(silently: Bool = false) {
        guard isRecording else { return }
        meter?.cancel()
        _ = recorder.stop()
        Audio.restore()
        if !silently { Audio.play("Funk") }
        phase = .idle
    }

    private func finish() {
        guard isRecording else { return }
        meter?.cancel()
        let samples = recorder.stop()
        Audio.restore()
        Audio.play("Pop")
        // Under 0.3 s is an accidental tap, not speech.
        guard Double(samples.count) > Recorder.sampleRate * 0.3 else { return phase = .idle }
        phase = .working
        let startedAt = pressedAt
        Task {
            do {
                let selected = await selection?.value
                if command, selected == nil { throw MaatuError.nothingSelected }
                var fields = [
                    "language": language,
                    "cleanup": Settings.string("cleanup"),
                    "device": "mac",
                    "history": Settings.bool("historyOn") ? "on" : "off",
                    "mode": command ? "command" : "dictate",
                    "audio_ms": String(Int(Double(samples.count) / Recorder.sampleRate * 1000)),
                ]
                fields["app"] = app
                fields["site"] = await site?.value
                fields["selected_text"] = selected ?? (Settings.bool("useContext") ? field?.selected : nil)
                if Settings.bool("useContext") {
                    fields["context_field"] = field?.text
                    fields["context_clipboard"] = Context.recentClipboard(since: startedAt)
                }
                let modeId = Settings.string("modeId")
                if !modeId.isEmpty, !command { fields["mode_id"] = modeId }
                lastRequest = (samples, fields)
                try await deliver(samples: samples, fields: fields)
            } catch {
                fail(error)
            }
        }
    }

    /// Sends the last recording again after a failure.
    func retry() {
        guard let request = lastRequest, phase != .working, !isRecording else { return fail(MaatuError.nothingToRetry) }
        held = nil
        phase = .working
        Task {
            do { try await deliver(samples: request.samples, fields: request.fields) } catch { fail(error) }
        }
    }

    /// Drops a failed recording without sending it.
    func discard() {
        lastRequest = nil
        canRetry = false
        held = nil
        if case .failed = phase { phase = .idle }
    }

    /// Pastes the untouched transcript of the last dictation, for when cleanup went too far.
    func pasteRaw() {
        guard let raw = lastResult?.raw, !raw.isEmpty else { return }
        Task { await Inserter.insert(raw) }
    }

    /// Undoes the last paste in the focused app and puts the raw transcript there instead.
    func replaceWithRaw() {
        guard let raw = lastResult?.raw, !raw.isEmpty else { return }
        Task {
            Inserter.undo()
            try? await Task.sleep(for: .milliseconds(150))
            await Inserter.insert(raw)
        }
    }

    private func deliver(samples: [Float], fields: [String: String]) async throws {
        canRetry = true
        let result = try await transcribe(samples, fields: fields)
        lastResult = result
        canRetry = false
        lastRequest = nil
        held = nil
        guard !result.text.isEmpty else { return phase = .idle }
        await Inserter.insert(result.text)
        if let element = Context.focusedElement(), fields["mode"] == "dictate" { pasted = (element, result.text) }
        if sendAfter || Settings.bool("autoSend") { Inserter.pressReturn() }
        // The app in front now, which is where the text went: the user may have switched while it was being written.
        let destination = NSWorkspace.shared.frontmostApplication?.localizedName ?? appName
        lastDelivery = Delivery(text: result.text, raw: result.raw, app: destination, date: Date(), language: result.language)
        // The postmark: where the text went, for just long enough to read.
        phase = .delivered(destination)
        Task {
            try? await Task.sleep(for: .milliseconds(1400))
            if phase == .delivered(destination) { phase = .idle }
        }
    }

    private func transcribe(_ samples: [Float], fields: [String: String]) async throws -> DictateResult {
        let selected = fields["mode"] == "command" ? fields["selected_text"] : nil
        if Settings.bool("privateMode") { return try await transcribeLocally(samples, selected: selected) }
        do {
            return try await Gateway.current().dictate(wav: Recorder.wav(samples), fields: fields)
        } catch MaatuError.offline {
            // No network: fall back to the on-device model if it has been downloaded.
            return try await transcribeLocally(samples, selected: selected)
        }
    }

    private func transcribeLocally(_ samples: [Float], selected: String?) async throws -> DictateResult {
        let local = try await LocalSpeech.shared.transcribe(samples, language: language)
        var text = local.text
        if let selected {
            guard Settings.bool("ollamaCleanup"), let edited = await Ollama.edit(selected: selected, instruction: local.text) else {
                throw MaatuError.local("Command Mode on-device needs Ollama cleanup turned on and running")
            }
            text = edited
        } else if Settings.bool("ollamaCleanup"), Settings.string("cleanup") != "off" {
            text = await Ollama.cleanup(local.text)
        }
        return DictateResult(raw: local.text, text: text, language: local.language, provider: "on-device")
    }

    // MARK: Learning

    /// If the user fixed a word or two in the last pasted text, teach those spellings to the dictionary.
    private func learnFromLastPaste() {
        guard let last = pasted else { return }
        pasted = nil
        guard Settings.bool("learnCorrections"), let value = Context.value(of: last.element), !value.contains(last.text) else { return }
        guard let corrected = Self.correction(of: last.text, in: value) else { return }
        Task { _ = try? await Gateway.current().object("POST", "dictionary/learn", body: ["original": last.text, "corrected": corrected]) }
    }

    /// Finds the user's corrected version of `pasted` inside the field's current text.
    /// Nil when the text is unchanged, gone, or rewritten rather than corrected.
    nonisolated static func correction(of pasted: String, in value: String) -> String? {
        let original = pasted.split(whereSeparator: \.isWhitespace).map(String.init)
        let current = value.split(whereSeparator: \.isWhitespace).map(String.init)
        guard (2...60).contains(original.count), current.count >= original.count, current.count < 2000 else { return nil }
        // The stretch of the field that differs least from what was pasted is the corrected version of it.
        var best = (differences: Int.max, start: 0)
        for start in 0...(current.count - original.count) {
            let differences = zip(original, current[start...]).filter { $0.lowercased() != $1.lowercased() }.count
            if differences < best.differences { best = (differences, start) }
        }
        guard (1...3).contains(best.differences) else { return nil }
        return current[best.start..<(best.start + original.count)].joined(separator: " ")
    }

    private func fail(_ error: Error) {
        meter?.cancel()
        Diagnostics.log(error.localizedDescription)
        Audio.restore()
        let message = error.localizedDescription
        // A recording that can be sent again stays held until the user retries or discards it.
        if lastRequest != nil { held = message }
        phase = .failed(message)
        Task {
            try? await Task.sleep(for: .seconds(6))
            if phase == .failed(message) { phase = .idle }
        }
    }
}
