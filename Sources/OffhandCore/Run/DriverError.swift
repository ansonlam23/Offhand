import Foundation

public enum DriverError: LocalizedError {
    case notFound(Locator)
    case disabled(String)
    case notPressable(String, actions: [String])
    case notEditable(String)
    case unavailable(String)
    case failed(String)

    public var errorDescription: String? {
        switch self {
        case .notFound(let locator):
            return "Couldn't find \(locator.summary)."
        case .disabled(let what):
            return "\(what) is disabled right now."
        case .notPressable(let what, let actions):
            var supported = "no actions at all"
            if !actions.isEmpty {
                supported = "only " + actions.joined(separator: ", ")
            }
            return "\(what) can't be pressed through Accessibility (it supports \(supported)). Offhand won't fall back to moving the mouse."
        case .notEditable(let what):
            return "\(what) doesn't accept text through Accessibility, so Offhand can't type into it."
        case .unavailable(let message), .failed(let message):
            return message
        }
    }

    public var isNotFound: Bool {
        if case .notFound = self {
            return true
        }
        return false
    }
}
