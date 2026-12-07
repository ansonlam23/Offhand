import ApplicationServices
import CoreGraphics
import Foundation

/// Sends a key combo to a native app, preferring pure Accessibility:
///   1. Return/Escape become AXConfirm/AXCancel on the focused element.
///   2. Shortcuts become an AXPress on the menu item that owns them.
///   3. Otherwise, key events are posted straight to the app's process. That never
///      touches the mouse or the app you're typing in, but some apps ignore keys
///      while they're in the background.
public enum AXKeys {
    /// Returns a short note on how the combo was delivered.
    @discardableResult
    public static func send(_ combo: KeyCombo, to app: AXElement) throws -> String {
        if !combo.hasModifiers, let action = focusedAction(for: combo.key),
           let focused = app.element(kAXFocusedUIElementAttribute), focused.actions.contains(action) {
            try focused.perform(action)
            return "\(action) on the focused element"
        }

        if combo.command || combo.control || combo.option, let item = menuItem(for: combo, in: app) {
            let title = item.string(kAXTitleAttribute) ?? combo.display
            if item.bool(kAXEnabledAttribute) == false {
                throw DriverError.disabled("The menu item “\(title)”")
            }
            try item.perform(kAXPressAction)
            return "pressed the menu item “\(title)”"
        }

        try post(combo, to: app.pid)
        return "sent \(combo.display) to the app's process"
    }

    static func focusedAction(for key: String) -> String? {
        switch key {
        case "return":
            return "AXConfirm"
        case "escape":
            return "AXCancel"
        default:
            return nil
        }
    }

    static let menuAttributes = [
        kAXRoleAttribute, kAXTitleAttribute, "AXMenuItemCmdChar", "AXMenuItemCmdModifiers",
        "AXMenuItemCmdVirtualKey", kAXChildrenAttribute,
    ]

    /// Walks the menu bar looking for an item whose shortcut is this combo.
    static func menuItem(for combo: KeyCombo, in app: AXElement) -> AXElement? {
        guard let bar = app.element(kAXMenuBarAttribute) else { return nil }

        // AX modifier bits: shift 1, option 2, control 4, and 8 means "no command key".
        var wantedBits = 0
        if combo.shift { wantedBits |= 1 }
        if combo.option { wantedBits |= 2 }
        if combo.control { wantedBits |= 4 }
        if !combo.command { wantedBits |= 8 }
        let wantedCode = KeyCodes.code(for: combo.key)?.code

        var budget = 3000
        func search(_ element: AXElement, depth: Int) -> AXElement? {
            budget -= 1
            if budget < 0 || depth > 5 {
                return nil
            }
            let v = element.values(menuAttributes)
            if (v[kAXRoleAttribute] as? String) == "AXMenuItem", (v["AXMenuItemCmdModifiers"] as? NSNumber)?.intValue == wantedBits {
                if let char = v["AXMenuItemCmdChar"] as? String, !char.isEmpty, combo.key.count == 1 {
                    if char.lowercased() == combo.key.lowercased() {
                        return element
                    }
                } else if let code = (v["AXMenuItemCmdVirtualKey"] as? NSNumber)?.intValue, let wantedCode, code == Int(wantedCode) {
                    return element
                }
            }
            let children = ((v[kAXChildrenAttribute] as? [AXUIElement]) ?? []).map(AXElement.init)
            for child in children {
                if let found = search(child, depth: depth + 1) {
                    return found
                }
            }
            return nil
        }
        return search(bar, depth: 0)
    }

    static func post(_ combo: KeyCombo, to pid: pid_t) throws {
        guard let (code, needsShift) = KeyCodes.code(for: combo.key) else {
            throw DriverError.failed("Offhand doesn't know the key code for “\(combo.key)”.")
        }
        var flags = CGEventFlags()
        if combo.command { flags.insert(.maskCommand) }
        if combo.shift || needsShift { flags.insert(.maskShift) }
        if combo.option { flags.insert(.maskAlternate) }
        if combo.control { flags.insert(.maskControl) }

        // A private source keeps whatever modifiers you're physically holding out of it.
        let source = CGEventSource(stateID: .privateState)
        for down in [true, false] {
            guard let event = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else {
                throw DriverError.failed("Couldn't create a key event for \(combo.display).")
            }
            event.flags = flags
            event.postToPid(pid)
        }
    }
}
