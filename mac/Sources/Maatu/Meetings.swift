import AVFoundation
import ScreenCaptureKit

/// Captures what the Mac is playing (the other side of a call) as 16 kHz mono floats. Needs Screen Recording permission.
final class SystemAudio: NSObject, SCStreamOutput, SCStreamDelegate {
    private var stream: SCStream?
    private let lock = NSLock()
    private var samples: [Float] = []

    func start() async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first else { throw MaatuError.local("No display to capture audio from") }
        let config = SCStreamConfiguration()
        config.capturesAudio = true
        config.excludesCurrentProcessAudio = true
        config.sampleRate = Int(Recorder.sampleRate)
        config.channelCount = 1
        // Video is required by the API but unused: keep it as small and slow as allowed.
        config.width = 2
        config.height = 2
        config.minimumFrameInterval = CMTime(value: 1, timescale: 1)
        let stream = SCStream(filter: SCContentFilter(display: display, excludingWindows: []), configuration: config, delegate: self)
        try stream.addStreamOutput(self, type: .audio, sampleHandlerQueue: DispatchQueue(label: "maatu.system-audio"))
        try await stream.startCapture()
        self.stream = stream
    }

    func stop() async {
        try? await stream?.stopCapture()
        stream = nil
    }

    func drain() -> [Float] {
        lock.withLock {
            defer { samples = [] }
            return samples
        }
    }

    func stream(_ stream: SCStream, didOutputSampleBuffer buffer: CMSampleBuffer, of type: SCStreamOutputType) {
        guard type == .audio else { return }
        try? buffer.withAudioBufferList { list, _ in
            guard let first = list.first, let data = first.mData else { return }
            let floats = UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: Int(first.mDataByteSize) / MemoryLayout<Float>.size)
            lock.withLock { samples.append(contentsOf: floats) }
        }
    }
}

/// Records a meeting as two streams, "Me" (microphone) and "Them" (system audio), transcribed in pieces while it runs.
/// Only text is kept. The summary is written by the gateway when the meeting ends.
@MainActor
final class Meetings: ObservableObject {
    static let shared = Meetings()
    // Long enough for whole sentences, short enough that the transcript feels live.
    private static let chunkSeconds = 20.0

    @Published var title = ""
    @Published var notes = ""
    @Published var template = "summary"
    @Published private(set) var recording = false
    @Published private(set) var lines: [String] = []
    @Published var summary = ""
    @Published private(set) var status = ""
    @Published private(set) var past: [[String: Any]] = []

    private let microphone = Recorder()
    private let system = SystemAudio()
    private var loop: Task<Void, Never>?

    func start() {
        guard !recording else { return }
        lines = []
        summary = ""
        if title.isEmpty { title = "Meeting \(Date().formatted(date: .abbreviated, time: .shortened))" }
        Task {
            do {
                try microphone.start()
            } catch {
                return status = error.localizedDescription
            }
            do {
                try await system.start()
                status = "Recording"
            } catch {
                // Still useful for in-person meetings and your own side of a call.
                status = "Recording the microphone only. Allow Maatu under Privacy › Screen & System Audio Recording to capture the other side."
            }
            recording = true
            loop = Task {
                while !Task.isCancelled {
                    try? await Task.sleep(for: .seconds(Self.chunkSeconds))
                    if Task.isCancelled { break }
                    await transcribe(me: microphone.drain(), them: system.drain())
                }
            }
        }
    }

    func stop() {
        guard recording else { return }
        recording = false
        loop?.cancel()
        Task {
            let me = microphone.stop()
            let them = system.drain()
            await system.stop()
            status = "Finishing the transcript…"
            await transcribe(me: me, them: them)
            await summarize()
            await save()
        }
    }

    private func transcribe(me: [Float], them: [Float]) async {
        for (speaker, samples) in [("Me", me), ("Them", them)] {
            // Skip pieces that are too short or silent: Whisper invents words for silence.
            guard Double(samples.count) > Recorder.sampleRate, loudness(samples) > 0.003 else { continue }
            do {
                let fields = ["language": Settings.string("language"), "cleanup": "light", "history": "off", "device": "mac-meeting"]
                let text = try await Gateway.current().dictate(wav: Recorder.wav(samples), fields: fields).text
                if !text.isEmpty { lines.append("\(speaker): \(text)") }
            } catch {
                status = "A piece of the transcript failed: \(error.localizedDescription)"
            }
        }
    }

    private func loudness(_ samples: [Float]) -> Float {
        (samples.reduce(0) { $0 + $1 * $1 } / Float(max(1, samples.count))).squareRoot()
    }

    func summarize() async {
        guard !lines.isEmpty else { return status = "Nothing was said." }
        status = "Writing the summary…"
        do {
            // "custom" sends the user's own instructions in place of a built-in template name.
            let custom = Settings.string("meetingTemplate")
            let body = ["transcript": lines.joined(separator: "\n"), "notes": notes, "template": template == "custom" && !custom.isEmpty ? custom : template]
            summary = try await Gateway.current().object("POST", "summarize", body: body)["summary"] as? String ?? ""
            status = "Done"
        } catch {
            status = "Summary failed: \(error.localizedDescription). The transcript is kept; try Regenerate."
        }
    }

    private func save() async {
        guard !lines.isEmpty else { return }
        _ = try? await Gateway.current().object("POST", "meetings", body: ["title": title, "transcript": lines.joined(separator: "\n"), "summary": summary])
        await loadPast()
    }

    /// The meeting as a Markdown document: title, summary, then the transcript.
    var markdown: String {
        "# \(title)\n\n\(summary)\n\n## Transcript\n\n\(lines.joined(separator: "\n\n"))\n"
    }

    func loadPast() async {
        past = ((try? await Gateway.current().json("GET", "meetings")) ?? []).reversed()
    }

    func open(id: Int) async {
        guard !recording, let meeting = try? await Gateway.current().object("GET", "meetings/\(id)") else { return }
        title = meeting["title"] as? String ?? ""
        summary = meeting["summary"] as? String ?? ""
        lines = (meeting["transcript"] as? String ?? "").components(separatedBy: "\n")
        status = meeting["created_at"] as? String ?? ""
    }

    func delete(id: Int) async {
        _ = try? await Gateway.current().object("DELETE", "meetings/\(id)")
        await loadPast()
    }
}

/// Transcribes an audio file through the gateway, a minute at a time.
@MainActor
final class FileTranscription: ObservableObject {
    static let shared = FileTranscription()
    @Published var text = ""
    @Published private(set) var status = "Choose a file from the menu bar › Transcribe File…"

    func run(url: URL) {
        text = ""
        status = "Reading \(url.lastPathComponent)…"
        Task {
            do {
                let samples = try await Task.detached { try Recorder.decode(file: url) }.value
                let chunk = Int(Recorder.sampleRate * 60)
                let total = max(1, Int((Double(samples.count) / Double(chunk)).rounded(.up)))
                var parts: [String] = []
                for index in 0..<total {
                    status = "Transcribing part \(index + 1) of \(total)…"
                    let piece = Array(samples[(index * chunk)..<min(samples.count, (index + 1) * chunk)])
                    let fields = ["language": Settings.string("language"), "cleanup": Settings.string("cleanup"), "history": "off", "device": "mac-file"]
                    parts.append(try await Gateway.current().dictate(wav: Recorder.wav(piece), fields: fields).text)
                    text = parts.joined(separator: " ")
                }
                status = "Done: \(url.lastPathComponent)"
            } catch {
                status = error.localizedDescription
            }
        }
    }
}
