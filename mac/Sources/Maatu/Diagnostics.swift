import AppKit
import AVFoundation
import ApplicationServices

/// Recent errors and the app's state, for reporting a problem. Never contains the token or any dictated text.
enum Diagnostics {
    private static let lock = NSLock()
    private static var lines: [String] = []

    static func log(_ message: String) {
        lock.withLock {
            lines.append("\(Date().formatted(date: .omitted, time: .standard))  \(message)")
            if lines.count > 50 { lines.removeFirst(lines.count - 50) }
        }
    }

    @MainActor
    static func copy() {
        let defaults = UserDefaults.standard
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "?"
        let report = """
        Maatu \(version) on macOS \(ProcessInfo.processInfo.operatingSystemVersionString)
        Microphone allowed: \(AVCaptureDevice.authorizationStatus(for: .audio) == .authorized)
        Accessibility allowed: \(AXIsProcessTrusted())
        Endpoint set: \(!Settings.string("endpoint").isEmpty), token set: \(!Settings.token.isEmpty)
        Language: \(Settings.string("language")), cleanup: \(Settings.string("cleanup")), private mode: \(Settings.bool("privateMode"))
        Dictate key: \(defaults.integer(forKey: "dictateKey")), command key: \(defaults.integer(forKey: "commandKey")), mode: \(Settings.string("modeId").isEmpty ? "automatic" : Settings.string("modeId"))
        Context: \(Settings.bool("useContext")), site detection: \(Settings.bool("detectSite")), learning: \(Settings.bool("learnCorrections")), typing: \(Settings.bool("typeInsteadOfPaste"))

        Recent errors:
        \(lock.withLock { lines.isEmpty ? "none" : lines.joined(separator: "\n") })
        """
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(report, forType: .string)
        Context.ignoreClipboardChange()
        Indicator.shared.note("Diagnostics copied")
    }

    /// `Maatu --self-test`: checks the pure logic and prints one line per check. Full Xcode is not needed to run it.
    static func selfTest() -> Bool {
        var passed = true
        func check(_ name: String, _ ok: Bool) {
            print("\(ok ? "ok  " : "FAIL")  \(name)")
            passed = passed && ok
        }

        let wav = Recorder.wav([0, 1, -1, 0.5])
        check("WAV is 44-byte header plus two bytes a sample", wav.count == 52)
        check("WAV starts RIFF…WAVE", String(decoding: wav.prefix(4), as: UTF8.self) == "RIFF" && String(decoding: wav[8..<12], as: UTF8.self) == "WAVE")
        check("WAV says 16 kHz", wav.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 24, as: UInt32.self) } == 16_000)
        check("WAV clamps loud samples", wav.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: 46, as: Int16.self) } == 32767)

        let pasted = "talk to Akila about the launch"
        check("learning finds a one-word correction", Dictation.correction(of: pasted, in: "Hi. talk to Akhila about the launch today") == "talk to Akhila about the launch")
        check("learning ignores unchanged text", Dictation.correction(of: pasted, in: "Hi. \(pasted) today") == nil)
        check("learning ignores a rewrite", Dictation.correction(of: pasted, in: "something else entirely was written in this field instead") == nil)
        check("learning ignores a cleared field", Dictation.correction(of: pasted, in: "") == nil)
        MainActor.assumeIsolated {
            // The argument domain outranks saved preferences and is never written, so the user's own keys stay as they are.
            UserDefaults.standard.setVolatileDomain(["dictateKey": HotKey.rightOption.rawValue, "commandKey": HotKey.rightCommand.rawValue, "cycleKey": HotKey.none.rawValue], forName: UserDefaults.argumentDomain)
            let keys = HotKeyMonitor()
            var seen: [String] = []
            keys.onDown = { key, shift in seen.append("down \(key.label)\(shift ? " +shift" : "")") }
            keys.onUp = { control in seen.append(control ? "up +control" : "up") }
            keys.onChord = { seen.append("chord") }
            keys.onEscape = { seen.append("escape") }
            func event(_ type: NSEvent.EventType, _ code: Int, _ flags: NSEvent.ModifierFlags = []) -> NSEvent {
                NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                 characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(code))!
            }
            func after(_ steps: () -> Void) -> [String] { seen = []; steps(); return seen }

            check("keys: hold and release Right Option", after {
                keys.handle(event(.flagsChanged, 61, .option)); keys.handle(event(.flagsChanged, 61))
            } == ["down Right Option", "up"])
            check("keys: Shift held picks the second language", after {
                keys.handle(event(.flagsChanged, 56, .shift)); keys.handle(event(.flagsChanged, 61, [.shift, .option])); keys.handle(event(.flagsChanged, 61, .shift))
            } == ["down Right Option +shift", "up"])
            check("keys: Control at release asks to send", after {
                keys.handle(event(.flagsChanged, 61, .option)); keys.handle(event(.flagsChanged, 59, [.option, .control])); keys.handle(event(.flagsChanged, 61, .control))
            } == ["down Right Option", "up +control"])
            check("keys: Left Option does nothing", after { keys.handle(event(.flagsChanged, 58, .option)); keys.handle(event(.flagsChanged, 58)) }.isEmpty)
            check("keys: Right Command + C is a shortcut", after {
                keys.handle(event(.flagsChanged, 54, .command)); keys.pressed(8); keys.handle(event(.flagsChanged, 54))
            } == ["down Right Command", "chord", "up"])
            check("keys: typing with no key held is not a shortcut", after { keys.pressed(8) }.isEmpty)
            check("keys: Esc cancels", after { keys.pressed(53) } == ["escape"])
            // An event made in this process stands in for the Cmd+C and Cmd+V that Maatu presses itself.
            check("keys: Maatu's own key presses are ignored", after {
                keys.handle(event(.flagsChanged, 54, .command)); keys.handleKey(event(.keyDown, 8, .command)); keys.handle(event(.flagsChanged, 54))
            } == ["down Right Command", "up"])
        }
        return passed
    }
}
