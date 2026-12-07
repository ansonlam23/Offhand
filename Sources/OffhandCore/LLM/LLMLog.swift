import Foundation

/// Every request and reply goes to logs/llm.log so you can see exactly what was asked
/// and answered, and by which provider and model. API keys are never written.
public enum LLMLog {
    private static let queue = DispatchQueue(label: "offhand.llmlog")

    public static var url: URL {
        Paths.logs.appendingPathComponent("llm.log")
    }

    /// Wraps one call to a provider so the request, reply (or error) and timing get logged.
    static func around(_ provider: LLMProvider, _ request: LLMRequest, _ call: () async throws -> String) async throws -> String {
        let started = Date()
        let header = "\(provider.kind.displayName) · \(provider.model) · \(request.purpose)"
        var prompt = "[system]\n\(request.system)\n"
        for message in request.messages {
            prompt += "\n[\(message.role.rawValue)]\n\(message.content)\n"
        }
        do {
            let reply = try await call()
            write("==== \(header) · \(seconds(since: started)) ====\n--- prompt ---\n\(prompt)\n--- reply ---\n\(reply)\n\n")
            return reply
        } catch {
            write("==== \(header) · \(seconds(since: started)) · FAILED ====\n--- prompt ---\n\(prompt)\n--- error ---\n\(error.localizedDescription)\n\n")
            throw error
        }
    }

    /// The raw API response too (finish reasons, token usage), since the reply above is
    /// only the part Offhand reads. The request is already logged as the prompt.
    static func raw(_ provider: ProviderKind, _ model: String, response: Data) {
        write("---- raw \(provider.displayName) · \(model) response ----\n" + String(decoding: response, as: UTF8.self) + "\n\n")
    }

    static func write(_ text: String) {
        let stamp = ISO8601DateFormatter.string(from: Date(), timeZone: .current, formatOptions: [.withFullDate, .withFullTime])
        queue.async {
            rotateIfHuge()
            RunLog.append("[\(stamp)] " + text, to: url)
        }
    }

    static func seconds(since start: Date) -> String {
        String(format: "%.1fs", Date().timeIntervalSince(start))
    }

    /// Snapshots are big, so keep the log from growing forever.
    static func rotateIfHuge() {
        let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int) ?? 0
        if size > 20_000_000 {
            let old = Paths.logs.appendingPathComponent("llm.old.log")
            try? FileManager.default.removeItem(at: old)
            try? FileManager.default.moveItem(at: url, to: old)
        }
    }
}
