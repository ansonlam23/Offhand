import XCTest
@testable import OffhandCore

final class KeyComboTests: XCTestCase {
    func testParsesWordsAndSymbols() throws {
        XCTAssertEqual(try KeyCombo.parse("cmd+shift+s"), KeyCombo(key: "s", command: true, shift: true))
        XCTAssertEqual(try KeyCombo.parse("⌘S"), KeyCombo(key: "s", command: true))
        XCTAssertEqual(try KeyCombo.parse("Enter"), KeyCombo(key: "return"))
        XCTAssertEqual(try KeyCombo.parse("ctrl + alt + Delete"), KeyCombo(key: "delete", option: true, control: true))
        XCTAssertEqual(try KeyCombo.parse("cmd++"), KeyCombo(key: "+", command: true))
    }

    func testRejectsNonsense() {
        XCTAssertThrowsError(try KeyCombo.parse("cmd+shift"))
        XCTAssertThrowsError(try KeyCombo.parse("a+b"))
        XCTAssertThrowsError(try KeyCombo.parse("hyperdrive"))
    }

    func testDisplayUsesMenuOrder() throws {
        XCTAssertEqual(try KeyCombo.parse("shift+cmd+ctrl+opt+k").display, "⌃⌥⇧⌘K")
        XCTAssertEqual(try KeyCombo.parse("escape").display, "Escape")
    }

    func testKeyCodes() {
        XCTAssertEqual(KeyCodes.code(for: "s")?.code, 1)
        XCTAssertEqual(KeyCodes.code(for: "return")?.code, 36)
        XCTAssertEqual(KeyCodes.code(for: "+")?.needsShift, true)
    }
}
