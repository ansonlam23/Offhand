import Foundation

/// Turns a KeyCombo into the fields Input.dispatchKeyEvent wants.
enum CDPKeys {
    struct Key {
        let key: String
        let code: String
        let keyCode: Int
        let text: String?
    }

    static let named: [String: Key] = [
        "return": Key(key: "Enter", code: "Enter", keyCode: 13, text: "\r"),
        "tab": Key(key: "Tab", code: "Tab", keyCode: 9, text: nil),
        "space": Key(key: " ", code: "Space", keyCode: 32, text: " "),
        "delete": Key(key: "Backspace", code: "Backspace", keyCode: 8, text: nil),
        "forwarddelete": Key(key: "Delete", code: "Delete", keyCode: 46, text: nil),
        "escape": Key(key: "Escape", code: "Escape", keyCode: 27, text: nil),
        "home": Key(key: "Home", code: "Home", keyCode: 36, text: nil),
        "end": Key(key: "End", code: "End", keyCode: 35, text: nil),
        "pageup": Key(key: "PageUp", code: "PageUp", keyCode: 33, text: nil),
        "pagedown": Key(key: "PageDown", code: "PageDown", keyCode: 34, text: nil),
        "left": Key(key: "ArrowLeft", code: "ArrowLeft", keyCode: 37, text: nil),
        "up": Key(key: "ArrowUp", code: "ArrowUp", keyCode: 38, text: nil),
        "right": Key(key: "ArrowRight", code: "ArrowRight", keyCode: 39, text: nil),
        "down": Key(key: "ArrowDown", code: "ArrowDown", keyCode: 40, text: nil),
    ]

    static func key(for combo: KeyCombo) -> Key? {
        if let key = named[combo.key] {
            return key
        }
        if combo.key.hasPrefix("f"), let n = Int(combo.key.dropFirst()), (1...12).contains(n) {
            return Key(key: "F\(n)", code: "F\(n)", keyCode: 111 + n, text: nil)
        }
        guard combo.key.count == 1, let char = combo.key.first else { return nil }

        var key = String(char)
        if combo.shift {
            key = key.uppercased()
        }
        // Shortcuts shouldn't also insert their letter.
        var text: String? = key
        if combo.command || combo.control {
            text = nil
        }
        if char.isLetter {
            return Key(key: key, code: "Key\(char.uppercased())", keyCode: Int(char.uppercased().unicodeScalars.first!.value), text: text)
        }
        if char.isNumber {
            return Key(key: key, code: "Digit\(char)", keyCode: Int(char.unicodeScalars.first!.value), text: text)
        }
        return Key(key: key, code: "", keyCode: 0, text: text)
    }

    /// CDP modifier bits: Alt 1, Ctrl 2, Meta 4, Shift 8.
    static func modifiers(_ combo: KeyCombo) -> Int {
        var bits = 0
        if combo.option { bits |= 1 }
        if combo.control { bits |= 2 }
        if combo.command { bits |= 4 }
        if combo.shift { bits |= 8 }
        return bits
    }
}
