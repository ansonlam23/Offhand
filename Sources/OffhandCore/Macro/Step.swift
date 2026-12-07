import Foundation

public enum Condition: Equatable {
    case exists(Locator)
    case gone(Locator)
    case textAppears(String)
    case textGone(String)

    /// Reads after "until …": "the text “Match Found” appears".
    public var summary: String {
        switch self {
        case .exists(let locator):
            return "\(locator.summary) appears"
        case .gone(let locator):
            return "\(locator.summary) is gone"
        case .textAppears(let text):
            return "the text “\(text)” appears"
        case .textGone(let text):
            return "the text “\(text)” is gone"
        }
    }
}

public struct Loop: Equatable {
    public var steps: [Step]
    public var until: Condition?
    public var interval: Double
    public var maxIterations: Int

    public init(steps: [Step], until: Condition? = nil, interval: Double = 1, maxIterations: Int = 100) {
        self.steps = steps
        self.until = until
        self.interval = interval
        self.maxIterations = maxIterations
    }
}

public indirect enum Step: Equatable {
    /// `optional` steps are skipped quietly when their element isn't there.
    case press(Locator, optional: Bool = false)
    case type(Locator, text: String, optional: Bool = false)
    case focus(Locator, optional: Bool = false)
    case key(String)
    case wait(seconds: Double)
    case waitFor(Condition, timeout: Double)
    case loop(Loop)
    case stop

    public var locator: Locator? {
        switch self {
        case .press(let locator, _), .type(let locator, _, _), .focus(let locator, _):
            return locator
        default:
            return nil
        }
    }

    public var isOptional: Bool {
        switch self {
        case .press(_, let optional), .type(_, _, let optional), .focus(_, let optional):
            return optional
        default:
            return false
        }
    }

    public var summary: String {
        var text = ""
        switch self {
        case .press(let locator, _):
            text = "Press \(locator.summary)"
        case .type(let locator, let value, _):
            text = "Type “\(value)” into \(locator.summary)"
        case .focus(let locator, _):
            text = "Focus \(locator.summary)"
        case .key(let combo):
            var shown = combo
            if let parsed = try? KeyCombo.parse(combo) {
                shown = parsed.display
            }
            text = "Press the key \(shown)"
        case .wait(let seconds):
            text = "Wait \(Step.seconds(seconds))"
        case .waitFor(let condition, let timeout):
            text = "Wait up to \(Step.seconds(timeout)) until \(condition.summary)"
        case .loop(let loop):
            var limit = "at most \(loop.maxIterations) times"
            if loop.until == nil {
                limit = "\(loop.maxIterations) times"
            }
            text = "Every \(Step.seconds(loop.interval)), repeat"
            if let until = loop.until {
                text += " until \(until.summary)"
            }
            text += " (\(limit)):"
        case .stop:
            text = "Stop"
        }
        if isOptional {
            text += ", if it's there"
        }
        return text
    }

    /// One line per step, nested steps indented, for previews and notifications.
    public static func outline(_ steps: [Step], indent: String = "") -> [String] {
        var lines: [String] = []
        for (index, step) in steps.enumerated() {
            lines.append("\(indent)\(index + 1). \(step.summary)")
            if case .loop(let loop) = step {
                lines += outline(loop.steps, indent: indent + "    ")
            }
        }
        return lines
    }

    static func seconds(_ value: Double) -> String {
        var number = String(format: "%.1f", value)
        if value == value.rounded() {
            number = String(Int(value))
        }
        if value == 1 {
            return "1 second"
        }
        return "\(number) seconds"
    }
}
