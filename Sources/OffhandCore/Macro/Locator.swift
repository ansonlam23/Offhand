import Foundation

/// How a macro finds an element again later. Native apps use id, role+title, then path.
/// Web pages use selector, then id, then role+title.
public struct Locator: Codable, Hashable {
    /// AXIdentifier for native apps, the DOM id for web pages.
    public var id: String?
    public var role: String?
    /// The visible label: AXTitle/AXDescription/static text, or the accessible name on the web.
    public var title: String?
    /// CSS selector, web only.
    public var selector: String?
    /// Something like "AXWindow[0]/AXGroup[1]/AXButton[3]", native only.
    public var path: String?
    /// Only used in LLM replies to point at an element in the snapshot. Never saved.
    public var ref: Int?

    public init(id: String? = nil, role: String? = nil, title: String? = nil, selector: String? = nil, path: String? = nil, ref: Int? = nil) {
        self.id = id
        self.role = role
        self.title = title
        self.selector = selector
        self.path = path
        self.ref = ref
    }

    public var isEmpty: Bool {
        id == nil && role == nil && title == nil && selector == nil && path == nil && ref == nil
    }

    /// Short human description, e.g. `button "Queue"`.
    public var summary: String {
        let kind = Roles.short(role ?? "element")
        if let title, !title.isEmpty {
            return "\(kind) \"\(title)\""
        }
        if let id {
            return "\(kind) #\(id)"
        }
        if let selector {
            return "\(kind) at \(selector)"
        }
        if let path {
            return "\(kind) at \(path)"
        }
        return kind
    }
}

/// AX role names are long ("AXPopUpButton"); the LLM and the UI see short ones ("popup").
public enum Roles {
    static let shortNames: [String: String] = [
        "AXStaticText": "text",
        "AXTextField": "textfield",
        "AXTextArea": "textarea",
        "AXPopUpButton": "popup",
        "AXMenuButton": "menubutton",
        "AXCheckBox": "checkbox",
        "AXRadioButton": "radio",
        "AXWebArea": "webarea",
        "AXDisclosureTriangle": "disclosure",
        "AXComboBox": "combobox",
        "AXSearchField": "searchfield",
    ]

    public static func short(_ role: String) -> String {
        if let name = shortNames[role] {
            return name
        }
        if role.hasPrefix("AX") {
            return role.dropFirst(2).lowercased()
        }
        return role.lowercased()
    }

    /// True when a role someone typed ("button", "AXButton", "Button") means the same thing.
    public static func matches(_ wanted: String, _ actual: String) -> Bool {
        let a = wanted.lowercased()
        return a == actual.lowercased() || a == short(actual) || "ax" + a == actual.lowercased()
    }
}
