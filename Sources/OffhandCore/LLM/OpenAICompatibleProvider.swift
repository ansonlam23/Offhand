import Foundation

/// OpenAI's Chat Completions API, which OpenRouter also speaks. The two differ only in
/// base URL, key, a couple of headers, and how "test connection" checks the model.
public final class OpenAICompatibleProvider: LLMProvider {
    public let kind: ProviderKind
    public let model: String
    let base: URL
    let apiKey: String
    let extraHeaders: [String: String]
    let extraBody: [String: Any]

    init(kind: ProviderKind, model: String, base: URL, apiKey: String, extraHeaders: [String: String] = [:], extraBody: [String: Any] = [:]) {
        self.kind = kind
        self.model = model
        self.base = base
        self.apiKey = apiKey
        self.extraHeaders = extraHeaders
        self.extraBody = extraBody
    }

    public static func openAI(model: String, apiKey: String) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(kind: .openai, model: model, base: URL(string: "https://api.openai.com/v1")!, apiKey: apiKey)
    }

    public static func openRouter(model: String, apiKey: String) -> OpenAICompatibleProvider {
        OpenAICompatibleProvider(
            kind: .openrouter, model: model, base: URL(string: "https://openrouter.ai/api/v1")!, apiKey: apiKey,
            extraHeaders: ["HTTP-Referer": "https://github.com/ansonlam23/Offhand", "X-Title": "Offhand"],
            // Free models think at length by default, which makes a macro take minutes.
            extraBody: ["reasoning": ["effort": "low"]]
        )
    }

    var service: String {
        kind.displayName
    }

    var headers: [String: String] {
        var headers = extraHeaders
        headers["Authorization"] = "Bearer \(apiKey)"
        return headers
    }

    public func complete(_ request: LLMRequest) async throws -> String {
        var messages: [[String: Any]] = [["role": "system", "content": request.system]]
        messages += request.messages.map { ["role": $0.role.rawValue, "content": $0.content] }

        var body = extraBody
        body["model"] = model
        body["messages"] = messages
        body["tools"] = [[
            "type": "function",
            "function": ["name": request.toolName, "description": request.toolDescription, "parameters": request.schema],
        ]]
        body["tool_choice"] = ["type": "function", "function": ["name": request.toolName]]

        do {
            return try await send(body)
        } catch let error as HTTPError where error.mentionsTools {
            // Plenty of OpenRouter models can't call tools. Ask for plain JSON instead;
            // the caller validates it and retries once if it's off.
            body["tools"] = nil
            body["tool_choice"] = nil
            messages[0]["content"] = request.system + "\n\nReply with only a JSON object (no prose, no code fences) matching this JSON schema:\n" + MacroSchema.text(request.schema)
            body["messages"] = messages
            return try await send(body)
        }
    }

    func send(_ body: [String: Any]) async throws -> String {
        let reply = try await HTTP.json("POST", base.appendingPathComponent("chat/completions"), service: service,
                                        headers: headers, body: body, timeout: 300, log: (kind, model))
        // OpenRouter reports upstream failures inside a 200.
        if let error = reply["error"] as? [String: Any] {
            throw LLMError.badReply("\(service) error: \((error["message"] as? String) ?? "unknown")")
        }
        guard let choice = (reply["choices"] as? [[String: Any]])?.first,
              let message = choice["message"] as? [String: Any] else {
            throw LLMError.badReply("\(service) sent a reply with no message in it.")
        }
        if let calls = message["tool_calls"] as? [[String: Any]],
           let function = calls.first?["function"] as? [String: Any],
           let arguments = function["arguments"] as? String {
            return arguments
        }
        if let content = message["content"] as? String, !content.isEmpty {
            return content
        }
        if choice["finish_reason"] as? String == "length" {
            throw LLMError.badReply("\(model) ran out of room before finishing.")
        }
        throw LLMError.badReply("\(model) sent an empty reply.")
    }

    public func testConnection() async throws -> String {
        if kind == .openrouter {
            // /key checks the key; the model's endpoints page checks the model exists.
            _ = try await HTTP.json("GET", base.appendingPathComponent("key"), service: service, headers: headers, timeout: 20)
            let endpoints = try await HTTP.json("GET", base.appendingPathComponent("models/\(model)/endpoints"), service: service, headers: headers, timeout: 20)
            let data = endpoints["data"] as? [String: Any]
            let count = (data?["endpoints"] as? [Any])?.count ?? 0
            if count == 0 {
                return "The key works, but no provider is serving \(model) right now."
            }
            return "The key works and \(model) is available."
        }
        _ = try await HTTP.json("GET", base.appendingPathComponent("models/\(model)"), service: service, headers: headers, timeout: 20)
        return "The key works and \(model) is available."
    }
}
