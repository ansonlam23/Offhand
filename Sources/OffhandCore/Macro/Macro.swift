import Foundation

public enum Target: Equatable {
    case app(name: String, bundleID: String?)
    case chrome(url: String)

    public var summary: String {
        switch self {
        case .app(let name, _):
            return name
        case .chrome(let url):
            return URL(string: url)?.host ?? url
        }
    }
}

extension Target: Codable {
    enum Keys: String, CodingKey {
        case app, bundleId, chrome
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        if let url = try c.decodeIfPresent(String.self, forKey: .chrome) {
            self = .chrome(url: url)
        } else if let name = try c.decodeIfPresent(String.self, forKey: .app) {
            self = .app(name: name, bundleID: try c.decodeIfPresent(String.self, forKey: .bundleId))
        } else {
            throw MacroError("\"target\" needs either \"app\" (an app name) or \"chrome\" (a page URL).")
        }
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        switch self {
        case .app(let name, let bundleID):
            try c.encode(name, forKey: .app)
            try c.encodeIfPresent(bundleID, forKey: .bundleId)
        case .chrome(let url):
            try c.encode(url, forKey: .chrome)
        }
    }
}

public struct Macro: Equatable {
    public var name: String
    /// The plain-English instruction the macro came from, kept for repairs.
    public var prompt: String?
    public var target: Target
    public var steps: [Step]

    public init(name: String, prompt: String? = nil, target: Target, steps: [Step]) {
        self.name = name
        self.prompt = prompt
        self.target = target
        self.steps = steps
    }

    /// Swaps the step at an index path like [0, 2] (the third step inside the first loop).
    public mutating func replaceStep(at path: [Int], with step: Step) {
        func replace(in steps: inout [Step], at path: ArraySlice<Int>) {
            guard let index = path.first, steps.indices.contains(index) else { return }
            if path.count == 1 {
                steps[index] = step
                return
            }
            if case .loop(var loop) = steps[index] {
                replace(in: &loop.steps, at: path.dropFirst())
                steps[index] = .loop(loop)
            }
        }
        replace(in: &steps, at: path[...])
    }
}

extension Macro: Codable {
    enum Keys: String, CodingKey {
        case name, prompt, target, steps
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: Keys.self)
        name = try c.decode(String.self, forKey: .name)
        prompt = try c.decodeIfPresent(String.self, forKey: .prompt)
        target = try c.decode(Target.self, forKey: .target)
        steps = try StepReader().steps(try c.decode([RawStep].self, forKey: .steps))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: Keys.self)
        try c.encode(name, forKey: .name)
        try c.encodeIfPresent(prompt, forKey: .prompt)
        try c.encode(target, forKey: .target)
        try c.encode(steps.map(\.raw), forKey: .steps)
    }

    public static func decode(_ data: Data) throws -> Macro {
        do {
            return try JSONDecoder().decode(Macro.self, from: data)
        } catch let error as DecodingError {
            throw MacroError(MacroError.describe(error))
        }
    }

    public func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self)
    }
}

extension Step {
    var raw: RawStep {
        var raw = RawStep(action: "stop")
        switch self {
        case .press(let locator, let optional):
            raw.action = "press"
            raw.element = locator
            raw.optional = Step.flag(optional)
        case .type(let locator, let text, let optional):
            raw.action = "type"
            raw.element = locator
            raw.text = text
            raw.optional = Step.flag(optional)
        case .focus(let locator, let optional):
            raw.action = "focus"
            raw.element = locator
            raw.optional = Step.flag(optional)
        case .key(let combo):
            raw.action = "key"
            raw.combo = combo
        case .wait(let seconds):
            raw.action = "wait"
            raw.seconds = seconds
        case .waitFor(let condition, let timeout):
            raw.action = "waitFor"
            raw.condition = condition.raw
            raw.timeout = timeout
        case .loop(let loop):
            raw.action = "loop"
            raw.steps = loop.steps.map(\.raw)
            raw.until = loop.until?.raw
            raw.interval = loop.interval
            raw.maxIterations = loop.maxIterations
        case .stop:
            break
        }
        return raw
    }

    /// Leave "optional": false out of the file; it's the default.
    static func flag(_ value: Bool) -> Bool? {
        if value {
            return true
        }
        return nil
    }
}

extension Condition {
    var raw: RawCondition {
        switch self {
        case .exists(let locator):
            return RawCondition(check: "exists", element: locator)
        case .gone(let locator):
            return RawCondition(check: "gone", element: locator)
        case .textAppears(let text):
            return RawCondition(check: "textAppears", text: text)
        case .textGone(let text):
            return RawCondition(check: "textGone", text: text)
        }
    }
}

extension MacroError {
    /// "steps[2].seconds: expected a number" instead of Foundation's wall of text.
    static func describe(_ error: DecodingError) -> String {
        func location(_ path: [CodingKey]) -> String {
            var out = ""
            for key in path {
                if let index = key.intValue {
                    out += "[\(index)]"
                } else {
                    if !out.isEmpty {
                        out += "."
                    }
                    out += key.stringValue
                }
            }
            if out.isEmpty {
                return "the file"
            }
            return out
        }
        switch error {
        case .keyNotFound(let key, let context):
            return "\(location(context.codingPath)) is missing \"\(key.stringValue)\"."
        case .typeMismatch(let type, let context):
            return "\(location(context.codingPath)) should be a \(Self.typeName(type))."
        case .valueNotFound(let type, let context):
            return "\(location(context.codingPath)) should be a \(Self.typeName(type)), not null."
        case .dataCorrupted(let context):
            if let underlying = context.underlyingError as? MacroError {
                return underlying.message
            }
            if let underlying = context.underlyingError {
                return "That isn't valid JSON: \(underlying.localizedDescription)"
            }
            return "\(location(context.codingPath)): \(context.debugDescription)"
        @unknown default:
            return error.localizedDescription
        }
    }

    static func typeName(_ type: Any.Type) -> String {
        switch type {
        case is String.Type:
            return "string"
        case is Int.Type, is Double.Type:
            return "number"
        case is Bool.Type:
            return "true or false"
        default:
            return "\(type)".lowercased()
        }
    }
}
