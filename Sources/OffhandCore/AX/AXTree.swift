import ApplicationServices
import Foundation

public final class AXNode {
    public let element: AXElement
    public let info: AXInfo
    public let path: String
    public var children: [AXNode] = []

    init(element: AXElement, info: AXInfo, path: String) {
        self.element = element
        self.info = info
        self.path = path
    }
}

public struct AXWalkLimits {
    public var maxNodes = 4000
    public var maxDepth = 60
    public var seconds: TimeInterval = 5

    public init() {}
}

public enum AXVisit {
    case descend
    case skipChildren
    case stop
}

public enum AXTree {
    /// Chrome around content that never helps a macro and costs a lot of tokens.
    /// AXApplication is in here because a locked screen makes apps report themselves as their
    /// own window and child, which would otherwise recurse forever.
    static let skippedRoles: Set<String> = ["AXScrollBar", "AXValueIndicator", "AXGrowArea", "AXMenuBar", "AXSplitter", "AXColumn", "AXApplication"]

    /// Depth-first walk over an app's windows, front window first. Paths look like
    /// "AXWindow[0]/AXGroup[1]/AXButton[2]", where the index counts siblings of the same role.
    /// Returns how many elements were visited and whether a limit cut the walk short.
    @discardableResult
    public static func visit(app: AXElement, limits: AXWalkLimits = AXWalkLimits(),
                             _ body: (AXElement, AXInfo, String, Int) -> AXVisit) -> (visited: Int, truncated: Bool) {
        let deadline = Date().addingTimeInterval(limits.seconds)
        var visited = 0
        var truncated = false
        var stopped = false

        func walk(_ element: AXElement, _ info: AXInfo, path: String, depth: Int) {
            if stopped || skippedRoles.contains(info.role) {
                return
            }
            switch body(element, info, path, depth) {
            case .stop:
                stopped = true
                return
            case .skipChildren:
                return
            case .descend:
                break
            }
            if depth >= limits.maxDepth {
                return
            }

            var seen: [String: Int] = [:]
            for child in info.children {
                if stopped {
                    return
                }
                if visited >= limits.maxNodes || Date() > deadline {
                    truncated = true
                    stopped = true
                    return
                }
                visited += 1
                let childInfo = AXInfo(child)
                let index = seen[childInfo.role, default: 0]
                seen[childInfo.role] = index + 1
                walk(child, childInfo, path: "\(path)/\(childInfo.role)[\(index)]", depth: depth + 1)
            }
        }

        for (index, window) in app.windows.enumerated() {
            visited += 1
            walk(window, AXInfo(window), path: "AXWindow[\(index)]", depth: 0)
        }
        return (visited, truncated)
    }

    /// Builds the tree in memory, for snapshots and debugging.
    public static func build(app: AXElement, limits: AXWalkLimits = AXWalkLimits()) -> (roots: [AXNode], truncated: Bool) {
        var roots: [AXNode] = []
        var stack: [AXNode] = []

        let result = visit(app: app, limits: limits) { element, info, path, depth in
            let node = AXNode(element: element, info: info, path: path)
            while stack.count > depth {
                stack.removeLast()
            }
            if let parent = stack.last {
                parent.children.append(node)
            } else {
                roots.append(node)
            }
            stack.append(node)
            return .descend
        }
        return (roots, result.truncated)
    }

    /// Follows a path like "AXWindow[0]/AXGroup[1]/AXButton[2]" from the app element.
    public static func resolve(path: String, in app: AXElement) -> AXElement? {
        var current: AXElement?
        for (position, segment) in path.split(separator: "/").enumerated() {
            guard let open = segment.firstIndex(of: "["), segment.hasSuffix("]"),
                  let index = Int(segment[segment.index(after: open)..<segment.index(before: segment.endIndex)]) else {
                return nil
            }
            let role = String(segment[..<open])

            var pool: [AXElement]
            if position == 0 {
                pool = app.windows
            } else {
                guard let parent = current else { return nil }
                pool = parent.children.filter { ($0.string(kAXRoleAttribute) ?? "") == role }
            }
            guard index < pool.count else { return nil }
            current = pool[index]
        }
        return current
    }
}
