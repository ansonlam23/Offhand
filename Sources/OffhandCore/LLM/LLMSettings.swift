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

    public static func setModel(_ model: String, for kind: ProviderKind) {
        Settings.defaults.set(model.trimmingCharacters(in: .whitespaces), forKey: "llm.model.\(kind.rawValue)")
    }

    public static var ollamaURL: String {
        get {
            Settings.defaults.string(forKey: "llm.ollamaURL") ?? "http://localhost:11434"
        }
        set {
            Settings.defaults.set(newValue.trimmingCharacters(in: .whitespaces), forKey: "llm.ollamaURL")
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
