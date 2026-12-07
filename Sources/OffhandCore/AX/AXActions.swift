import ApplicationServices
import Foundation

/// The things Offhand does to a native element. None of them move the cursor.
public enum AXActions {
    static let pressActions = ["AXPress", "AXConfirm", "AXPick", "AXOpen"]

    /// Returns the AX action that did the job.
    @discardableResult
    public static func press(_ match: AXMatch) throws -> String {
        if !match.info.enabled {
            throw DriverError.disabled(match.summary)
        }
        let available = match.element.actions
        for action in pressActions where available.contains(action) {
            if try match.element.perform(action) {
                return action
            }
            return action + ", though the app was slow to confirm it"
        }
        // Rows and tabs in some apps are "pressed" by selecting them.
        if match.element.isSettable(kAXSelectedAttribute) {
            try match.element.set(kAXSelectedAttribute, to: kCFBooleanTrue)
            return "AXSelected"
        }
        throw DriverError.notPressable(match.summary, actions: available)
    }

    public static func setText(_ match: AXMatch, _ text: String) throws {
        guard match.element.isSettable(kAXValueAttribute) else {
            throw DriverError.notEditable(match.summary)
        }
        // Focusing first makes most text fields treat the change like real typing.
        if match.element.isSettable(kAXFocusedAttribute) {
            try? match.element.set(kAXFocusedAttribute, to: kCFBooleanTrue)
        }
        try match.element.set(kAXValueAttribute, to: text as CFString)
    }

    public static func focus(_ match: AXMatch) throws {
        guard match.element.isSettable(kAXFocusedAttribute) else {
            throw DriverError.failed("\(match.summary) can't take keyboard focus through Accessibility.")
        }
        try match.element.set(kAXFocusedAttribute, to: kCFBooleanTrue)
    }

    public static func readValue(_ match: AXMatch) -> String? {
        match.element.string(kAXValueAttribute)
    }
}
