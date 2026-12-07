import ApplicationServices
import Foundation

/// A thin, friendlier wrapper around AXUIElement.
public struct AXElement {
    public let raw: AXUIElement

    public init(_ raw: AXUIElement) {
        self.raw = raw
    }

    public static func application(_ pid: pid_t) -> AXElement {
        let element = AXUIElementCreateApplication(pid)
        // The default timeout is 6s, which makes a hung app freeze a whole tree walk.
        AXUIElementSetMessagingTimeout(element, 2.0)
        return AXElement(element)
    }

    public var pid: pid_t {
        var pid: pid_t = 0
        AXUIElementGetPid(raw, &pid)
        return pid
    }

    public func value(_ attribute: String) -> CFTypeRef? {
        var out: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(raw, attribute as CFString, &out)
        if err != .success {
            return nil
        }
        return out
    }

    public func string(_ attribute: String) -> String? {
        guard let v = value(attribute) else { return nil }
        return AXElement.text(from: v)
    }

    public func bool(_ attribute: String) -> Bool? {
        (value(attribute) as? NSNumber)?.boolValue
    }

    public func element(_ attribute: String) -> AXElement? {
        guard let v = value(attribute), CFGetTypeID(v) == AXUIElementGetTypeID() else { return nil }
        return AXElement(v as! AXUIElement)
    }

    public func elements(_ attribute: String) -> [AXElement] {
        guard let list = value(attribute) as? [AXUIElement] else { return [] }
        return list.map(AXElement.init)
    }

    public var children: [AXElement] { elements(kAXChildrenAttribute) }
    public var windows: [AXElement] { elements(kAXWindowsAttribute) }

    /// Fetches several attributes in one IPC round trip. Missing ones are simply absent.
    public func values(_ attributes: [String]) -> [String: CFTypeRef] {
        var out: CFArray?
        let err = AXUIElementCopyMultipleAttributeValues(raw, attributes as CFArray, AXCopyMultipleAttributeOptions(rawValue: 0), &out)
        guard err == .success, let list = out as [AnyObject]? else { return [:] }

        var result: [String: CFTypeRef] = [:]
        for (index, item) in list.enumerated() where index < attributes.count {
            if CFGetTypeID(item) == AXValueGetTypeID(), AXValueGetType(item as! AXValue) == .axError {
                continue
            }
            result[attributes[index]] = item
        }
        return result
    }

    public var actions: [String] {
        var names: CFArray?
        guard AXUIElementCopyActionNames(raw, &names) == .success, let list = names as? [String] else { return [] }
        return list
    }

    /// An app that's been idle in the background can take a few seconds to wake up and
    /// answer, and a late answer doesn't mean the action failed: it usually went through.
    /// So this waits longer than reads do and returns false instead of throwing on a timeout.
    /// Callers must not retry or try a different action then, or they'd press twice.
    @discardableResult
    public func perform(_ action: String) throws -> Bool {
        AXUIElementSetMessagingTimeout(raw, 10)
        let err = AXUIElementPerformAction(raw, action as CFString)
        if err == .cannotComplete {
            return false
        }
        if err != .success {
            throw AXFailure(err, doing: "perform \(action)")
        }
        return true
    }

    public func isSettable(_ attribute: String) -> Bool {
        var settable: DarwinBoolean = false
        let err = AXUIElementIsAttributeSettable(raw, attribute as CFString, &settable)
        return err == .success && settable.boolValue
    }

    public func set(_ attribute: String, to newValue: CFTypeRef) throws {
        let err = AXUIElementSetAttributeValue(raw, attribute as CFString, newValue)
        if err != .success {
            throw AXFailure(err, doing: "set \(attribute)")
        }
    }

    static func text(from value: CFTypeRef) -> String? {
        if let s = value as? String {
            return s
        }
        if let a = value as? NSAttributedString {
            return a.string
        }
        if let n = value as? NSNumber {
            return n.stringValue
        }
        return nil
    }
}

public struct AXFailure: LocalizedError {
    public let code: AXError
    public let doing: String

    public init(_ code: AXError, doing: String) {
        self.code = code
        self.doing = doing
    }

    public var errorDescription: String? {
        "Couldn't \(doing): \(reason)"
    }

    private var reason: String {
        switch code {
        case .apiDisabled:
            return "Offhand doesn't have Accessibility access."
        case .cannotComplete:
            return "the app didn't answer in time (it may be busy or hung)."
        case .actionUnsupported:
            return "the element doesn't support that action."
        case .attributeUnsupported:
            return "the element doesn't have that attribute."
        case .invalidUIElement:
            return "the element no longer exists."
        case .notImplemented:
            return "the app doesn't implement it."
        case .illegalArgument:
            return "the value was rejected."
        default:
            return "AXError \(code.rawValue)."
        }
    }
}
