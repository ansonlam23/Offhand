import Foundation

public struct HTTPError: LocalizedError {
    public let service: String
    public let status: Int
    public let body: String

    public var errorDescription: String? {
        var detail = body
        if let data = body.data(using: .utf8), let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let error = object["error"] as? [String: Any], let message = error["message"] as? String {
                detail = message
            } else if let message = object["error"] as? String {
                detail = message
            }
        }
        switch status {
        case 401, 403:
            return "\(service) rejected the API key (\(status)): \(detail)"
        case 404:
            return "\(service) says not found (404): \(detail)"
        case 429:
            return "\(service) is rate limiting you (429): \(detail)"
        default:
            return "\(service) returned \(status): \(String(detail.prefix(400)))"
        }
    }

    /// Mentions tools, so the model may simply not support tool calling.
    var mentionsTools: Bool {
        (status == 400 || status == 404 || status == 422) && body.lowercased().contains("tool")
    }

    var mentionsSchema: Bool {
        status == 400 && (body.contains("output_config") || body.lowercased().contains("schema"))
    }
}

enum HTTP {
    static func json(_ method: String, _ url: URL, service: String, headers: [String: String] = [:],
                     body: [String: Any]? = nil, timeout: TimeInterval = 180,
                     log: (ProviderKind, String)? = nil) async throws -> [String: Any] {
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.timeoutInterval = timeout
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (name, value) in headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }

        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw LLMError.network("Couldn't reach \(service) at \(url.host ?? url.absoluteString): \(error.localizedDescription)")
        }
        if let log {
            LLMLog.raw(log.0, log.1, response: data)
        }

        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(status) else {
            throw HTTPError(service: service, status: status, body: String(decoding: data, as: UTF8.self))
        }
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw LLMError.badReply("\(service) sent back something that isn't JSON.")
        }
        return object
    }
}
