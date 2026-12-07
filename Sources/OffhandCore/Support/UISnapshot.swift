import Foundation

/// A compact text picture of a target (an app's AX tree or a web page), plus a way
/// to turn the numbered refs in it back into locators.
public struct UISnapshot {
    public var header: String
    public var lines: [String]
    public var refs: [Int: Locator]
    /// How many elements were left out to keep the snapshot small.
    public var omitted: Int
    /// Extra context after the element list, like a page's visible text.
    public var footer: String?

    public init(header: String, lines: [String], refs: [Int: Locator], omitted: Int = 0) {
        self.header = header
        self.lines = lines
        self.refs = refs
        self.omitted = omitted
    }

    public var text: String {
        var out = header + "\n" + lines.joined(separator: "\n")
        if omitted > 0 {
            out += "\n… \(omitted) more elements not shown"
        }
        if let footer {
            out += "\n\n" + footer
        }
        return out
    }

    static func clip(_ s: String, _ limit: Int) -> String {
        let flat = s.replacingOccurrences(of: "\n", with: " ").trimmingCharacters(in: .whitespaces)
        if flat.count <= limit {
            return flat
        }
        return String(flat.prefix(limit)) + "…"
    }

    static func quote(_ s: String, _ limit: Int = 80) -> String {
        "\"" + clip(s, limit).replacingOccurrences(of: "\"", with: "'") + "\""
    }
}
