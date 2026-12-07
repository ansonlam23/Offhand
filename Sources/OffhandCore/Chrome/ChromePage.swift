import Foundation

/// One Chrome tab, driven over CDP. Clicks are synthesized inside the page, so the
/// tab can be in the background and your real cursor stays where it is.
public final class ChromePage {
    public let tab: ChromeTab
    let session: CDPSession

    init(tab: ChromeTab, session: CDPSession) {
        self.tab = tab
        self.session = session
    }

    public static func connect(_ tab: ChromeTab) async throws -> ChromePage {
        guard let address = tab.webSocketDebuggerUrl, let url = URL(string: address) else {
            throw DriverError.unavailable("Chrome won't share the tab “\(tab.title)” (is DevTools open on it?).")
        }
        let session = CDPSession(url: url)
        // Make a background tab behave like the focused, visible one. Older Chrome
        // versions may not know these, which is fine.
        _ = try? await session.send("Emulation.setFocusEmulationEnabled", ["enabled": true])
        _ = try? await session.send("Page.setWebLifecycleState", ["state": "active"])
        return ChromePage(tab: tab, session: session)
    }

    public func close() {
        session.close()
    }

    /// For tabs Offhand just opened: wait (up to 20s) for the page to finish loading.
    public func waitForLoad() async throws {
        for _ in 0..<80 {
            if (try? await session.evaluate("document.readyState")) as? String == "complete" {
                return
            }
            try await Task.sleep(nanoseconds: 250_000_000)
        }
    }

    public func snapshot(maxElements: Int = 250, maxText: Int = 2000) async throws -> UISnapshot {
        let page = try await call("snapshot", maxElements, maxText)
        let elements = (page["elements"] as? [[String: Any]]) ?? []
        var lines: [String] = []
        var refs: [Int: Locator] = [:]

        for (index, item) in elements.enumerated() {
            let ref = index + 1
            let role = (item["role"] as? String) ?? "element"
            let name = (item["name"] as? String) ?? ""
            var line = "[\(ref)] \(role)"
            if !name.isEmpty {
                line += " " + UISnapshot.quote(name)
            }
            if let value = item["value"] as? String {
                line += " value=" + UISnapshot.quote(value, 60)
            }
            if (item["checked"] as? Bool) == true {
                line += " checked"
            }
            if (item["disabled"] as? Bool) == true {
                line += " disabled"
            }
            lines.append(line)

            var title: String?
            if !name.isEmpty {
                title = name
            }
            refs[ref] = Locator(role: role, title: title, selector: item["selector"] as? String)
        }

        let total = (page["total"] as? Int) ?? elements.count
        let title = (page["title"] as? String) ?? tab.title
        let url = (page["url"] as? String) ?? tab.url
        var header = "Chrome tab: \(UISnapshot.quote(title)) at \(url)\nClickable and typeable elements:"
        if lines.isEmpty {
            header += "\n(none)"
        }
        var snapshot = UISnapshot(header: header, lines: lines, refs: refs, omitted: max(0, total - elements.count))
        if let text = page["text"] as? String, !text.isEmpty {
            snapshot.footer = "Visible text on the page (first \(maxText) characters):\n" + text
        }
        return snapshot
    }

    /// Returns how the click was delivered.
    @discardableResult
    public func press(_ locator: Locator) async throws -> String {
        let spot = try await call("locate", locator.jsonObject)
        try check(spot, locator)

        if (spot["clear"] as? Bool) == true, let x = spot["x"] as? Double, let y = spot["y"] as? Double {
            for type in ["mouseMoved", "mousePressed", "mouseReleased"] {
                var params: [String: Any] = ["type": type, "x": x, "y": y]
                if type != "mouseMoved" {
                    params["button"] = "left"
                    params["clickCount"] = 1
                }
                _ = try await session.send("Input.dispatchMouseEvent", params)
            }
            return "page mouse event"
        }
        // Something's covering it (a sticky header, an overlay), so click the element itself.
        _ = try await call("clickTarget")
        return "element.click()"
    }

    public func type(_ locator: Locator, text: String) async throws {
        let target = try await call("prepareType", locator.jsonObject)
        try check(target, locator)
        if (target["editable"] as? Bool) != true {
            throw DriverError.notEditable(Locator(role: locator.role, title: target["name"] as? String).summary)
        }
        if !text.isEmpty {
            _ = try await session.send("Input.insertText", ["text": text])
        }
        let done = try await call("finishType", text)
        if (done["ok"] as? Bool) != true {
            throw DriverError.failed("Typed into \(locator.summary), but the page didn't keep the text.")
        }
    }

    public func focus(_ locator: Locator) async throws {
        let result = try await call("focus", locator.jsonObject)
        try check(result, locator)
    }

    public func key(_ combo: KeyCombo) async throws {
        guard let key = CDPKeys.key(for: combo) else {
            throw DriverError.failed("Offhand doesn't know how to send \(combo.display) to a web page.")
        }
        var down: [String: Any] = [
            "key": key.key, "code": key.code, "windowsVirtualKeyCode": key.keyCode,
            "modifiers": CDPKeys.modifiers(combo),
        ]
        if let text = key.text {
            down["type"] = "keyDown"
            down["text"] = text
        } else {
            down["type"] = "rawKeyDown"
        }
        _ = try await session.send("Input.dispatchKeyEvent", down)
        var up = down
        up["type"] = "keyUp"
        up["text"] = nil
        _ = try await session.send("Input.dispatchKeyEvent", up)
    }

    public func exists(_ locator: Locator) async throws -> Bool {
        (try await call("exists", locator.jsonObject)["found"] as? Bool) ?? false
    }

    public func hasText(_ text: String) async throws -> Bool {
        (try await call("hasText", text)["found"] as? Bool) ?? false
    }

    private func check(_ result: [String: Any], _ locator: Locator) throws {
        if (result["found"] as? Bool) != true {
            throw DriverError.notFound(locator)
        }
        if (result["disabled"] as? Bool) == true {
            throw DriverError.disabled(Locator(role: locator.role, title: result["name"] as? String).summary)
        }
    }

    private func call(_ function: String, _ arguments: Any...) async throws -> [String: Any] {
        let script = try PageScript.call(function, arguments)
        guard let json = try await session.evaluate(script) as? String,
              let object = try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any] else {
            throw CDPError("The page gave back something Offhand didn't expect for \(function).")
        }
        return object
    }
}

extension Locator {
    var jsonObject: [String: Any] {
        var out: [String: Any] = [:]
        out["id"] = id
        out["role"] = role
        out["title"] = title
        out["selector"] = selector
        return out
    }
}
