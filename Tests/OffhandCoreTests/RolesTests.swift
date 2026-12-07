import XCTest
@testable import OffhandCore

final class RolesTests: XCTestCase {
    func testShortNames() {
        XCTAssertEqual(Roles.short("AXButton"), "button")
        XCTAssertEqual(Roles.short("AXStaticText"), "text")
        XCTAssertEqual(Roles.short("AXPopUpButton"), "popup")
        XCTAssertEqual(Roles.short("link"), "link")
    }

    func testRoleMatchingAcceptsShortAndLongForms() {
        XCTAssertTrue(Roles.matches("button", "AXButton"))
        XCTAssertTrue(Roles.matches("AXButton", "AXButton"))
        XCTAssertTrue(Roles.matches("Button", "AXButton"))
        XCTAssertTrue(Roles.matches("textfield", "AXTextField"))
        XCTAssertFalse(Roles.matches("button", "AXCheckBox"))
    }

    func testLocatorSummary() {
        XCTAssertEqual(Locator(role: "AXButton", title: "Queue").summary, "button \"Queue\"")
        XCTAssertEqual(Locator(selector: "#go").summary, "element at #go")
    }

    func testSnapshotClipsLongLabels() {
        let long = String(repeating: "a", count: 100)
        XCTAssertEqual(UISnapshot.quote(long, 10), "\"aaaaaaaaaa…\"")
        XCTAssertEqual(UISnapshot.quote("say \"hi\""), "\"say 'hi'\"")
    }
}
