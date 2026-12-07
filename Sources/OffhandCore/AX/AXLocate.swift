import ApplicationServices
import Foundation

public struct AXMatch {
    public let element: AXElement
    public let info: AXInfo
    public let path: String

    public var summary: String {
        Locator(role: info.role, title: info.label).summary
    }
}

/// Finds a locator's element in an app: AXIdentifier first, then role+title, then path.
public enum AXLocate {
    public static func find(_ locator: Locator, in app: AXElement) -> AXMatch? {
        if let id = locator.id {
            let hits = search(app, limit: 1) { info, _ in
                info.identifier == id && roleFits(locator, info)
            }
            if let hit = hits.first {
                return hit
            }
        }

        if let title = locator.title {
            let wanted = normalize(title)
            var hits = search(app, limit: 25) { info, element in
                roleFits(locator, info) && labels(info, element).contains(wanted)
            }
            // A small wording change ("Queue" -> "Queue (3)") is fine when it's unambiguous.
            if hits.isEmpty {
                hits = search(app, limit: 2) { info, element in
                    roleFits(locator, info) && labels(info, element).contains { $0.hasPrefix(wanted) }
                }
                if hits.count > 1 {
                    hits = []
                }
            }
            if let best = pick(hits, preferring: locator.path) {
                return best
            }
        }

        if let path = locator.path, let element = AXTree.resolve(path: path, in: app) {
            let info = AXInfo(element)
            if roleFits(locator, info) {
                return AXMatch(element: element, info: info, path: path)
            }
        }

        // Only a role, like "the text field": fine if there's exactly one.
        if locator.id == nil, locator.title == nil, locator.path == nil, locator.role != nil {
            let hits = search(app, limit: 2) { info, _ in roleFits(locator, info) }
            if hits.count == 1 {
                return hits[0]
            }
        }
        return nil
    }

    /// True when some window of the app currently shows this text anywhere.
    public static func textVisible(_ text: String, in app: AXElement) -> Bool {
        let wanted = normalize(text)
        let hits = search(app, limit: 1) { info, _ in
            [info.title, info.desc, info.value].contains { candidate in
                guard let candidate else { return false }
                return normalize(candidate).contains(wanted)
            }
        }
        return !hits.isEmpty
    }

    static func search(_ app: AXElement, limit: Int, _ test: (AXInfo, AXElement) -> Bool) -> [AXMatch] {
        var hits: [AXMatch] = []
        AXTree.visit(app: app) { element, info, path, _ in
            if test(info, element) {
                hits.append(AXMatch(element: element, info: info, path: path))
                if hits.count >= limit {
                    return .stop
                }
            }
            return .descend
        }
        return hits
    }

    static func pick(_ hits: [AXMatch], preferring path: String?) -> AXMatch? {
        if let path, let exact = hits.first(where: { $0.path == path }) {
            return exact
        }
        return hits.first(where: { $0.info.enabled }) ?? hits.first
    }

    static func roleFits(_ locator: Locator, _ info: AXInfo) -> Bool {
        guard let role = locator.role else { return true }
        return Roles.matches(role, info.role)
    }

    /// Normalized labels, including the text of a lone static-text child for unlabeled
    /// buttons, the same way the snapshot shows them.
    static func labels(_ info: AXInfo, _ element: AXElement) -> [String] {
        var all = info.labels
        if all.isEmpty, AXSnapshot.controls.contains(info.role) {
            let texts = info.children.map(AXInfo.init).filter { $0.role == "AXStaticText" }.compactMap(\.label)
            if texts.count == 1 {
                all = texts
            }
        }
        return all.map(normalize)
    }

    static func normalize(_ s: String) -> String {
        var out = s.lowercased().split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while out.hasSuffix("…") || out.hasSuffix(".") {
            out.removeLast()
        }
        return out
    }
}
