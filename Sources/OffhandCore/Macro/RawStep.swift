import Foundation

/// The JSON shape of a step, shared by saved macros and LLM replies. Flat on purpose:
/// it's easy to hand-edit and every LLM provider's schema mode understands it.
struct RawStep: Codable {
    var action: String
    var element: Locator?
    var text: String?
    var combo: String?
    var seconds: Double?
    var condition: RawCondition?
    var timeout: Double?
    var steps: [RawStep]?
    var until: RawCondition?
    var interval: Double?
    var maxIterations: Int?
    var optional: Bool?

    enum CodingKeys: String, CodingKey {
        case action = "do"
        case element, text, combo, seconds, condition, timeout, steps, until, interval, maxIterations, optional
    }

    init(action: String) {
        self.action = action
    }

    /// Small models tend to send back only the part they fixed, so a repaired step keeps
    /// whatever the old one had for fields the reply leaves out. Not the element, though:
    /// that's usually the very thing that broke.
    mutating func fillGaps(from old: RawStep) {
        if text == nil {
            text = old.text
        }
        if combo == nil {
            combo = old.combo
        }
        if seconds == nil {
            seconds = old.seconds
        }
        if condition == nil {
            condition = old.condition
        }
        if timeout == nil {
            timeout = old.timeout
        }
        if optional == nil {
            optional = old.optional
        }
    }
}

struct RawCondition: Codable {
    var check: String
    var element: Locator?
    var text: String?
}

public struct MacroError: LocalizedError {
    public let message: String

    public init(_ message: String) {
        self.message = message
    }

    public var errorDescription: String? { message }
}

/// Turns raw steps into checked ones. `resolve` lets the LLM path swap {"ref": 12}
/// for the real locator from the snapshot.
struct StepReader {
    var resolve: (Locator) throws -> Locator = { $0 }

    static let actions = ["press", "type", "focus", "key", "wait", "waitFor", "loop", "stop"]

    func steps(_ raws: [RawStep], prefix: String = "") throws -> [Step] {
        try raws.enumerated().map { index, raw in
            try step(raw, label: prefix + String(index + 1))
        }
    }

    func step(_ raw: RawStep, label: String) throws -> Step {
        func problem(_ text: String) -> MacroError {
            MacroError("Step \(label) (\(raw.action)): \(text)")
        }
        func element() throws -> Locator {
            guard let element = raw.element, !element.isEmpty else {
                throw problem("needs an \"element\".")
            }
            do {
                return try resolve(element)
            } catch {
                throw problem(error.localizedDescription)
            }
        }
        let optional = raw.optional ?? false

        switch raw.action {
        case "press":
            return .press(try element(), optional: optional)
        case "type":
            guard let text = raw.text else { throw problem("needs \"text\".") }
            return .type(try element(), text: text, optional: optional)
        case "focus":
            return .focus(try element(), optional: optional)
        case "key":
            guard let combo = raw.combo else { throw problem("needs a \"combo\" like \"cmd+s\".") }
            do {
                _ = try KeyCombo.parse(combo)
            } catch {
                throw problem(error.localizedDescription)
            }
            return .key(combo)
        case "wait":
            guard let seconds = raw.seconds, seconds >= 0, seconds <= 3600 else {
                throw problem("needs \"seconds\" between 0 and 3600.")
            }
            return .wait(seconds: seconds)
        case "waitFor":
            guard let rawCondition = raw.condition else { throw problem("needs a \"condition\".") }
            let timeout = raw.timeout ?? 10
            if timeout <= 0 || timeout > 86_400 {
                throw problem("\"timeout\" must be more than 0 and at most 86400 seconds.")
            }
            return .waitFor(try condition(rawCondition, label: label), timeout: timeout)
        case "loop":
            guard let inner = raw.steps, !inner.isEmpty else { throw problem("needs some \"steps\" to repeat.") }
            var until: Condition?
            if let rawUntil = raw.until {
                until = try condition(rawUntil, label: label)
            }
            let maxIterations = raw.maxIterations ?? 100
            if maxIterations < 1 || maxIterations > 100_000 {
                throw problem("\"maxIterations\" must be between 1 and 100000.")
            }
            let interval = raw.interval ?? 1
            if interval < 0 {
                throw problem("\"interval\" can't be negative.")
            }
            let loop = Loop(steps: try steps(inner, prefix: label + "."), until: until, interval: interval, maxIterations: maxIterations)
            return .loop(loop)
        case "stop":
            return .stop
        default:
            throw MacroError("Step \(label): \"\(raw.action)\" isn't a step. Use one of: \(StepReader.actions.joined(separator: ", ")).")
        }
    }

    func condition(_ raw: RawCondition, label: String) throws -> Condition {
        func problem(_ text: String) -> MacroError {
            MacroError("Step \(label): the condition \(text)")
        }
        switch raw.check {
        case "exists", "gone":
            guard let element = raw.element, !element.isEmpty else { throw problem("\"\(raw.check)\" needs an \"element\".") }
            let resolved: Locator
            do {
                resolved = try resolve(element)
            } catch {
                throw problem(error.localizedDescription)
            }
            if raw.check == "exists" {
                return .exists(resolved)
            }
            return .gone(resolved)
        case "textAppears", "textGone":
            guard let text = raw.text, !text.trimmingCharacters(in: .whitespaces).isEmpty else {
                throw problem("\"\(raw.check)\" needs some \"text\".")
            }
            if raw.check == "textAppears" {
                return .textAppears(text)
            }
            return .textGone(text)
        default:
            throw problem("\"\(raw.check)\" isn't a check. Use exists, gone, textAppears or textGone.")
        }
    }
}
