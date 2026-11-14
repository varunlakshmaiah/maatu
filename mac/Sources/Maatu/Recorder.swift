import AVFoundation
import CoreAudio

/// Records a microphone into memory as 16 kHz mono floats. Nothing touches disk (see CONTRIBUTING.md).
final class Recorder {
    static let sampleRate = 16_000.0
    private static let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!

    // A fresh engine per recording: an engine keeps the input device it first started with.
    private var engine = AVAudioEngine()
    private let lock = NSLock()
    private var samples: [Float] = []
    private var loudness: Float = 0

    /// How loud the microphone is right now, 0 to 1, for the level meter.
    var level: Float { lock.withLock { loudness } }

    func start() throws {
        lock.withLock { samples = []; loudness = 0 }
        engine = AVAudioEngine()
        let input = engine.inputNode
        Self.select(deviceUID: Settings.string("micUID"), on: input)
        let inputFormat = input.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, let converter = AVAudioConverter(from: inputFormat, to: Self.format) else {
            throw MaatuError.noMicrophone
        }
        input.installTap(onBus: 0, bufferSize: 4096, format: inputFormat) { [weak self] buffer, _ in
            self?.append(buffer, converter: converter, inputRate: inputFormat.sampleRate)
        }
        engine.prepare()
        try engine.start()
    }

    func stop() -> [Float] {
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        return drain()
    }

    /// Takes what has been recorded so far and keeps recording. Used for meetings, which upload in pieces.
    func drain() -> [Float] {
        lock.withLock {
            defer { samples = [] }
            return samples
        }
    }

    private func append(_ buffer: AVAudioPCMBuffer, converter: AVAudioConverter, inputRate: Double) {
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * Self.sampleRate / inputRate) + 64
        guard let out = AVAudioPCMBuffer(pcmFormat: Self.format, frameCapacity: capacity) else { return }
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed {
                status.pointee = .noDataNow
                return nil
            }
            fed = true
            status.pointee = .haveData
            return buffer
        }
        guard error == nil, let channel = out.floatChannelData?[0] else { return }
        let chunk = UnsafeBufferPointer(start: channel, count: Int(out.frameLength))
        let power = chunk.reduce(Float(0)) { $0 + $1 * $1 } / Float(max(1, chunk.count))
        lock.withLock {
            samples.append(contentsOf: chunk)
            // Speech sits around 0.02–0.2 RMS; scale that range to fill the meter.
            loudness = min(1, power.squareRoot() * 6)
        }
    }

    // MARK: Devices

    static func inputDevices() -> [(uid: String, name: String)] {
        AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external], mediaType: .audio, position: .unspecified)
            .devices.map { ($0.uniqueID, $0.localizedName) }
    }

    /// Points the engine at a specific microphone. An unknown or empty UID leaves the system default.
    private static func select(deviceUID: String, on input: AVAudioInputNode) {
        guard !deviceUID.isEmpty, let unit = input.audioUnit else { return }
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyTranslateUIDToDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uid = deviceUID as CFString
        var device = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let found = withUnsafePointer(to: &uid) {
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, UInt32(MemoryLayout<CFString>.size), $0, &size, &device)
        }
        guard found == noErr, device != 0 else { return }
        AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &device, size)
    }

    // MARK: Encoding

    /// 16-bit PCM WAV, built in memory for upload.
    static func wav(_ samples: [Float]) -> Data {
        var data = Data(capacity: 44 + samples.count * 2)
        func put<T: FixedWidthInteger>(_ value: T) { withUnsafeBytes(of: value.littleEndian) { data.append(contentsOf: $0) } }
        let bytes = UInt32(samples.count * 2)
        data.append(contentsOf: Array("RIFF".utf8)); put(36 + bytes)
        data.append(contentsOf: Array("WAVEfmt ".utf8)); put(UInt32(16)); put(UInt16(1)); put(UInt16(1))
        put(UInt32(sampleRate)); put(UInt32(sampleRate) * 2); put(UInt16(2)); put(UInt16(16))
        data.append(contentsOf: Array("data".utf8)); put(bytes)
        for sample in samples { put(Int16(max(-1, min(1, sample)) * 32767)) }
        return data
    }

    /// Decodes an audio file to 16 kHz mono floats, for file transcription.
    static func decode(file url: URL) throws -> [Float] {
        let file = try AVAudioFile(forReading: url)
        let source = file.processingFormat
        guard file.length > 0,
              let input = AVAudioPCMBuffer(pcmFormat: source, frameCapacity: AVAudioFrameCount(file.length)),
              let converter = AVAudioConverter(from: source, to: format),
              let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(Double(file.length) * sampleRate / source.sampleRate) + 1024)
        else { throw MaatuError.local("Could not read that audio file") }
        try file.read(into: input)
        var fed = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if fed {
                status.pointee = .endOfStream
                return nil
            }
            fed = true
            status.pointee = .haveData
            return input
        }
        if let error { throw error }
        guard let channel = out.floatChannelData?[0] else { return [] }
        return Array(UnsafeBufferPointer(start: channel, count: Int(out.frameLength)))
    }
}
