import Foundation
import Security

/// Client settings live on the device. The token lives in the Keychain, everything else in UserDefaults.
enum Settings {
    static let defaults: [String: Any] = [
        "endpoint": "",
        "dictateKey": HotKey.rightOption.rawValue,
        "commandKey": HotKey.rightCommand.rawValue,
        "language": "auto",
        "cleanup": "full",
        "historyOn": true,
        "privateMode": false,
        "ollamaCleanup": false,
        "ollamaModel": "qwen3.5:4b",
        "localModel": "openai_whisper-large-v3-v20240930_turbo_632MB",
        "micUID": "", // empty = system default
        "sounds": true,
        "lowerVolume": false,
        "autoSend": false,
        "useContext": true,
        "detectSite": true,
        "learnCorrections": true,
        "modeId": "", // empty = let the gateway pick by app and site
        "cycleKey": HotKey.none.rawValue,
        "mouseButton": 0, // 0 = off; 2 = middle, 3 and 4 = side buttons
        "typeInsteadOfPaste": false,
        "meetingTemplate": "",
    ]

    static func register() {
        UserDefaults.standard.register(defaults: defaults)
        // "Mixed" is gone: auto-detect covers speech in more than one language.
        if string("language") == "mixed" { UserDefaults.standard.set("auto", forKey: "language") }
        UserDefaults.standard.removeObject(forKey: "altLanguage")
    }
    static func string(_ key: String) -> String { UserDefaults.standard.string(forKey: key) ?? "" }
    static func bool(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }

    private static let tokenQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "app.maatu",
        kSecAttrAccount as String: "gateway-token",
    ]

    // Read once: each Keychain read can put a permission prompt on screen (always, after an ad-hoc rebuild),
    // and readiness checks ask for the token every second.
    nonisolated(unsafe) private static var cachedToken: String?

    static var token: String {
        get {
            if let cachedToken { return cachedToken }
            // A token in the environment wins, for development runs such as --snapshot.
            if let fromEnvironment = ProcessInfo.processInfo.environment["MAATU_TOKEN"], !fromEnvironment.isEmpty {
                cachedToken = fromEnvironment
                return fromEnvironment
            }
            cachedToken = readToken()
            return cachedToken ?? ""
        }
        set {
            cachedToken = newValue
            SecItemDelete(tokenQuery as CFDictionary)
            guard !newValue.isEmpty else { return }
            var query = tokenQuery
            query[kSecValueData as String] = Data(newValue.utf8)
            SecItemAdd(query as CFDictionary, nil)
        }
    }

    private static func readToken() -> String {
            var query = tokenQuery
            query[kSecReturnData as String] = true
            var item: CFTypeRef?
            let status = SecItemCopyMatching(query as CFDictionary, &item)
            // A denied or changed-signature read looks like "no token" to the user, so leave a trace of the real reason.
            if status != errSecSuccess, status != errSecItemNotFound { NSLog("Maatu: keychain read failed (%d)", status) }
            guard status == errSecSuccess, let data = item as? Data else { return "" }
            return String(decoding: data, as: UTF8.self)
    }
}

enum MaatuError: LocalizedError {
    case notConfigured, offline, noMicrophone, noAccessibility, nothingSelected, nothingToRetry
    case gateway(Int, String)
    case local(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Add your gateway address and token in Settings › Gateway"
        case .offline: "Offline: the gateway is unreachable"
        case .noMicrophone: "Microphone access is off. Allow Maatu in System Settings › Privacy › Microphone"
        case .noAccessibility: "Accessibility access is off. Allow Maatu in System Settings › Privacy › Accessibility"
        case .nothingSelected: "Command Mode needs selected text"
        case .nothingToRetry: "Nothing to retry"
        case .gateway(401, _): "The token does not match your gateway. Paste it again in Settings › Gateway"
        case .gateway(429, _): "Too many requests. Wait a minute and try again"
        case .gateway(let status, let message): "Gateway error \(status): \(message)"
        case .local(let message): message
        }
    }
}
