import Foundation

/// A local model through Ollama's /api/chat. Its "format" field takes a JSON schema and
/// constrains the output to it, which small local models need far more than tool calling.
public final class OllamaProvider: LLMProvider {
    public let kind = ProviderKind.ollama
    public let model: String
    let base: URL

    public init(model: String, base: URL) {
        self.model = model
        self.base = base
    }

    public func complete(_ request: LLMRequest) async throws -> String {
        var messages: [[String: Any]] = [["role": "system", "content": request.system]]
        messages += request.messages.map { ["role": $0.role.rawValue, "content": $0.content] }
        let body: [String: Any] = [
            "model": model,
            "messages": messages,
            "stream": false,
            "format": request.schema,
            // Ollama's default context is a few thousand tokens and it quietly drops the
            // start of anything longer, which is where the instructions are.
            "options": ["temperature": 0, "num_ctx": 16384],
        ]

        let reply: [String: Any]
        do {
            reply = try await HTTP.json("POST", base.appendingPathComponent("api/chat"), service: "Ollama", body: body, timeout: 600, log: (kind, model))
        } catch let error as LLMError {
            throw notRunning(error)
        }
        guard let message = reply["message"] as? [String: Any], let content = message["content"] as? String, !content.isEmpty else {
            throw LLMError.badReply("Ollama's reply had no content.")
        }
        return content
    }

    public func testConnection() async throws -> String {
        let tags: [String: Any]
        do {
            tags = try await HTTP.json("GET", base.appendingPathComponent("api/tags"), service: "Ollama", timeout: 10)
        } catch let error as LLMError {
            throw notRunning(error)
        }
        let names = ((tags["models"] as? [[String: Any]]) ?? []).compactMap { $0["name"] as? String }
        if names.contains(model) || names.contains(model + ":latest") {
            return "Ollama is running and has \(model)."
        }
        var installed = "none"
        if !names.isEmpty {
            installed = names.joined(separator: ", ")
        }
        throw LLMError.badReply("Ollama is running but doesn't have \(model). Run `ollama pull \(model)`. Installed: \(installed).")
    }

    func notRunning(_ error: LLMError) -> LLMError {
        if case .network = error {
            return LLMError.network("Ollama isn't answering at \(base.absoluteString). Start it with `ollama serve` (or open the Ollama app).")
        }
        return error
    }
}
