import XCTest
@testable import SynoPhotosCore

final class PlaceholderTests: XCTestCase {
    func testDemoLibraryBuilds() {
        XCTAssertFalse(DemoLibrary.shared.items.isEmpty)
    }
}
