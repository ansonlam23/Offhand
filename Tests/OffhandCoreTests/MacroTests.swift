import XCTest
@testable import OffhandCore

final class MacroTests: XCTestCase {
    let queueJSON = """
    {
      "name": "Queue until match",
      "prompt": "keep clicking Queue every 3 seconds until the page says Match Found",
      "target": { "chrome": "https://example.com/play" },
      "steps": [
        { "do": "loop", "interval": 3, "maxIterations": 1000,
          "until": { "check": "textAppears", "text": "Match Found" },
          "steps": [ { "do": "press", "element": { "selector": "#queue", "title": "Queue" }, "optional": true } ] },
        { "do": "key", "combo": "cmd+s" },
        { "do": "waitFor", "condition": { "check": "gone", "element": { "role": "button", "title": "Cancel" } } },
        { "do": "stop" }
      ]
    }
    """

    func testDecodesAHandWrittenMacro() throws {
        let macro = try Macro.decode(Data(queueJSON.utf8))
        XCTAssertEqual(macro.target, .chrome(url: "https://example.com/play"))
        XCTAssertEqual(macro.steps.count, 4)
        guard case .loop(let loop) = macro.steps[0] else { return XCTFail("expected a loop") }
        XCTAssertEqual(loop.interval, 3)
        XCTAssertEqual(loop.until, .textAppears("Match Found"))
        XCTAssertEqual(loop.steps, [.press(Locator(title: "Queue", selector: "#queue"), optional: true)])
        XCTAssertEqual(macro.steps[2], .waitFor(.gone(Locator(role: "button", title: "Cancel")), timeout: 10))
    }

    func testRoundTripsAndKeepsTheFileReadable() throws {
        let macro = try Macro.decode(Data(queueJSON.utf8))
        let data = try macro.encoded()
        XCTAssertEqual(try Macro.decode(data), macro)
        let text = String(decoding: data, as: UTF8.self)
        XCTAssertTrue(text.contains(#""do" : "press""#))
        XCTAssertFalse(text.contains("optional\" : false"))
    }

    func testExplainsMistakes() {
        func problem(_ steps: String) -> String {
            let json = #"{"name":"x","target":{"app":"Calculator"},"steps":\#(steps)}"#
            do {
                _ = try Macro.decode(Data(json.utf8))
                return "no error"
            } catch {
                return error.localizedDescription
            }
        }
        XCTAssertEqual(problem(#"[{"do":"press"}]"#), "Step 1 (press): needs an \"element\".")
        XCTAssertEqual(problem(#"[{"do":"loop","steps":[{"do":"key","combo":"cmd+zz"}]}]"#), "Step 1.1 (key): Offhand doesn't know the key \"zz\".")
        XCTAssertTrue(problem(#"[{"do":"click"}]"#).hasPrefix("Step 1: \"click\" isn't a step."))
        XCTAssertEqual(problem(#"[{"do":"wait","seconds":"two"}]"#), "steps[0].seconds should be a number.")
        XCTAssertEqual(problem(#"[{"do":"waitFor","condition":{"check":"textAppears"}}]"#), "Step 1: the condition \"textAppears\" needs some \"text\".")
    }

    func testReplacesNestedSteps() throws {
        var macro = try Macro.decode(Data(queueJSON.utf8))
        macro.replaceStep(at: [0, 0], with: .press(Locator(title: "Join queue")))
        guard case .loop(let loop) = macro.steps[0] else { return XCTFail() }
        XCTAssertEqual(loop.steps[0], .press(Locator(title: "Join queue")))
    }

    func testOutline() throws {
        let macro = try Macro.decode(Data(queueJSON.utf8))
        XCTAssertEqual(Step.outline(macro.steps)[0], "1. Every 3 seconds, repeat until the text “Match Found” appears (at most 1000 times):")
        XCTAssertEqual(Step.outline(macro.steps)[1], "    1. Press element “Queue”, if it's there")
    }

    func testStoreNamesFilesAfterTheMacro() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let macro = Macro(name: "Queue until match!", target: .app(name: "Calculator", bundleID: nil), steps: [.stop])
        let first = try MacroStore.save(macro, in: folder)
        let second = try MacroStore.save(macro, in: folder)
        XCTAssertEqual(first.lastPathComponent, "queue-until-match.json")
        XCTAssertEqual(second.lastPathComponent, "queue-until-match-2.json")
        XCTAssertEqual(MacroStore.all(in: folder).count, 2)
    }
}
