import SwiftUI
import OffhandCore

@MainActor
final class SettingsModel: ObservableObject {
    @Published var provider: ProviderKind {
        didSet {
            LLMSettings.provider = provider
            load()
        }
    }
    @Published var model = ""
    @Published var key = ""
    @Published var ollamaURL = LLMSettings.ollamaURL
    @Published var status = ""
    @Published var statusIsError = false
    @Published var testing = false
    /// Whether the Keychain already has a key, without ever showing it.
    @Published var hasSavedKey = false

    init() {
        provider = LLMSettings.provider
        load()
    }

    func load() {
        model = LLMSettings.model(for: provider)
        key = ""
        hasSavedKey = Keychain.read(provider.rawValue) != nil
        status = ""
    }

    func save() {
        LLMSettings.setModel(model, for: provider)
        LLMSettings.ollamaURL = ollamaURL
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            do {
                try Keychain.save(trimmed, for: provider.rawValue)
                key = ""
                hasSavedKey = true
            } catch {
                show(error.localizedDescription, error: true)
            }
        }
    }

    func forgetKey() {
        Keychain.delete(provider.rawValue)
        hasSavedKey = false
        show("Removed the \(provider.displayName) key from the Keychain.", error: false)
    }

    func test() {
        save()
        if provider.needsKey && LLMSettings.apiKey(for: provider) == nil {
            show("Paste your \(provider.displayName) API key above first.", error: true)
            return
        }
        testing = true
        show("Checking…", error: false)
        Task {
            do {
                let llm = try LLMSettings.makeProvider()
                show(try await llm.testConnection(), error: false)
            } catch {
                show(error.localizedDescription, error: true)
            }
            testing = false
        }
    }

    func show(_ message: String, error: Bool) {
        status = message
        statusIsError = error
    }

    var keyHint: String {
        switch provider {
        case .claude:
            return "From platform.claude.com → API keys."
        case .openai:
            return "From platform.openai.com → API keys."
        case .openrouter:
            return "From openrouter.ai → Keys. Free models (ending in :free) cost nothing."
        case .ollama:
            return ""
        }
    }

    var modelHint: String {
        switch provider {
        case .openrouter:
            return "Any OpenRouter model id, like provider/model. Default: \(provider.defaultModel)"
        case .ollama:
            return "A model you've pulled with ollama pull. Default: \(provider.defaultModel)"
        default:
            return "Default: \(provider.defaultModel)"
        }
    }
}

struct SettingsView: View {
    @StateObject var settings = SettingsModel()

    var body: some View {
        Form {
            Picker("Provider", selection: $settings.provider) {
                ForEach(ProviderKind.allCases) { kind in
                    Text(kind.displayName).tag(kind)
                }
            }

            VStack(alignment: .leading, spacing: 4) {
                TextField("Model", text: $settings.model)
                    .onSubmit { settings.save() }
                Text(settings.modelHint)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            if settings.provider == .ollama {
                TextField("Ollama address", text: $settings.ollamaURL)
                    .onSubmit { settings.save() }
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        SecureField("API key", text: $settings.key, prompt: keyPrompt)
                            .onSubmit { settings.save() }
                        if settings.hasSavedKey {
                            Button("Remove") { settings.forgetKey() }
                        }
                    }
                    Text(settings.keyHint + " Stored in your Keychain.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            HStack {
                Button("Test Connection") { settings.test() }
                    .disabled(settings.testing)
                Button("Save") { settings.save() }
                    .keyboardShortcut(.defaultAction)
            }

            if !settings.status.isEmpty {
                Text(settings.status)
                    .foregroundStyle(statusColor)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text("Instructions and screen contents of the target app or tab are sent to this provider when you generate or repair a macro. Every prompt and reply is logged in Offhand's logs folder.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 480)
        .onDisappear { settings.save() }
    }

    var keyPrompt: Text {
        if settings.hasSavedKey {
            return Text("Saved. Paste a new one to replace it.")
        }
        return Text("Paste your key")
    }

    var statusColor: Color {
        if settings.statusIsError {
            return .red
        }
        return .secondary
    }
}
