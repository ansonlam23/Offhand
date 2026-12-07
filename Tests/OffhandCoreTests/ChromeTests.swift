import XCTest
@testable import OffhandCore

final class ChromeTests: XCTestCase {
    func tab(_ url: String) -> ChromeTab {
        let json = #"{"id":"\#(url)","type":"page","title":"t","url":"\#(url)"}"#
        return try! JSONDecoder().decode(ChromeTab.self, from: Data(json.utf8))
    }

    func testBestTabPrefersExactThenPageThenSite() {
        let tabs = [tab("https://a.com/x?y=1"), tab("https://a.com/play"), tab("https://b.com/play")]
        XCTAssertEqual(Chrome.bestTab(for: "https://a.com/play", in: tabs)?.url, "https://a.com/play")
        XCTAssertEqual(Chrome.bestTab(for: "https://a.com/x?y=2", in: tabs)?.url, "https://a.com/x?y=1")
        XCTAssertEqual(Chrome.bestTab(for: "https://a.com/other", in: tabs)?.url, "https://a.com/x?y=1")
        XCTAssertNil(Chrome.bestTab(for: "https://c.com/", in: tabs))
    }

    func testKeysForWebPages() throws {
        let enter = CDPKeys.key(for: try KeyCombo.parse("return"))
        XCTAssertEqual(enter?.key, "Enter")
        XCTAssertEqual(enter?.text, "\r")
        let save = CDPKeys.key(for: try KeyCombo.parse("cmd+s"))
        XCTAssertEqual(save?.code, "KeyS")
        XCTAssertNil(save?.text)
        XCTAssertEqual(CDPKeys.modifiers(try KeyCombo.parse("cmd+shift+a")), 12)
    }

    func testPageScriptEmbedsArguments() throws {
        let script = try PageScript.call("exists", [["title": "Say \"hi\""]])
        XCTAssertTrue(script.contains(#"OH.exists(...[{"title":"Say \"hi\""}])"#))
    }
}
