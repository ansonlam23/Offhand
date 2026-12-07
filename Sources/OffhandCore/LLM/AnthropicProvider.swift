import Foundation

/// Claude through the Messages API. Uses structured outputs (output_config.format) so the
/// reply is guaranteed to match the schema; newer models reject forced tool_choice anyway.
public final class AnthropicProvider: LLMProvider {
    public let kind = ProviderKind.claude
    public let model: String
    let apiKey: String
    let base = URL(string: "https://api.anthropic.com/v1")!

    public init(model: String, apiKey: String) {
        self.model = model
        self.apiKey = apiKey
    }

    var headers: [String: String] {
        var headers = ["x-api-key": apiKey, "anthropic-version": "2026-10-21"]
        if usesFallbacks {
            headers["anthropic-beta"] = "server-side-fallback-2026-07-01"
        }
        return headers
    }

    /// The bigger current models can decline a request outright; with fallbacks on, the
    /// API quietly retries on a model that will answer. Haiku has no fallback.
    var usesFallbacks: Bool {
        ["claude-opus-5", "claude-fable-5", "claude-mythos-5", "claude-sonnet-5-5"].contains { model.hasPrefix($0) }
    }

    public func complete(_ request: LLMRequest) async throws -> String {
        var body: [String: Any] = [
            "model": model,
            "max_tokens": 16000,
            "system": request.system,
            "messages": request.messages.map { ["role": $0.role.rawValue, "content": $0.content] },
            "output_config": ["format": ["type": "json_schema", "schema": request.schema]],
        ]
        if usesFallbacks {
            body["fallbacks"] = "default"
        }

        do {
            return try await send(body)
        } catch let error as HTTPError where error.mentionsSchema {
            // An older model without structured outputs: put the schema in the prompt instead.
            body["output_config"] = nil
            body["system"] = request.system + "\n\nReply with only a JSON object matching this JSON schema:\n" + MacroSchema.text(request.schema)
            return try await send(body)
        }
    }

    func send(_ body: [String: Any]) async throws -> String {
        let reply = try await HTTP.json("POST", base.appendingPathComponent("messages"), service: "Anthropic",
                                        headers: headers, body: body, log: (kind, model))
        let stop = reply["stop_reason"] as? String
        if stop == "refusal" {
            let details = reply["stop_details"] as? [String: Any]
            throw LLMError.refused((details?["explanation"] as? String) ?? "no reason given")
        }
        let blocks = (reply["content"] as? [[String: Any]]) ?? []
        guard let text = blocks.first(where: { $0["type"] as? String == "text" })?["text"] as? String else {
            throw LLMError.badReply("Claude's reply had no text in it.")
        }
        if stop == "max_tokens" {
            throw LLMError.badReply("Claude ran out of room before finishing the macro.")
        }
        return text
    }

    public func testConnection() async throws -> String {
        let info = try await HTTP.json("GET", base.appendingPathComponent("models/\(model)"), service: "Anthropic", headers: headers, timeout: 20)
        let name = (info["display_name"] as? String) ?? model
        return "The key works and \(name) is available."
    }
}
