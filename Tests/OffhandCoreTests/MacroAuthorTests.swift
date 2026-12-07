import XCTest
@testable import OffhandCore

/// Hands back canned replies in order and remembers what it was asked.
final class ScriptedProvider: LLMProvider {
    let kind = ProviderKind.ollama
    let model = "scripted"
    var replies: [String]
    var requests: [LLMRequest] = []

    init(_ replies: [String]) {
        self.replies = replies
    }

    func complete(_ request: LLMRequest) async throws -> String {
        requests.append(request)
        return replies.removeFirst()
    }

    func testConnection() async throws -> String {
        "fine"
    }
}

final class MacroAuthorTests: XCTestCase {
    let snapshot = UISnapshot(
        header: "Chrome tab",
        lines: ["[1] button \"Queue\"", "[2] textbox \"Name\""],
        refs: [
            1: Locator(role: "button", title: "Queue", selector: "#queue"),
            2: Locator(role: "textbox", title: "Name", selector: "#name"),
        ]
    )
    let target = Target.chrome(url: "http://localhost/")

    func testRefsBecomeRealLocators() async throws {
        let provider = ScriptedProvider(["""
        {"name": "Queue", "steps": [{"do": "loop", "interval": 2, "until": {"check": "textAppears", "text": "Match"},
          "steps": [{"do": "press", "element": {"ref": 1}}]}]}
        """])
        let draft = try await provider.generateMacro(instruction: "queue", snapshot: snapshot, target: target)
        guard case .loop(let loop) = draft.macro.steps[0], case .press(let locator, _) = loop.steps[0] else {
            return XCTFail("expected a loop with a press")
        }
        XCTAssertEqual(locator.selector, "#queue")
        XCTAssertNil(locator.ref)
        XCTAssertEqual(draft.macro.prompt, "queue")
        XCTAssertEqual(provider.requests.count, 1)
    }

    func testBadReplyIsRetriedOnceWithTheError() async throws {
        let provider = ScriptedProvider([
            "{\"name\": \"x\", \"steps\": [{\"do\": \"press\", \"element\": {\"ref\": 9}}]}",
            "Sure! ```json\n{\"name\": \"x\", \"steps\": [{\"do\": \"press\", \"element\": {\"ref\": 1}}]}\n```",
        ])
        let draft = try await provider.generateMacro(instruction: "press it", snapshot: snapshot, target: target)
        XCTAssertEqual(draft.macro.steps.count, 1)
        XCTAssertEqual(provider.requests.count, 2)
        let retry = provider.requests[1].messages
        XCTAssertEqual(retry.count, 3)
        XCTAssertTrue(retry[2].content.contains("no element [9]"), retry[2].content)
    }

    func testGivesUpAfterTheRetry() async {
        let provider = ScriptedProvider(["nope", "{\"name\": \"x\", \"steps\": []}"])
        do {
            _ = try await provider.generateMacro(instruction: "x", snapshot: snapshot, target: target)
            XCTFail("should have thrown")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("after a retry"), error.localizedDescription)
            XCTAssertTrue(error.localizedDescription.contains("no steps"), error.localizedDescription)
        }
    }

    func testRepairReturnsOneStep() async throws {
        let provider = ScriptedProvider(["{\"step\": {\"do\": \"press\", \"element\": {\"ref\": 2}, \"optional\": true}}"])
        let macro = Macro(name: "m", prompt: "p", target: target, steps: [.press(Locator(title: "Old"), optional: false)])
        let fixed = try await provider.repairStep(macro.steps[0], snapshot: snapshot, error: "gone", macro: macro)
        guard case .press(let locator, let optional) = fixed else { return XCTFail("expected a press") }
        XCTAssertEqual(locator.selector, "#name")
        XCTAssertTrue(optional)
        XCTAssertTrue(provider.requests[0].messages[0].content.contains("\"title\":\"Old\""))
    }

    func testRepairCanGiveUpWithoutARetry() async {
        let provider = ScriptedProvider(["{\"giveUp\": true, \"reason\": \"the page shows a login form\"}"])
        let macro = Macro(name: "m", prompt: nil, target: target, steps: [.press(Locator(title: "Old"), optional: false)])
        do {
            _ = try await provider.repairStep(macro.steps[0], snapshot: snapshot, error: "gone", macro: macro)
            XCTFail("should have thrown")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("login form"))
            XCTAssertEqual(provider.requests.count, 1)
        }
    }

    func testSchemaClosesEveryObject() {
        func check(_ node: Any, _ location: String) {
            if let object = node as? [String: Any] {
                if object["type"] as? String == "object" {
                    XCTAssertEqual(object["additionalProperties"] as? Bool, false, location)
                }
                for (key, value) in object {
                    check(value, location + "." + key)
                }
            } else if let list = node as? [Any] {
                for value in list {
                    check(value, location)
                }
            }
        }
        check(MacroSchema.macro, "macro")
        check(MacroSchema.repair, "repair")
    }

    func testExtractJSON() {
        XCTAssertEqual(ScriptedProvider.extractJSON("ok ```json\n{\"a\": {\"b\": 1}}\n``` done"), "{\"a\": {\"b\": 1}}")
        XCTAssertNil(ScriptedProvider.extractJSON("no json here"))
    }
}

final class RepairGapTests: XCTestCase {
    func testRepairKeepsFieldsTheModelLeftOut() async throws {
        let snapshot = UISnapshot(header: "", lines: [], refs: [2: Locator(role: "textbox", title: "Display name", selector: "#name")])
        let provider = ScriptedProvider(["{\"step\": {\"do\": \"type\", \"element\": {\"ref\": 2}}}"])
        let old = Step.type(Locator(title: "Your display name"), text: "Ada", optional: false)
        let macro = Macro(name: "m", target: .chrome(url: "http://localhost/"), steps: [old])
        let fixed = try await provider.repairStep(old, snapshot: snapshot, error: "gone", macro: macro)
        guard case .type(let locator, let text, _) = fixed else { return XCTFail("expected a type step") }
        XCTAssertEqual(text, "Ada")
        XCTAssertEqual(locator.selector, "#name")
    }
}
