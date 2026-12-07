import XCTest
@testable import OffhandCore

final class PathsTests: XCTestCase {
    func testMacrosLiveUnderApplicationSupport() {
        XCTAssertEqual(Paths.macros.lastPathComponent, "macros")
        XCTAssertEqual(Paths.macros.deletingLastPathComponent().lastPathComponent, "Offhand")
    }
}
