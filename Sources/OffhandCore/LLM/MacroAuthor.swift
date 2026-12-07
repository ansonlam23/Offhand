import Foundation

public struct MacroDraft {
    public var macro: Macro
    public var warning: String?
}

struct MacroReply: Decodable {
    var name: String
    var steps: [RawStep]
    var warning: String?
}

struct RepairReply: Decodable {
    var step: RawStep?
    var giveUp: Bool?
    var reason: String?
}

extension LLMProvider {
    public func generateMacro(instruction: String, snapshot: UISnapshot, target: Target) async throws -> MacroDraft {
        let request = LLMRequest(
            purpose: "generate",
            system: Prompts.generateSystem,
            messages: [LLMMessage(.user, Prompts.generate(instruction: instruction, snapshot: snapshot))],
            toolName: "save_macro",
            toolDescription: "Save the macro that does what the person asked.",
            schema: MacroSchema.macro
        )
        return try await structured(request, making: "macro") { text in
            let reply = try Self.decode(MacroReply.self, from: text)
            let steps = try StepReader(resolve: { try Self.resolve($0, in: snapshot) }).steps(reply.steps)
            if steps.isEmpty {
                throw MacroError("The macro has no steps.")
            }
            var warning: String?
            if let w = reply.warning?.trimmingCharacters(in: .whitespacesAndNewlines), !w.isEmpty {
                warning = w
            }
            let macro = Macro(name: reply.name, prompt: instruction, target: target, steps: steps)
            return MacroDraft(macro: macro, warning: warning)
        }
    }

    public func repairStep(_ step: Step, snapshot: UISnapshot, error: String, macro: Macro) async throws -> Step {
        let request = LLMRequest(
            purpose: "repair",
            system: Prompts.repairSystem,
            messages: [LLMMessage(.user, Prompts.repair(step: step, error: error, snapshot: snapshot, macro: macro))],
            toolName: "replace_step",
            toolDescription: "Give the replacement for the broken step, or give up.",
            schema: MacroSchema.repair
        )
        return try await structured(request, making: "step") { text in
            let reply = try Self.decode(RepairReply.self, from: text)
            if reply.giveUp == true {
                throw LLMError.gaveUp(reply.reason ?? "no reason given")
            }
            guard var raw = reply.step else {
                throw MacroError("The reply needs a \"step\" (or \"giveUp\": true).")
            }
            if raw.action == "loop" {
                throw MacroError("Reply with a single step, not a loop.")
            }
            if raw.action == step.raw.action {
                raw.fillGaps(from: step.raw)
            }
            return try StepReader(resolve: { try Self.resolve($0, in: snapshot) }).step(raw, label: "1")
        }
    }

    /// Sends the request, and if the reply doesn't hold up, sends it back once with the
    /// problem spelled out. Some OpenRouter and Ollama models need that second chance.
    func structured<T>(_ request: LLMRequest, making thing: String, parse: (String) throws -> T) async throws -> T {
        var request = request
        let first = try await LLMLog.around(self, request) { try await complete(request) }
        do {
            return try parse(first)
        } catch let error as LLMError {
            throw error
        } catch {
            request.messages.append(LLMMessage(.assistant, first))
            request.messages.append(LLMMessage(.user, "That reply has a problem: \(error.localizedDescription)\nSend the whole JSON again with that fixed."))
        }

        let second = try await LLMLog.around(self, request) { try await complete(request) }
        do {
            return try parse(second)
        } catch let error as LLMError {
            throw error
        } catch {
            throw LLMError.badReply("\(kind.displayName) (\(model)) didn't produce a usable \(thing) after a retry: \(error.localizedDescription)")
        }
    }

    static func decode<T: Decodable>(_ type: T.Type, from text: String) throws -> T {
        guard let json = extractJSON(text) else {
            throw MacroError("There's no JSON object in the reply.")
        }
        do {
            return try JSONDecoder().decode(T.self, from: Data(json.utf8))
        } catch let error as DecodingError {
            throw MacroError(MacroError.describe(error))
        }
    }

    /// Models without a JSON mode like to wrap JSON in prose or ``` fences.
    static func extractJSON(_ text: String) -> String? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start < end else { return nil }
        return String(text[start...end])
    }

    static func resolve(_ locator: Locator, in snapshot: UISnapshot) throws -> Locator {
        if let ref = locator.ref {
            guard let found = snapshot.refs[ref] else {
                throw MacroError("there's no element [\(ref)] in the snapshot.")
            }
            return found
        }
        var cleaned = locator
        cleaned.ref = nil
        if cleaned.isEmpty {
            throw MacroError("the element is empty; use {\"ref\": N} or give a role and title.")
        }
        return cleaned
    }
}

/// Lets MacroRunner ask any provider for a repaired step.
public final class LLMRepairer: StepRepairer {
    let provider: LLMProvider

    public init(provider: LLMProvider) {
        self.provider = provider
    }

    public func repair(step: Step, error: String, snapshot: UISnapshot, macro: Macro) async throws -> Step {
        try await provider.repairStep(step, snapshot: snapshot, error: error, macro: macro)
    }
}
