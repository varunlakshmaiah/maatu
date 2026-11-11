import Foundation
import Security

/// Client settings live on the device (plan §7). The token lives in the Keychain, everything else in UserDefaults.
enum Settings {
    static let defaults: [String: Any] = [
        "endpoint": "",
        "dictateKey": HotKey.rightOption.rawValue,
        "commandKey": HotKey.rightCommand.rawValue,
        "language": "auto",
        "altLanguage": "kn",
        "cleanup": "full",
        "historyOn": true,
        "privateMode": false,
        "ollamaCleanup": false,
        "ollamaModel": "qwen3.5:4b",
        "localModel": "openai_whisper-large-v3-v20240930_turbo_632MB",
    ]

    static func register() { UserDefaults.standard.register(defaults: defaults) }
    static func string(_ key: String) -> String { UserDefaults.standard.string(forKey: key) ?? "" }
    static func bool(_ key: String) -> Bool { UserDefaults.standard.bool(forKey: key) }

    private static let tokenQuery: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword,
        kSecAttrService as String: "app.maatu",
        kSecAttrAccount as String: "gateway-token",
    ]

    static var token: String {
        get {
            var query = tokenQuery
            query[kSecReturnData as String] = true
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else { return "" }
            return String(decoding: data, as: UTF8.self)
        }
        set {
            SecItemDelete(tokenQuery as CFDictionary)
            guard !newValue.isEmpty else { return }
            var query = tokenQuery
            query[kSecValueData as String] = Data(newValue.utf8)
            SecItemAdd(query as CFDictionary, nil)
        }
    }
}

enum MaatuError: LocalizedError {
    case notConfigured, offline, noMicrophone, noAccessibility, nothingSelected
    case gateway(Int, String)
    case local(String)

    var errorDescription: String? {
        switch self {
        case .notConfigured: "Set the endpoint URL and token in Settings"
        case .offline: "Offline: the gateway is unreachable"
        case .noMicrophone: "Microphone access is off. Allow Maatu in System Settings › Privacy › Microphone"
        case .noAccessibility: "Accessibility access is off. Allow Maatu in System Settings › Privacy › Accessibility"
        case .nothingSelected: "Command Mode needs selected text"
        case .gateway(let status, let message): "Gateway error \(status): \(message)"
        case .local(let message): message
        }
    }
}
