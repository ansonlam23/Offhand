import Foundation

/// Which provider and model to use, saved in the app's defaults. Keys are in the Keychain.
public enum LLMSettings {
    public static var provider: ProviderKind {
        get {
            ProviderKind(rawValue: Settings.defaults.string(forKey: "llm.provider") ?? "") ?? .openrouter
        }
        set {
            Settings.defaults.set(newValue.rawValue, forKey: "llm.provider")
        }
    }

    public static func model(for kind: ProviderKind) -> String {
        let saved = Settings.defaults.string(forKey: "llm.model.\(kind.rawValue)")?.trimmingCharacters(in: .whitespaces) ?? ""
        if saved.isEmpty {
            return kind.defaultModel
        }
        return saved
    }

    /// Leaving the default unsaved means a better default in a later version still applies.
    public static func setModel(_ model: String, for kind: ProviderKind) {
        let trimmed = model.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed == kind.defaultModel {
            Settings.defaults.removeObject(forKey: "llm.model.\(kind.rawValue)")
        } else {
            Settings.defaults.set(trimmed, forKey: "llm.model.\(kind.rawValue)")
        }
    }

    public static let defaultOllamaURL = "http://localhost:11434"

    public static var ollamaURL: String {
        get {
            Settings.defaults.string(forKey: "llm.ollamaURL") ?? defaultOllamaURL
        }
        set {
            let trimmed = newValue.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed == defaultOllamaURL {
                Settings.defaults.removeObject(forKey: "llm.ollamaURL")
            } else {
                Settings.defaults.set(trimmed, forKey: "llm.ollamaURL")
            }
        }
    }

    /// Environment variables first (handy for offhandctl), then the Keychain.
    public static func apiKey(for kind: ProviderKind) -> String? {
        let env = ProcessInfo.processInfo.environment
        for name in kind.keyVariables {
            if let value = env[name], !value.isEmpty {
                return value
            }
        }
        return Keychain.read(kind.rawValue)
    }

    public static func makeProvider(_ kind: ProviderKind? = nil, model: String? = nil) throws -> LLMProvider {
        let kind = kind ?? provider
        let model = model ?? self.model(for: kind)
        func key() throws -> String {
            guard let key = apiKey(for: kind) else { throw LLMError.noKey(kind) }
            return key
        }

        switch kind {
        case .ollama:
            guard let url = URL(string: ollamaURL), url.host != nil else {
                throw LLMError.badReply("The Ollama address \"\(ollamaURL)\" isn't a URL.")
            }
            return OllamaProvider(model: model, base: url)
        case .claude:
            return AnthropicProvider(model: model, apiKey: try key())
        case .openai:
            return OpenAICompatibleProvider.openAI(model: model, apiKey: try key())
        case .openrouter:
            return OpenAICompatibleProvider.openRouter(model: model, apiKey: try key())
        }
    }
}
