import ApplicationServices
import Foundation

/// The handful of attributes Offhand cares about, fetched in one round trip.
public struct AXInfo {
    public var role: String
    public var subrole: String?
    public var title: String?
    public var desc: String?
    public var identifier: String?
    public var value: String?
    public var placeholder: String?
    public var enabled: Bool
    public var children: [AXElement]

    static let attributes = [
        kAXRoleAttribute, kAXSubroleAttribute, kAXTitleAttribute, kAXDescriptionAttribute,
        kAXIdentifierAttribute, kAXValueAttribute, "AXPlaceholderValue", kAXEnabledAttribute,
        kAXChildrenAttribute,
    ]

    public init(_ element: AXElement) {
        let v = element.values(Self.attributes)
        func text(_ key: String) -> String? {
            guard let raw = v[key] else { return nil }
            return AXElement.text(from: raw)
        }

        role = text(kAXRoleAttribute) ?? "AXUnknown"
        subrole = text(kAXSubroleAttribute)
        title = text(kAXTitleAttribute)
        desc = text(kAXDescriptionAttribute)
        identifier = text(kAXIdentifierAttribute)
        value = text(kAXValueAttribute)
        placeholder = text("AXPlaceholderValue")
        enabled = (v[kAXEnabledAttribute] as? NSNumber)?.boolValue ?? true
        children = ((v[kAXChildrenAttribute] as? [AXUIElement]) ?? []).map(AXElement.init)
    }

    /// What a person would read on it: title, then description, then static text, then placeholder.
    public var label: String? {
        if let t = Self.nonEmpty(title) {
            return t
        }
        if let d = Self.nonEmpty(desc) {
            return d
        }
        if role == "AXStaticText", let v = Self.nonEmpty(value) {
            return v
        }
        if let p = Self.nonEmpty(placeholder) {
            return p
        }
        return Self.windowButtonNames[subrole ?? ""]
    }

    /// The traffic-light buttons have no title or description of their own.
    static let windowButtonNames = [
        "AXCloseButton": "close window",
        "AXMinimizeButton": "minimize window",
        "AXZoomButton": "zoom window",
        "AXFullScreenButton": "full screen",
    ]

    /// Every string a locator's title is allowed to match against.
    public var labels: [String] {
        var all = [title, desc, placeholder].compactMap { Self.nonEmpty($0) }
        if role == "AXStaticText", let v = Self.nonEmpty(value) {
            all.append(v)
        }
        if all.isEmpty, let name = Self.windowButtonNames[subrole ?? ""] {
            all.append(name)
        }
        return all
    }

    /// Interface Builder ids like "_NS:123" change between app versions, so skip them.
    public var stableIdentifier: String? {
        guard let id = Self.nonEmpty(identifier), !id.hasPrefix("_NS:") else { return nil }
        return id
    }

    static func nonEmpty(_ s: String?) -> String? {
        guard let t = s?.trimmingCharacters(in: .whitespacesAndNewlines), !t.isEmpty else { return nil }
        return t
    }
}
