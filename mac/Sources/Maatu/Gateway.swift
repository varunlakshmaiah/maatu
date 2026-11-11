import Foundation

struct DictateResult: Decodable {
    let raw: String
    let text: String
    let language: String
    let provider: String
}

/// Client for the Maatu Worker.
struct Gateway {
    let baseURL: URL
    let token: String

    static func current() throws -> Gateway {
        let endpoint = Settings.string("endpoint").trimmingCharacters(in: .whitespaces)
        let token = Settings.token
        guard !token.isEmpty, let url = URL(string: endpoint), url.scheme == "https" || url.host == "localhost" else {
            throw MaatuError.notConfigured
        }
        return Gateway(baseURL: url, token: token)
    }

    func dictate(wav: Data, fields: [String: String]) async throws -> DictateResult {
        let boundary = "maatu-\(UUID().uuidString)"
        var body = Data()
        for (name, value) in fields {
            body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"\(name)\"\r\n\r\n\(value)\r\n".utf8))
        }
        body.append(Data("--\(boundary)\r\nContent-Disposition: form-data; name=\"audio\"; filename=\"audio.wav\"\r\nContent-Type: audio/wav\r\n\r\n".utf8))
        body.append(wav)
        body.append(Data("\r\n--\(boundary)--\r\n".utf8))
        let data = try await send("POST", "dictate", body: body, contentType: "multipart/form-data; boundary=\(boundary)")
        return try JSONDecoder().decode(DictateResult.self, from: data)
    }

    /// JSON routes: dictionary, snippets, app-styles, history.
    @discardableResult
    func json(_ method: String, _ path: String, body: [String: String]? = nil) async throws -> [[String: Any]] {
        let payload = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        let data = try await send(method, path, body: payload, contentType: "application/json")
        return (try? JSONSerialization.jsonObject(with: data)) as? [[String: Any]] ?? []
    }

    /// JSON routes that answer with a single object: settings, stats, one meeting, summarize.
    func object(_ method: String, _ path: String, body: [String: String]? = nil) async throws -> [String: Any] {
        let payload = try body.map { try JSONSerialization.data(withJSONObject: $0) }
        let data = try await send(method, path, body: payload, contentType: "application/json")
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] ?? [:]
    }

    private func send(_ method: String, _ path: String, body: Data?, contentType: String) async throws -> Data {
        guard let url = URL(string: path, relativeTo: baseURL.appendingPathComponent("")) else { throw MaatuError.notConfigured }
        var request = URLRequest(url: url, timeoutInterval: 90)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue(contentType, forHTTPHeaderField: "Content-Type") }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard status < 300 else {
                let message = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["error"] as? String
                throw MaatuError.gateway(status, message ?? "request failed")
            }
            return data
        } catch let error as URLError {
            let offline: [URLError.Code] = [.notConnectedToInternet, .networkConnectionLost, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .timedOut, .dataNotAllowed]
            throw offline.contains(error.code) ? MaatuError.offline : MaatuError.gateway(0, error.localizedDescription)
        }
    }
}
