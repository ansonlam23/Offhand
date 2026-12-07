import Foundation

/// Turns an app's AX tree into the compact numbered list the LLM reads.
public enum AXSnapshot {
    static let alwaysShown: Set<String> = [
        "AXButton", "AXCheckBox", "AXRadioButton", "AXPopUpButton", "AXMenuButton", "AXTextField",
        "AXTextArea", "AXComboBox", "AXSearchField", "AXSlider", "AXLink", "AXDisclosureTriangle",
        "AXIncrementor", "AXWindow", "AXSheet",
    ]
    static let controls: Set<String> = ["AXButton", "AXLink", "AXRadioButton", "AXCheckBox", "AXMenuButton", "AXPopUpButton"]
    static let valueRoles: Set<String> = ["AXStaticText", "AXTextField", "AXTextArea", "AXComboBox", "AXSearchField", "AXSlider", "AXPopUpButton", "AXIncrementor"]

    public static func make(app: AXElement, header: String, maxLines: Int = 400) -> UISnapshot {
        let tree = AXTree.build(app: app)
        var lines: [String] = []
        var refs: [Int: Locator] = [:]
        var omitted = 0

        func emit(_ node: AXNode, depth: Int, parentLabel: String?) {
            let info = node.info
            var label = info.label
            var children = node.children

            // Buttons and links often keep their text in a child. Pull it up into one line.
            if label == nil, controls.contains(info.role) {
                let texts = children.filter { $0.info.role == "AXStaticText" && $0.info.label != nil }
                if texts.count == 1 {
                    label = texts[0].info.label
                    children = children.filter { $0 !== texts[0] }
                }
            }

            let repeatsParent = info.role == "AXStaticText" && label == parentLabel
            let shown = (alwaysShown.contains(info.role) || label != nil) && !repeatsParent

            var childDepth = depth
            if shown {
                if lines.count < maxLines {
                    let ref = lines.count + 1
                    lines.append(String(repeating: "  ", count: depth) + "[\(ref)] " + describe(info, label: label))
                    refs[ref] = Locator(id: info.stableIdentifier, role: info.role, title: label, path: node.path)
                } else {
                    omitted += 1
                }
                childDepth = depth + 1
            }
            for child in children {
                emit(child, depth: childDepth, parentLabel: label ?? parentLabel)
            }
        }

        for root in tree.roots {
            emit(root, depth: 0, parentLabel: nil)
        }

        var head = header
        if tree.roots.isEmpty {
            if ScreenLock.isLocked {
                head += "\n(" + ScreenLock.explanation + ")"
            } else {
                head += "\n(No windows are open.)"
            }
        }
        if tree.truncated {
            head += "\n(The app has more elements than Offhand reads in one pass; only the first part is listed.)"
        }
        return UISnapshot(header: head, lines: lines, refs: refs, omitted: omitted)
    }

    static func describe(_ info: AXInfo, label: String?) -> String {
        var out = Roles.short(info.role)
        if let label {
            out += " " + UISnapshot.quote(label)
        }
        if let id = info.stableIdentifier {
            out += " id=\(id)"
        }
        if info.role == "AXCheckBox" || info.role == "AXRadioButton" {
            if info.value == "1" {
                out += " checked"
            }
        } else if valueRoles.contains(info.role), let value = AXInfo.nonEmpty(info.value), value != label {
            out += " value=" + UISnapshot.quote(value, 60)
        }
        if !info.enabled {
            out += " disabled"
        }
        return out
    }
}
