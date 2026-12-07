import Foundation

public enum ProviderKind: String, CaseIterable, Identifiable, Codable {
    case openrouter, claude, openai, ollama

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .openrouter:
            return "OpenRouter"
        case .claude:
            return "Claude"
        case .openai:
            return "OpenAI"
        case .ollama:
            return "Ollama"
        }
    }

    public var defaultModel: String {
        switch self {
        case .openrouter:
            return "nvidia/nemotron-3.5-super-vl:free"
        case .claude:
            return "claude-haiku-5-5"
        case .openai:
            return "gpt-5-mini"
        case .ollama:
            return "gemma3:4b"
        }
    }

    public var needsKey: Bool {
        self != .ollama
    }

    /// Environment variables offhandctl checks before the Keychain.
    public var keyVariables: [String] {
        switch self {
        case .openrouter:
            return ["OFFHAND_OPENROUTER_KEY", "OPENROUTER_API_KEY"]
        case .claude:
            return ["OFFHAND_CLAUDE_KEY", "ANTHROPIC_API_KEY"]
        case .openai:
            return ["OFFHAND_OPENAI_KEY", "OPENAI_API_KEY"]
        case .ollama:
            return []
        }
    }
}

public struct LLMMessage {
    public enum Role: String {
        case user, assistant
    }

    public var role: Role
    public var content: String

    public init(_ role: Role, _ content: String) {
        self.role = role
        self.content = content
    }
}

/// One structured request. Every provider gets the same prompt and schema; only the
/// API call differs.
public struct LLMRequest {
    public var purpose: String
    public var system: String
    public var messages: [LLMMessage]
    /// Name and description for providers that use tool calling.
    public var toolName: String
    public var toolDescription: String
    public var schema: [String: Any]
}

public enum LLMError: LocalizedError {
    case noKey(ProviderKind)
    case network(String)
    case badReply(String)
    case refused(String)
    case gaveUp(String)

    public var errorDescription: String? {
        switch self {
        case .noKey(let kind):
            return "There's no \(kind.displayName) API key yet. Add one in Offhand's Settings."
        case .network(let message), .badReply(let message):
            return message
        case .refused(let message):
            return "The model declined: \(message)"
        case .gaveUp(let reason):
            return "The model couldn't find a fix: \(reason)"
        }
    }
}

/// The only part that differs between Claude, OpenAI, OpenRouter and Ollama.
/// generateMacro and repairStep are built on top of `complete` in MacroAuthor.swift.
public protocol LLMProvider: AnyObject {
    var kind: ProviderKind { get }
    var model: String { get }
    /// Sends one request and returns the JSON text the model produced.
    func complete(_ request: LLMRequest) async throws -> String
    /// Checks the key and model without spending tokens where the API allows it.
    func testConnection() async throws -> String
}
