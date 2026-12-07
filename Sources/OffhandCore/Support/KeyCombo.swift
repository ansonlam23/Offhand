import Foundation

/// A key plus modifiers, parsed from text like "cmd+shift+s", "return" or "⌘S".
public struct KeyCombo: Equatable {
    public var key: String
    public var command = false
    public var shift = false
    public var option = false
    public var control = false

    public init(key: String, command: Bool = false, shift: Bool = false, option: Bool = false, control: Bool = false) {
        self.key = key
        self.command = command
        self.shift = shift
        self.option = option
        self.control = control
    }

    public var hasModifiers: Bool {
        command || shift || option || control
    }

    static let aliases: [String: String] = [
        "enter": "return", "esc": "escape", "backspace": "delete", "del": "forwarddelete",
        "arrowup": "up", "arrowdown": "down", "arrowleft": "left", "arrowright": "right",
        "pgup": "pageup", "pgdn": "pagedown", "spacebar": "space", "plus": "+", "minus": "-",
    ]

    static let namedKeys: Set<String> = [
        "return", "tab", "space", "delete", "escape", "forwarddelete", "home", "end",
        "pageup", "pagedown", "left", "right", "up", "down",
        "f1", "f2", "f3", "f4", "f5", "f6", "f7", "f8", "f9", "f10", "f11", "f12",
    ]

    public struct ParseError: LocalizedError {
        public let message: String
        public var errorDescription: String? { message }
    }

    public static func parse(_ text: String) throws -> KeyCombo {
        var source = text.trimmingCharacters(in: .whitespaces)
        for (symbol, word) in [("⌘", "cmd+"), ("⇧", "shift+"), ("⌥", "opt+"), ("⌃", "ctrl+")] {
            source = source.replacingOccurrences(of: symbol, with: word)
        }
        // "cmd++" means command and the plus key.
        if source.hasSuffix("++") {
            source = String(source.dropLast(2)) + "+plus"
        }

        var combo = KeyCombo(key: "")
        for raw in source.split(separator: "+") {
            let token = raw.trimmingCharacters(in: .whitespaces).lowercased()
            switch token {
            case "cmd", "command", "meta", "super":
                combo.command = true
            case "shift":
                combo.shift = true
            case "opt", "option", "alt":
                combo.option = true
            case "ctrl", "control":
                combo.control = true
            case "":
                continue
            default:
                if !combo.key.isEmpty {
                    throw ParseError(message: "\"\(text)\" has more than one key in it.")
                }
                combo.key = aliases[token] ?? token
            }
        }

        if combo.key.isEmpty {
            throw ParseError(message: "\"\(text)\" doesn't name a key.")
        }
        if combo.key.count > 1 && !namedKeys.contains(combo.key) {
            throw ParseError(message: "Offhand doesn't know the key \"\(combo.key)\".")
        }
        return combo
    }

    /// Something like ⌃⌥⇧⌘S, in the order macOS menus use.
    public var display: String {
        var out = ""
        if control { out += "⌃" }
        if option { out += "⌥" }
        if shift { out += "⇧" }
        if command { out += "⌘" }
        if key.count == 1 {
            return out + key.uppercased()
        }
        return out + key.capitalized
    }
}
